import Foundation
import AxiomDocument

extension AutomationService {
    func cameraOperation(_ request: AutomationRequest) throws -> JSONValue {
        let arguments = request.arguments
        let path = try arguments["path"].map { try $0.decode(String.self) }
        let store = DocumentStore(), document: WorkspaceDocument
        if let value = arguments["document"] { document = try value.decode(WorkspaceDocument.self).validated() }
        else if let path { document = try store.load(from: resolvedURL(path)) }
        else { throw AutomationError.invalidArgument("Provide document or path") }
        if let supplied = arguments["expectedRevision"] {
            guard let spelling = supplied.stringValue, let expected = UUID(uuidString: spelling) else {
                throw AutomationError.invalidArgument("expectedRevision must be a UUID")
            }
            guard expected == document.revision else { throw DocumentError.conflict(expected: expected, actual: document.revision) }
        }
        if request.operation == "camera.get" { return try .from(WorkspaceCameras.get(in: document)) }
        var result: WorkspaceDocument
        switch request.operation {
        case "camera.set":
            guard let camera = arguments["camera"] else { throw AutomationError.invalidArgument("camera is required") }
            result = try WorkspaceCameras.set(camera.decode(CameraConfiguration.self), in: document)
        case "camera.reset": result = try WorkspaceCameras.reset(in: document)
        case "camera.move":
            let translation = try arguments["translation"].map { try $0.decode(CameraVector3.self) } ?? .zero
            result = try WorkspaceCameras.move(in: document,
                horizontalDegrees: arguments.number("horizontalDegrees", default: 0),
                verticalDegrees: arguments.number("verticalDegrees", default: 0),
                rollDegrees: arguments.number("rollDegrees", default: 0),
                zoomFactor: arguments.number("zoomFactor", default: 1), translation: translation)
        default: throw AutomationError.unknownOperation(request.operation)
        }
        if let path, result != document { result = try store.save(result, to: resolvedURL(path), expectedRevision: document.revision) }
        return try .from(result)
    }
}
