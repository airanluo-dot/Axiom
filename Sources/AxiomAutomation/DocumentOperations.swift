import Foundation
import AxiomDocument

extension AutomationService {
    func documentOperation(_ request: AutomationRequest) throws -> JSONValue {
        let a = request.arguments, store = DocumentStore()
        func optionalString(_ key: String) throws -> String? { a[key] == nil ? nil : try a.string(key) }
        let suppliedRevision: UUID?
        if let text = try optionalString("expectedRevision") {
            guard let revision = UUID(uuidString: text) else { throw AutomationError.invalidArgument("expectedRevision must be a UUID") }
            suppliedRevision = revision
        } else { suppliedRevision = nil }
        switch request.operation {
        case "document.create":
            var document = WorkspaceDocument(title: try a.string("title", default: "Untitled"))
            if let blocks = a["blocks"] { document.blocks = try blocks.decode([MathBlock].self) }
            if let path = try optionalString("path") { document = try store.save(document, to: resolvedURL(path)) }
            return try .from(document.validated())
        case "document.open": return try .from(store.load(from: resolvedURL(a.string("path"))))
        case "document.save":
            guard let input = a["document"] else { throw AutomationError.invalidArgument("document is required") }
            let document = try input.decode(WorkspaceDocument.self)
            return try .from(store.save(document, to: resolvedURL(a.string("path")), expectedRevision: suppliedRevision))
        case "document.list":
            if let flag = a["recursive"], flag.boolValue == nil {
                throw AutomationError.invalidArgument("recursive must be a Boolean")
            }
            let entries = try store.list(in: resolvedURL(a.string("path", default: ".")),
                                         recursive: a["recursive"]?.boolValue ?? true) { alias in
                try? self.resolvedURL(alias.path)
            }
            return .array(entries.map { .string($0.path) })
        default:
            var document: WorkspaceDocument
            let path = try optionalString("path")
            if let input = a["document"] { document = try input.decode(WorkspaceDocument.self).validated() }
            else if let path { document = try store.load(from: resolvedURL(path)) }
            else { throw AutomationError.invalidArgument("Provide document or path") }
            let revision = document.revision
            if let expected = suppliedRevision, expected != revision { throw DocumentError.conflict(expected: expected, actual: revision) }
            if request.operation == "document.evaluate" {
                let evaluated = WorkspaceEvaluator.evaluate(document, mathModules: mathModules)
                return .object(["results": .object(try Dictionary(uniqueKeysWithValues: evaluated.results.map { ($0.key.uuidString, try JSONValue.from($0.value)) })), "variables": try .from(evaluated.variables), "diagnostics": try .from(evaluated.diagnostics)])
            }
            if request.operation == "document.search" { return try .from(document.search(a.string("query"))) }
            if request.operation == "document.action" { document = try WorkspaceEvaluator.performAction(a.string("expression"), in: document, context: actionContext(a["context"]), mathModules: mathModules) }
            else {
                switch try a.string("action") {
                case "append":
                    guard let block = a["block"] else { throw AutomationError.invalidArgument("block is required") }
                    document.blocks.append(try block.decode(MathBlock.self))
                case "remove":
                    let id = try a.string("id")
                    guard let index = document.blocks.firstIndex(where: { $0.id.uuidString.lowercased() == id.lowercased() }) else { throw AutomationError.invalidArgument("Unknown block ID") }
                    document.blocks.remove(at: index)
                case "replace":
                    guard let value = a["block"] else { throw AutomationError.invalidArgument("block is required") }
                    let block = try value.decode(MathBlock.self)
                    guard let index = document.blocks.firstIndex(where: { $0.id == block.id }) else { throw AutomationError.invalidArgument("Unknown block ID") }
                    document.blocks[index] = block
                case "move":
                    let from = try a.integer("from", range: 0...max(0, document.blocks.count - 1)), to = try a.integer("to", range: 0...max(0, document.blocks.count - 1))
                    guard !document.blocks.isEmpty else { throw AutomationError.invalidArgument("Document has no blocks") }
                    let block = document.blocks.remove(at: from); document.blocks.insert(block, at: to)
                case "setVariable":
                    document = try WorkspaceEvaluator.replacingVariable(a.string("name"), value: a.number("value"), in: document, mathModules: mathModules)
                case "rename": document.title = try a.string("title")
                case "settings":
                    guard let settings = a["settings"] else { throw AutomationError.invalidArgument("settings is required") }
                    document.settings = try settings.decode(WorkspaceSettings.self)
                default: throw AutomationError.invalidArgument("Unknown document edit action")
                }
            }
            _ = try document.validated()
            if let path {
                document = try store.save(document, to: resolvedURL(path), expectedRevision: revision)
            } else { document.revision = UUID() }
            return try .from(document)
        }
    }
}

