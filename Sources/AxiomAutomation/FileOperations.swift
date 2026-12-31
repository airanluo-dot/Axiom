import Foundation
import AxiomDocument

extension AutomationService {
    func fileOperation(_ request: AutomationRequest) throws -> JSONValue {
        let a = request.arguments, store = DocumentStore()
        func revision(required: Bool) throws -> UUID? {
            guard a["expectedRevision"] != nil else {
                if required { throw AutomationError.invalidArgument("expectedRevision is required") }
                return nil
            }
            guard let value = UUID(uuidString: try a.string("expectedRevision")) else {
                throw AutomationError.invalidArgument("expectedRevision must be a UUID")
            }
            return value
        }
        func changeResult(_ change: DocumentFileChange) throws -> JSONValue {
            .object(["source": .string(change.source.path), "path": .string(change.destination.path),
                     "document": try .from(change.document)])
        }
        switch request.operation {
        case "document.copy":
            let expected = try revision(required: false)
            return try changeResult(store.copy(from: resolvedURL(a.string("path")),
                                               to: resolvedURL(a.string("destination"), preserveDestinationName: true),
                                               expectedRevision: expected))
        case "document.move":
            guard let expected = try revision(required: true) else { throw AutomationError.invalidArgument("expectedRevision is required") }
            return try changeResult(store.move(from: resolvedURL(a.string("path")),
                                               to: resolvedURL(a.string("destination"), preserveDestinationName: true),
                                               expectedRevision: expected))
        case "document.trash":
            guard let expected = try revision(required: true) else { throw AutomationError.invalidArgument("expectedRevision is required") }
            let result = try store.trash(at: resolvedURL(a.string("path")), expectedRevision: expected)
            return .object(["source": .string(result.source.path),
                            "path": result.destination.map { .string($0.path) } ?? .null,
                            "trashed": .bool(true), "document": try .from(result.document)])
        case "directory.create":
            let directory = try store.createDirectory(at: resolvedURL(a.string("path"), preserveDestinationName: true))
            return .object(["path": .string(directory.path), "created": .bool(true)])
        case "directory.list":
            let recursive: Bool
            if let supplied = a["recursive"] {
                guard let value = supplied.boolValue else { throw AutomationError.invalidArgument("recursive must be a Boolean") }
                recursive = value
            } else { recursive = false }
            let maximumItems = try a.integer("maximumItems", default: 10_000, range: 1...100_000)
            let directory = try listingRoot(a.string("path"))
            let entries = try store.directoryEntries(in: directory, recursive: recursive, maximumItems: maximumItems)
            return .object(["path": .string(directory.requested.path), "recursive": .bool(recursive), "entries": try .from(entries)])
        default:
            throw AutomationError.unknownOperation(request.operation)
        }
    }
}
