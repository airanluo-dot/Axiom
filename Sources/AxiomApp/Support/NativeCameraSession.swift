import Foundation
import AxiomDocument
import AxiomAutomation

/// Shared document operations own camera mathematics. This adapter only keeps
/// the native gesture's input and undo transaction across display frames.
@MainActor final class NativeCameraSession {
    private(set) var document: WorkspaceDocument
    private(set) var token: UUID?
    var begin: (String) -> UUID
    var update: (UUID, WorkspaceDocument, WorkspaceDocument) -> WorkspaceDocument?
    var end: (UUID) -> Void

    init(document: WorkspaceDocument, begin: @escaping (String) -> UUID,
         update: @escaping (UUID, WorkspaceDocument, WorkspaceDocument) -> WorkspaceDocument?,
         end: @escaping (UUID) -> Void) {
        self.document = document; self.begin = begin; self.update = update; self.end = end
    }

    /// Returns true for an outside edit, which must replace the live camera and
    /// stop its old inertia. A sample's returned revision is remembered before
    /// SwiftUI renders the resulting document, avoiding a stale write window.
    func receive(_ incoming: WorkspaceDocument) -> Bool {
        guard incoming != document else { return false }
        finish()
        document = incoming
        return true
    }

    func start() {
        guard token == nil else { return }
        token = begin("移动三维相机")
    }

    @discardableResult func record(_ camera: CameraConfiguration) throws -> Bool {
        guard let token else { return false }
        let replacement = try WorkspaceCameras.set(camera, in: document)
        guard replacement != document else { return true }
        guard let actual = update(token, replacement, document) else {
            finish()
            return false
        }
        // The native document may issue its own revision when registering an
        // autosave change. Use that actual returned document for the next sample.
        document = actual
        return true
    }

    func finish() {
        guard let previous = token else { return }
        token = nil
        end(previous)
    }

    /// Camera movement does not change sampled mathematics. Keep the actual
    /// blocks, variables, random state and bounds while removing only view pose
    /// and revision from the sampler's change key.
    nonisolated static func geometryInput(_ document: WorkspaceDocument) -> WorkspaceDocument {
        var input = document
        input.revision = input.id
        input.settings.camera3D = nil
        return input
    }
}
