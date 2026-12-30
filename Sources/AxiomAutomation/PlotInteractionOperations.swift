import Foundation
import AxiomDocument
import AxiomPlot

extension AutomationService {
    func plotInteractionOperation(_ request: AutomationRequest) throws -> JSONValue {
        let a = request.arguments
        let document: WorkspaceDocument
        let path = try a["path"].map { try $0.decode(String.self) }
        let store = DocumentStore()
        if let input = a["document"] { document = try input.decode(WorkspaceDocument.self).validated() }
        else if let path { document = try store.load(from: resolvedURL(path)) }
        else { throw AutomationError.invalidArgument("A plot interaction needs document or path") }
        guard let blockID = UUID(uuidString: try a.string("blockID")) else { throw AutomationError.invalidArgument("blockID must be a UUID") }
        if request.operation == "plot.interaction" { return try .from(WorkspacePlotInteractions.describe(blockID: blockID, in: document, mathModules: mathModules)) }
        if let supplied = a["expectedRevision"] {
            guard let spelling = supplied.stringValue, let expected = UUID(uuidString: spelling) else { throw AutomationError.invalidArgument("expectedRevision must be a UUID") }
            guard expected == document.revision else { throw DocumentError.conflict(expected: expected, actual: document.revision) }
        }
        let componentPath: [Int]
        if let value = a["componentPath"] {
            guard let list = value.arrayValue, list.count <= 128 else { throw AutomationError.invalidArgument("componentPath must be an array of one-based list indices") }
            componentPath = try list.map { value in
                guard let number = value.numberValue, let index = Int(exactly: number), (1...100_000).contains(index) else { throw AutomationError.invalidArgument("Each component index must be an integer in 1...100000") }
                return index
            }
        } else { componentPath = [] }
        var changed: WorkspaceDocument
        switch request.operation {
        case "plot.click": changed = try WorkspacePlotInteractions.click(blockID: blockID, path: componentPath, in: document, mathModules: mathModules)
        case "plot.drag": changed = try WorkspacePlotInteractions.drag(blockID: blockID, path: componentPath,
            to: .init(x: a.number("x"), y: a.number("y")), in: document, mathModules: mathModules)
        default: throw AutomationError.unknownOperation(request.operation)
        }
        if let path { changed = try store.save(changed, to: resolvedURL(path), expectedRevision: document.revision) }
        return try .from(changed)
    }
}
