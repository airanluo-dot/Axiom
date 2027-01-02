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
    @ObservationIgnored private weak var transientUndoManager: UndoManager?
    @ObservationIgnored private var transientUndo: ContinuousUndoRegistration?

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
        guard externalChange == nil else { throw CocoaError(.fileWriteFileExists, userInfo: [NSLocalizedDescriptionKey: "请先选择要保留的外部版本或当前编辑，再保存文档。 "]) }
        return workspace
    }

    func apply(snapshot: sending WorkspaceDocument, previous: sending WorkspaceDocument?) async throws {
        endTransientChange()
        // Compare complete contents even when an external editor kept the
        // revision. Adopting the latest snapshot also clears obsolete conflicts.
        let decision = WorkspaceReloadDecision(current: workspace, incoming: snapshot, previous: previous)
        workspace = decision.workspace
        externalChange = decision.externalChange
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

    /// Keep one undo for the entire run. Any ordinary edit or undo
    /// terminates the session, so a later tick cannot overwrite an intervening human edit.
    func beginTransientChange(_ name: String, undoManager: UndoManager?) -> UUID {
        endTransientChange()
        let id = UUID()
        transientUndoManager = undoManager
        transientUndo = ContinuousUndoRegistration(original: workspace, name: name) { [weak self] previous, name, manager in
            self?.replace(with: previous, name: name, undoManager: manager)
        }
        transientChangeID = id
        return id
    }

    @discardableResult
    func updateTransientChange(_ id: UUID, with replacement: WorkspaceDocument) -> Bool {
        guard transientChangeID == id else { return false }
        guard replacement != workspace else { return true }
        transientUndo?.register(with: transientUndoManager)
        var changed = replacement
        changed.revision = UUID()
        workspace = changed
        return true
    }

    func endTransientChange(_ id: UUID? = nil) {
        if let id, transientChangeID != id { return }
        transientChangeID = nil
        transientUndoManager = nil
        transientUndo = nil
    }

    private func registerUndo(previous: WorkspaceDocument, name: String, undoManager: UndoManager?) {
        undoManager?.registerUndo(withTarget: self) { [weak undoManager] target in
            target.replace(with: previous, name: name, undoManager: undoManager)
        }
        undoManager?.setActionName(name)
    }
}

/// Refreshing one private undo target keeps the run atomic while notifying
/// WritableDocument of every change, including ticks after an autosave.
@MainActor
final class ContinuousUndoRegistration {
    private let original: WorkspaceDocument
    private let name: String
    private let restore: (WorkspaceDocument, String, UndoManager?) -> Void

    init(original: WorkspaceDocument, name: String, restore: @escaping (WorkspaceDocument, String, UndoManager?) -> Void) {
        self.original = original; self.name = name; self.restore = restore
    }

    func register(with manager: UndoManager?) {
        guard let manager else { return }
        manager.removeAllActions(withTarget: self)
        // UndoManager's target is unowned. The closure retains this small record;
        // restore captures its document weakly, so the manager cannot form a cycle.
        manager.registerUndo(withTarget: self) { [self, weak manager] _ in
            restore(original, name, manager)
        }
        manager.setActionName(name)
    }
}
#endif
