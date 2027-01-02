import Foundation
import AxiomDocument

/// A control may retain its binding after a document reload or a block reorder.
/// Resolve the block again for every access; the captured value is only a safe
/// display fallback while SwiftUI removes a control for a deleted block.
struct NativeBlockAccess: Sendable {
    private let documentID: UUID
    private let fallback: MathBlock

    init(_ block: MathBlock, in document: WorkspaceDocument) {
        documentID = document.id
        fallback = block
    }

    func read(in document: WorkspaceDocument) -> MathBlock {
        guard document.id == documentID,
              let block = document.blocks.first(where: { $0.id == fallback.id }) else { return fallback }
        return block
    }

    /// Apply only the requested field edit to the current block. Never restore
    /// the captured snapshot over newer source, style, or interaction fields.
    @discardableResult
    func update(in document: inout WorkspaceDocument, _ edit: (inout MathBlock) -> Void) -> Bool {
        guard document.id == documentID,
              let index = document.blocks.firstIndex(where: { $0.id == fallback.id }) else { return false }
        var block = document.blocks[index]
        edit(&block)
        guard block != document.blocks[index] else { return false }
        document.blocks[index] = block
        return true
    }
}
