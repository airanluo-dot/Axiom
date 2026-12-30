#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers
import Observation
import AxiomDocument

extension UTType {
    static let axiomWorkspace = UTType(exportedAs: "io.github.airanluo-dot.axiom.workspace", conformingTo: .json)
}

/// The UI's adapter around the same portable document used by CLI and MCP.
/// SwiftUI owns coordinated reads, autosave, file dialogs, and file presentation.
@MainActor @Observable
final class NativeWorkspaceDocument: Document {
    nonisolated static let readableContentTypes: [UTType] = [.axiomWorkspace, .json]
    nonisolated static let writableContentTypes: [UTType] = [.axiomWorkspace, .json]

    var workspace = WorkspaceDocument()
    var configuration: URLDocumentConfiguration
    var externalChange: WorkspaceDocument?
    private(set) var transientChangeID: UUID?
    @ObservationIgnored private var transientOriginal: WorkspaceDocument?
    @ObservationIgnored private var transientName = ""
    @ObservationIgnored private weak var transientUndoManager: UndoManager?
    @ObservationIgnored private var transientUndoRegistered = false

    init(configuration: URLDocumentConfiguration) {
        self.configuration = configuration
    }

    nonisolated func reader(configuration: sending ReadConfiguration)
        -> sending FileWrapperDocumentReader<WorkspaceDocument> {
        FileWrapperDocumentReader(configuration) { wrapper in
            guard let data = wrapper.regularFileContents else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return try DocumentCodec.decode(data)
        }
    }

    nonisolated func writer(configuration: sending WriteConfiguration)
        -> sending FileWrapperDocumentWriter<WorkspaceDocument> {
        FileWrapperDocumentWriter(configuration) { snapshot, _ in
            return FileWrapper(regularFileWithContents: try DocumentCodec.encode(snapshot))
        }
    }

    func snapshot(contentType: UTType) async throws -> sending WorkspaceDocument {
        workspace
    }

    func apply(snapshot: sending WorkspaceDocument, previous: sending WorkspaceDocument?) async throws {
        endTransientChange()
        if let previous, workspace != previous, workspace != snapshot {
            // Never silently discard edits made while an Agent changed the file.
            externalChange = snapshot
        } else {
            workspace = snapshot
        }
    }

    func replace(with replacement: WorkspaceDocument, name: String, undoManager: UndoManager?) {
        endTransientChange()
        guard replacement != workspace else { return }
        let previous = workspace
        registerUndo(previous: previous, name: name, undoManager: undoManager)
        workspace = replacement
    }

    func change(_ name: String, undoManager: UndoManager?, _ edit: (inout WorkspaceDocument) -> Void) {
        endTransientChange()
        var replacement = workspace
        edit(&replacement)
        guard replacement != workspace else { return }
        replacement.revision = UUID()
        replace(with: replacement, name: name, undoManager: undoManager)
    }

    /// Register exactly one undo before the first timer tick. Any ordinary edit or undo
    /// terminates the session, so a later tick cannot overwrite an intervening human edit.
    func beginTransientChange(_ name: String, undoManager: UndoManager?) -> UUID {
        endTransientChange()
        let id = UUID()
        transientOriginal = workspace
        transientName = name
        transientUndoManager = undoManager
        transientUndoRegistered = false
        transientChangeID = id
        return id
    }

    @discardableResult
    func updateTransientChange(_ id: UUID, with replacement: WorkspaceDocument) -> Bool {
        guard transientChangeID == id else { return false }
        guard replacement != workspace else { return true }
        if !transientUndoRegistered, let original = transientOriginal {
            registerUndo(previous: original, name: transientName, undoManager: transientUndoManager)
            transientUndoRegistered = true
        }
        var changed = replacement
        changed.revision = UUID()
        workspace = changed
        return true
    }

    func endTransientChange(_ id: UUID? = nil) {
        if let id, transientChangeID != id { return }
        transientChangeID = nil
        transientOriginal = nil
        transientUndoManager = nil
        transientUndoRegistered = false
    }

    private func registerUndo(previous: WorkspaceDocument, name: String, undoManager: UndoManager?) {
        undoManager?.registerUndo(withTarget: self) { [weak undoManager] target in
            target.replace(with: previous, name: name, undoManager: undoManager)
        }
        undoManager?.setActionName(name)
    }
}
#endif
