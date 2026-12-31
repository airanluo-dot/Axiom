import AxiomDocument
import Foundation

/// An example can populate a pristine untitled window. A save, edit, or
/// document switch during the asynchronous read invalidates the request.
struct GraphExampleRequest: Equatable, Sendable {
    private let documentID: UUID
    private let revision: UUID

    init?(workspace: WorkspaceDocument, fileURL: URL?) {
        guard fileURL == nil,
              workspace == WorkspaceDocument(id: workspace.id, revision: workspace.revision) else { return nil }
        documentID = workspace.id
        revision = workspace.revision
    }

    func load(from resources: URL) throws -> WorkspaceDocument {
        let library = try OfflineLibrary(resources: resources)
        guard let page = library.pages.first(where: { $0.id == "Examples/ParabolaAndLine.axiom" }),
              var sample = page.example, NativePlotWorkflow.opensInPlotView(sample) else {
            throw DocumentError.invalid("未找到内置的抛物线与直线示例。")
        }
        try Task.checkCancellation()
        // Keep the new document's identity and the example's internal block
        // references. No save path ever points back to the application.
        sample.id = documentID
        sample.revision = UUID()
        sample.title = page.title
        return sample
    }
}
