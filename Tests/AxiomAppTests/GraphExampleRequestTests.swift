import AxiomDocument
import Foundation
import XCTest
@testable import AxiomApp

final class GraphExampleRequestTests: XCTestCase {
    private let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func testEditableGraphIsIndependentWithBothExactIntersectionsAndUndo() throws {
        let file = resources.appendingPathComponent("Examples/ParabolaAndLine.axiom")
        let original = try Data(contentsOf: file)
        let template = try DocumentCodec.decode(original)
        let blank = WorkspaceDocument()
        let request = try XCTUnwrap(GraphExampleRequest(workspace: blank, fileURL: nil))
        let graph = try request.load(from: resources)
        XCTAssertEqual(graph.id, blank.id)
        XCTAssertNotEqual(graph.id, template.id)
        XCTAssertNotEqual(graph.revision, blank.revision)
        XCTAssertNotEqual(graph.revision, template.revision)
        XCTAssertEqual(graph.blocks, template.blocks)
        XCTAssertEqual(graph.settings, template.settings)
        XCTAssertTrue(NativePlotWorkflow.opensInPlotView(graph))
        var history = DocumentHistory(blank)
        history.replace(with: graph)
        history.undo()
        XCTAssertEqual(history.current, blank)
        history.redo()
        XCTAssertEqual(history.current, graph)
        let primary = try XCTUnwrap(NativePlotWorkflow.restoredSelection(nil, in: graph))
        let report = try NativePlotWorkflow.analysis(for: primary, in: graph)
        let points = try XCTUnwrap(report.comparisons.first).points.sorted { $0.x < $1.x }
        XCTAssertEqual(points.map(\.exactX), ["-2", "4"])
        XCTAssertEqual(points.map(\.exactY), ["0", "6"])
        XCTAssertTrue(points.allSatisfy(\.isProven))
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: destination) }
        let copy = destination.appendingPathComponent("探索.axiom")
        var changed = graph
        changed.blocks[1].source = "y=x+3"
        let saved = try DocumentStore().save(changed, to: copy)
        XCTAssertEqual(try DocumentStore().load(from: copy), saved)
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    func testPreviouslySavedOrChangedWorkspaceCannotBeReplacedByALateRead() throws {
        let blank = WorkspaceDocument()
        let initial = try XCTUnwrap(GraphExampleRequest(workspace: blank, fileURL: nil))
        XCTAssertNil(GraphExampleRequest(workspace: blank, fileURL: resources.appendingPathComponent("saved.axiom")))
        for update in [
            { (doc: inout WorkspaceDocument) in doc.title = "课程" },
            { $0.variables["a"] = 1 },
            { $0.settings.precision = 30 },
            { $0.blocks.append(MathBlock(source: "1+1")) },
            { $0.mode = .professional },
        ] {
            var changed = blank
            update(&changed)
            XCTAssertNil(GraphExampleRequest(workspace: changed, fileURL: nil))
        }
        var revised = blank
        revised.revision = UUID()
        XCTAssertNotEqual(GraphExampleRequest(workspace: revised, fileURL: nil), initial)
        XCTAssertNotEqual(GraphExampleRequest(workspace: WorkspaceDocument(), fileURL: nil), initial)
        XCTAssertThrowsError(try initial.load(from: resources.appendingPathComponent("Examples")))
    }
}
