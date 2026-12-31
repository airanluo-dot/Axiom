import Foundation

/// Rejects unknown workspace keys using the already bundled schema. This is a
/// field-shape check only: Codable and WorkspaceDocument.validated remain the
/// authorities for types, required values, versions and mathematical settings.
enum WorkspaceDocumentFields {
    private indirect enum Shape: Sendable {
        case value
        case array(Shape)
        /// nil forbids undeclared keys; a shape describes an open dictionary.
        case object(properties: [String: Shape], additional: Shape?)

        func check(_ input: Any, path: String) throws {
            try Task.checkCancellation()
            switch self {
            case .value: return
            case .array(let item):
                // A known optional null must retain Codable's existing rules.
                guard let values = input as? [Any] else { return }
                for (index, value) in values.enumerated() { try item.check(value, path: path + "[\(index)]") }
            case .object(let properties, let additional):
                guard let values = input as? [String: Any] else { return }
                for key in values.keys.sorted() {
                    let childPath = try Self.appending(key, to: path)
                    guard let shape = properties[key] ?? additional else {
                        throw DocumentError.invalid("Unknown workspace field at \(childPath); the document was not imported.")
                    }
                    try shape.check(values[key]!, path: childPath)
                }
            }
        }

        private static func appending(_ key: String, to path: String) throws -> String {
            let characters = Array(key.utf8)
            if let first = characters.first,
               (65...90).contains(first) || (97...122).contains(first) || first == 95,
               characters.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }) {
                return path + "." + key
            }
            let quoted = String(decoding: try JSONEncoder().encode(key), as: UTF8.self)
            return path + "[" + quoted + "]"
        }
    }

    // Only immutable Sendable shapes/errors are cached. Loading and compiling
    // the fixed resource has no task-cancellable initialization that could
    // permanently poison this cache when the first caller is cancelled.
    private static let compiled: Result<Shape, DocumentError> = {
        do {
            let data = try DocumentSchemas.data(for: .workspace)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw DocumentError.invalid("The bundled workspace field schema is not an object.")
            }
            return .success(try compile(root, root: root, references: [], depth: 0))
        } catch let error as DocumentError { return .failure(error) }
        catch { return .failure(.invalid("Cannot read the bundled workspace field schema: \(error.localizedDescription)")) }
    }()

    static func check(_ data: Data) throws {
        try Task.checkCancellation()
        let shape = try compiled.get()
        let input = try JSONSerialization.jsonObject(with: data)
        try shape.check(input, path: "$")
    }

    /// Supports the field structures present in workspace schema 1. Nullable
    /// object references are its only structural anyOf; no general schema
    /// branch selection, conditional, value or range validator is introduced.
    private static func compile(_ node: [String: Any], root: [String: Any],
                                references: Set<String>, depth: Int) throws -> Shape {
        guard depth <= 64 else { throw DocumentError.invalid("The bundled workspace field schema is too deeply nested.") }
        if let reference = node["$ref"] as? String {
            guard reference.hasPrefix("#/$defs/"), !references.contains(reference),
                  let definitions = root["$defs"] as? [String: Any],
                  let target = definitions[String(reference.dropFirst("#/$defs/".count))] as? [String: Any],
                  ["properties", "items", "additionalProperties", "anyOf", "oneOf"].allSatisfy({ node[$0] == nil }) else {
                throw DocumentError.invalid("Unsupported or cyclic workspace field reference: \(reference)")
            }
            return try compile(target, root: root, references: references.union([reference]), depth: depth + 1)
        }
        if let choices = node["anyOf"] as? [[String: Any]] {
            let nonNull = choices.filter { ($0["type"] as? String) != "null" }
            guard choices.count == 2, nonNull.count == 1, choices.contains(where: { ($0["type"] as? String) == "null" }),
                  ["properties", "items", "additionalProperties", "oneOf"].allSatisfy({ node[$0] == nil }) else {
                throw DocumentError.invalid("Unsupported workspace field-shape alternatives.")
            }
            return try compile(nonNull[0], root: root, references: references, depth: depth + 1)
        }
        if let properties = node["properties"] as? [String: Any] {
            var shapes: [String: Shape] = [:]
            for (name, definition) in properties {
                guard let property = definition as? [String: Any] else {
                    throw DocumentError.invalid("Unsupported workspace field definition: \(name)")
                }
                shapes[name] = try compile(property, root: root, references: references, depth: depth + 1)
            }
            guard let allowsUnknown = node["additionalProperties"] as? Bool, allowsUnknown == false else {
                throw DocumentError.invalid("A structured workspace object must declare its unknown-field policy.")
            }
            return .object(properties: shapes, additional: nil)
        }
        if let additional = node["additionalProperties"] as? [String: Any] {
            return .object(properties: [:], additional: try compile(additional, root: root, references: references, depth: depth + 1))
        }
        if let item = node["items"] as? [String: Any] {
            return .array(try compile(item, root: root, references: references, depth: depth + 1))
        }
        // These are scalar constraints (type/enum/const/etc.). Nested object
        // shapes must never silently disappear when the fixed schema evolves.
        guard ["$ref", "properties", "items", "anyOf", "oneOf", "additionalProperties"].allSatisfy({ node[$0] == nil }),
              (node["type"] as? String) != "object", (node["type"] as? String) != "array" else {
            throw DocumentError.invalid("Unsupported workspace field shape in the bundled schema.")
        }
        return .value
    }
}
