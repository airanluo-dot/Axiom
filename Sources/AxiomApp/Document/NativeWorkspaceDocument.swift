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
        if let previous, workspace != previous, workspace != snapshot {
            // Never silently discard edits made while an Agent changed the file.
            externalChange = snapshot
        } else {
            workspace = snapshot
        }
    }

    func replace(with replacement: WorkspaceDocument, name: String, undoManager: UndoManager?) {
        guard replacement != workspace else { return }
        let previous = workspace
        undoManager?.registerUndo(withTarget: self) { target in
            target.replace(with: previous, name: name, undoManager: undoManager)
        }
        undoManager?.setActionName(name)
        workspace = replacement
    }

    func change(_ name: String, undoManager: UndoManager?, _ edit: (inout WorkspaceDocument) -> Void) {
        var replacement = workspace
        edit(&replacement)
        guard replacement != workspace else { return }
        replacement.revision = UUID()
        replace(with: replacement, name: name, undoManager: undoManager)
    }
}
#endif
