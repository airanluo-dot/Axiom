import Foundation
import AxiomDocument

extension AutomationService {
    func sliderOperation(_ request: AutomationRequest) throws -> JSONValue {
        let arguments = request.arguments
        let path = try arguments["path"].map { try $0.decode(String.self) }
        let store = DocumentStore()
        let document: WorkspaceDocument
        if let input = arguments["document"] { document = try input.decode(WorkspaceDocument.self).validated() }
        else if let path { document = try store.load(from: resolvedURL(path)) }
        else { throw AutomationError.invalidArgument("Provide document or path") }
        if let value = arguments["expectedRevision"] {
            guard let spelling = value.stringValue, let expected = UUID(uuidString: spelling) else {
                throw AutomationError.invalidArgument("expectedRevision must be a UUID")
            }
            guard expected == document.revision else { throw DocumentError.conflict(expected: expected, actual: document.revision) }
        }
        guard let blockID = UUID(uuidString: try arguments.string("blockID")) else {
            throw AutomationError.invalidArgument("blockID must be a UUID")
        }
        if request.operation == "slider.resolve" {
            return try .from(WorkspaceSliders.resolve(blockID: blockID, in: document, mathModules: mathModules))
        }
        guard request.operation == "slider.advance" else { throw AutomationError.unknownOperation(request.operation) }
        let continuation = try arguments["state"].map { try $0.decode(SliderAnimationState.self) }
        var result = try WorkspaceSliders.advance(blockID: blockID, in: document,
            elapsedSeconds: arguments.number("elapsedSeconds"), state: continuation, mathModules: mathModules)
        if result.document != document {
            if let path {
                result.document = try store.save(result.document, to: resolvedURL(path), expectedRevision: document.revision)
            } else { result.document.revision = UUID() }
        }
        return try .from(result)
    }
}
