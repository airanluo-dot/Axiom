import Foundation
import AxiomDocument

public indirect enum JSONValue: Codable, Equatable, Sendable {
    case object([String: JSONValue]), array([JSONValue]), string(String), number(Double), bool(Bool), null
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let b = try? container.decode(Bool.self) { self = .bool(b) }
        else if let n = try? container.decode(Double.self) { self = .number(n) }
        else if let s = try? container.decode(String.self) { self = .string(s) }
        else if let a = try? container.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try container.decode([String: JSONValue].self)) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .object(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
    public var stringValue: String? { if case .string(let s) = self { s } else { nil } }
    public var numberValue: Double? { if case .number(let n) = self { n } else { nil } }
    public var boolValue: Bool? { if case .bool(let b) = self { b } else { nil } }
    public var arrayValue: [JSONValue]? { if case .array(let a) = self { a } else { nil } }
    public var objectValue: [String: JSONValue]? { if case .object(let o) = self { o } else { nil } }
    public subscript(_ key: String) -> JSONValue { objectValue?[key] ?? .null }
    public static func from<T: Encodable>(_ value: T) throws -> Self { try JSONDecoder().decode(Self.self, from: JSONEncoder().encode(value)) }
    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let data = try JSONEncoder().encode(self)
        if type == WorkspaceDocument.self {
            // Inline machine requests must use the same field/version checks
            // as files and imports before Codable can discard unknown keys.
            let document = try DocumentCodec.decode(data)
            guard let value = document as? T else { throw AutomationError.invalidArgument("Unexpected workspace document decoding type") }
            return value
        }
        return try JSONDecoder().decode(type, from: data)
    }
    public func json(pretty: Bool = false) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(self), as: UTF8.self)
    }
}

public enum AutomationError: Error, LocalizedError, Sendable {
    case exclusiveArguments([String])
    case invalidArgument(String), unknownOperation(String), pathOutsideRoot(String), notSupported(String)
    public var errorDescription: String? {
        switch self {
        case .invalidArgument(let s), .notSupported(let s): return s
        case .exclusiveArguments(let names): return "Supply exactly one of " + names.joined(separator: ", ")
        case .unknownOperation(let s): return "Unknown operation: \(s). Run capabilities for supported operations."
        case .pathOutsideRoot(let s): return "Path is outside the configured workspace root: \(s)"
        }
    }
}

extension Dictionary where Key == String, Value == JSONValue {
    func string(_ key: String, default fallback: String? = nil) throws -> String {
        if let v = self[key]?.stringValue { return v }
        if self[key] == nil, let fallback { return fallback }
        throw AutomationError.invalidArgument("\(key) must be a string")
    }
    func number(_ key: String, default fallback: Double? = nil) throws -> Double {
        if let v = self[key]?.numberValue, v.isFinite { return v }
        if self[key] == nil, let fallback { return fallback }
        throw AutomationError.invalidArgument("\(key) must be a finite number")
    }
    func integer(_ key: String, default fallback: Int? = nil, range: ClosedRange<Int> = -1_000_000...1_000_000) throws -> Int {
        let n = try number(key, default: fallback.map(Double.init))
        guard let integer = Int(exactly: n), range.contains(integer) else { throw AutomationError.invalidArgument("\(key) must be an integer in \(range)") }
        return integer
    }
    func numbers(_ key: String) throws -> [Double] {
        guard let values = self[key]?.arrayValue else { throw AutomationError.invalidArgument("\(key) must be an array of finite numbers") }
        return try values.map { guard let n = $0.numberValue, n.isFinite else { throw AutomationError.invalidArgument("\(key) contains a non-number") }; return n }
    }
    func matrix(_ key: String = "values") throws -> [[Double]] {
        guard let rows = self[key]?.arrayValue else { throw AutomationError.invalidArgument("\(key) must be a matrix") }
        return try rows.map { try ["row": $0].numbers("row") }
    }
    func variables(_ key: String = "variables") throws -> [String: Double] {
        guard let input = self[key] else { return [:] }
        guard let object = input.objectValue else { throw AutomationError.invalidArgument("\(key) must be an object") }
        return try object.mapValues { guard let n = $0.numberValue, n.isFinite else { throw AutomationError.invalidArgument("Variable values must be finite numbers") }; return n }
    }
}

