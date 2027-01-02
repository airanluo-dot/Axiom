import Foundation
import XCTest
import AxiomAutomation
import AxiomDocument
@testable import AxiomApp

final class NativeBlockAccessTests: XCTestCase {
    func testRetainedControlFollowsBlockAfterReorderingAndIgnoresDeletion() {
        let first = MathBlock(kind: .note, source: "Keep this note")
        let selected = MathBlock(kind: .plot2D, source: "y=x", style: .init(color: "#FF0000"))
        var document = WorkspaceDocument(blocks: [first, selected])
        let access = NativeBlockAccess(selected, in: document)

        // A surviving native editor can keep the original binding after the
        // preceding block is removed. Its old array index is now out of range.
        document.blocks.removeFirst()
        XCTAssertEqual(access.read(in: document), selected)
        XCTAssertTrue(access.update(in: &document) { $0.style.lineWidth = 4 })
        XCTAssertEqual(document.blocks.first?.id, selected.id)
        XCTAssertEqual(document.blocks.first?.style.lineWidth, 4)

        let replacement = MathBlock(kind: .plot2D, source: "y=2x")
        document.blocks = [replacement]
        let afterDeletion = document
        XCTAssertEqual(access.read(in: document), selected, "A disappearing control has a safe display fallback")
        var applied = false
        XCTAssertFalse(access.update(in: &document) { applied = true; $0.style.color = "#00FF00" })
        XCTAssertFalse(applied)
        XCTAssertEqual(document, afterDeletion, "A late color-panel callback must not edit the replacement block")
        document.blocks.removeAll()
        XCTAssertEqual(access.read(in: document), selected)
        XCTAssertFalse(access.update(in: &document) { $0.style.opacity = 0.5 })
        XCTAssertTrue(document.blocks.isEmpty)
    }

    func testSameRevisionEditsPreserveNewSourceAndUnrelatedFields() throws {
        let selected = MathBlock(kind: .plot2D, source: "y=x", interaction: .init(xTarget: "a"))
        var document = WorkspaceDocument(blocks: [selected])
        let originalRevision = document.revision
        let access = NativeBlockAccess(selected, in: document)
        document.title = "Changed outside Axiom"
        document.blocks[0].source = "y=2x"
        document.blocks[0].title = "New title"
        document.blocks[0].style.color = "#12345680"
        document.blocks[0].style.opacity = 0.4
        document.blocks[0].style.colorScope = .objects
        document.blocks[0].interaction = .init(dragMode: .y, xTarget: "newX", yTarget: "newY", clickAction: "a -> a+2")
        let external = try DocumentCodec.decode(DocumentCodec.encode(document))
        XCTAssertEqual(external.revision, originalRevision)
        document = external
        XCTAssertEqual(access.read(in: document), external.blocks[0])

        XCTAssertTrue(access.update(in: &document) { $0.style.lineWidth = 3 })
        XCTAssertTrue(access.update(in: &document) { block in
            var interaction = block.interaction ?? .init()
            interaction.xTarget = "b"
            block.interaction = interaction
        })
        var expected = external
        expected.blocks[0].style.lineWidth = 3
        expected.blocks[0].interaction?.xTarget = "b"
        XCTAssertEqual(document, expected, "Edit only the current field; do not restore the captured block")
        XCTAssertEqual(document.revision, originalRevision, "Revision is managed by the document adapter")
        XCTAssertFalse(access.update(in: &document) { $0.style.lineWidth = 3 }, "An unchanged callback creates no undo entry")
    }

    func testDefinitionAndColumnEditsStillEvaluateTheIntendedBlockAfterReordering() throws {
        let note = MathBlock(kind: .note, source: "Layout note")
        let definition = MathBlock(source: "x=7")
        let expression = MathBlock(source: "x+1")
        var document = WorkspaceDocument(blocks: [note, definition, expression], settings: .init(notebookColumns: 2))
        let access = NativeBlockAccess(definition, in: document)
        document.blocks.swapAt(0, 1)
        XCTAssertTrue(access.update(in: &document) { $0.isValueDefinition = true })
        XCTAssertTrue(access.update(in: &document) { $0.column = 1 })
        let reopened = try DocumentCodec.decode(DocumentCodec.encode(document))
        let result = WorkspaceEvaluator.evaluate(reopened)
        XCTAssertEqual(result.variables["x"], 7)
        XCTAssertEqual(result.results[expression.id]?.text, "8")
        XCTAssertEqual(reopened.blocks.first?.id, definition.id)
        XCTAssertEqual(reopened.blocks.first?.column, 1)
        XCTAssertEqual(reopened.blocks[1], note, "The old index now contains a note and must remain untouched")
    }

    func testStatisticalSettingsUseReopenedCurrentSourceAndConfiguration() throws {
        let selected = MathBlock(kind: .plot2D, source: "histogram([1,1,2,4],2)", statisticalPlot: .init())
        let note = MathBlock(kind: .note, source: "Do not edit")
        var document = WorkspaceDocument(blocks: [note, selected])
        let access = NativeBlockAccess(selected, in: document)
        let revision = document.revision
        document.blocks.swapAt(0, 1)
        document.blocks[0].source = "histogram([0,0,1,3],2)"
        document.blocks[0].statisticalPlot = .init(alignment: "left", verticalOffset: 4, boxHeight: 2)
        document = try DocumentCodec.decode(DocumentCodec.encode(document))
        var configuration = try XCTUnwrap(access.read(in: document).statisticalPlot)
        configuration.scale = "density"
        XCTAssertTrue(access.update(in: &document) { $0.statisticalPlot = configuration })
        let reopened = try DocumentCodec.decode(DocumentCodec.encode(document))
        let block = access.read(in: reopened)
        XCTAssertEqual(reopened.revision, revision)
        XCTAssertEqual(block.source, "histogram([0,0,1,3],2)")
        XCTAssertEqual(block.statisticalPlot?.verticalOffset, 4)
        XCTAssertEqual(block.statisticalPlot?.boxHeight, 2)
        XCTAssertEqual(reopened.blocks[1], note)
        guard case .statistics(let series) = try NativePlotWorkflow.inspect(block, in: reopened) else {
            return XCTFail("Expected the real histogram engine")
        }
        let histogram = try XCTUnwrap(series.members.first?.geometry?.chart.histogram)
        XCTAssertEqual(histogram.bins.map(\.lower), [0, 2])
        XCTAssertEqual(histogram.bins.map(\.height), [0.375, 0.125])
    }

    func testAccessIsScopedToDocumentAndIndependentWindowState() {
        let block = MathBlock(kind: .plot2D, source: "y=x")
        let original = WorkspaceDocument(blocks: [block])
        var firstWindow = original, secondWindow = original
        let firstAccess = NativeBlockAccess(block, in: firstWindow)
        let secondAccess = NativeBlockAccess(block, in: secondWindow)
        XCTAssertTrue(firstAccess.update(in: &firstWindow) { $0.style.lineWidth = 4 })
        XCTAssertEqual(secondWindow, original)
        XCTAssertTrue(secondAccess.update(in: &secondWindow) { $0.style.opacity = 0.5 })
        XCTAssertEqual(firstAccess.read(in: firstWindow).style.opacity, 1)
        XCTAssertEqual(secondAccess.read(in: secondWindow).style.lineWidth, 2)

        // A copied block may keep its UUID in another document. It is still
        // outside the old inspector control's editing context.
        var otherDocument = original
        otherDocument.id = UUID()
        otherDocument.blocks[0].source = "y=3x"
        let untouched = otherDocument
        XCTAssertEqual(firstAccess.read(in: otherDocument), block)
        XCTAssertFalse(firstAccess.update(in: &otherDocument) { $0.column = 1 })
        XCTAssertEqual(otherDocument, untouched)
    }

    func testRetainedControlTracksUndoRedoAndCannotResurrectDeletedBlock() {
        let first = MathBlock(kind: .note, source: "First")
        let selected = MathBlock(kind: .plot2D, source: "y=x")
        let original = WorkspaceDocument(blocks: [first, selected])
        let access = NativeBlockAccess(selected, in: original)
        var history = DocumentHistory(original)
        var changed = history.current
        changed.blocks.swapAt(0, 1)
        history.replace(with: changed)
        XCTAssertTrue(access.update(in: &changed) { $0.style.lineWidth = 5 })
        history.replace(with: changed)
        history.undo(renewRevision: true)
        XCTAssertEqual(access.read(in: history.current).style.lineWidth, 2)
        history.undo(renewRevision: true)
        XCTAssertEqual(history.current.blocks.map(\.id), original.blocks.map(\.id))
        history.redo(renewRevision: true)
        history.redo(renewRevision: true)
        XCTAssertEqual(access.read(in: history.current).style.lineWidth, 5)

        changed = history.current
        changed.blocks.removeAll { $0.id == selected.id }
        history.replace(with: changed)
        let deleted = history.current
        XCTAssertFalse(access.update(in: &changed) { $0.style.lineWidth = 6 })
        history.replace(with: changed)
        XCTAssertEqual(history.current, deleted)
        history.undo(renewRevision: true)
        XCTAssertEqual(access.read(in: history.current).style.lineWidth, 5)
        changed = history.current
        XCTAssertTrue(access.update(in: &changed) { $0.style.lineWidth = 6 })
        history.replace(with: changed)
        XCTAssertFalse(history.canRedo)
        XCTAssertEqual(access.read(in: history.current).style.lineWidth, 6)
        XCTAssertEqual(history.current.blocks.first(where: { $0.id == first.id }), first)
    }
}
