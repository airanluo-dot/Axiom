import Foundation
import XCTest
import AxiomDocument
@testable import AxiomAutomation

final class WorkspaceFeatureSelectionTests: XCTestCase {
    private func analyze(_ args: [String: JSONValue], root: URL? = nil) throws -> FunctionFeatureAnalysis {
        try AutomationService(rootURL: root).execute(.init(operation: "analyze", arguments: args))
            .decode(FunctionFeatureAnalysis.self)
    }

    func testVisiblePlotIDsKeepDocumentOrderAndDuplicateSources() throws {
        let selected = MathBlock(kind: .plot2D, source: "y=a*x")
        let repeated = MathBlock(kind: .plot2D, source: "y=4")
        let other = MathBlock(kind: .plot2D, source: "y=4")
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=2"), repeated,
            MathBlock(kind: .plot2D, source: "y=-x", enabled: false), selected,
            MathBlock(kind: .plot2D, source: " \n"), MathBlock(kind: .note, source: "y=-x"), other],
            settings: .init(xMin: 1, xMax: 3))
        let args: [String: JSONValue] = ["blockID": .string(selected.id.uuidString), "document": try .from(document)]
        let report = try analyze(args)
        XCTAssertEqual(report.selection?.blockID, selected.id)
        XCTAssertEqual(report.selection?.revision, document.revision)
        XCTAssertEqual(report.selection?.comparisonIDs, [repeated.id, other.id])
        XCTAssertEqual(report.selection?.omittedComparisonCount, 0)
        XCTAssertEqual(report.searchInterval, [1, 3])
        XCTAssertEqual(report.comparisons.flatMap(\.points).map(\.exactX), ["2", "2"])
        let narrowed = try analyze(args.merging(["upper": .number(1.5)]) { _, rhs in rhs })
        XCTAssertTrue(narrowed.comparisons.flatMap(\.points).isEmpty)
        XCTAssertEqual(narrowed.searchInterval, [1, 1.5])
    }

    func testBoundedAutomaticComparisonReportsOmissionsAndKeepsFailuresLocal() throws {
        let selected = MathBlock(kind: .plot2D, source: "y=x")
        let unsupported = MathBlock(kind: .plot2D, source: "x²+y²=4")
        let graphs = [unsupported] + (1...33).map { MathBlock(kind: .plot2D, source: "y=\($0)") }
        let document = WorkspaceDocument(blocks: [selected] + graphs)
        let result = try analyze(["blockID": .string(selected.id.uuidString), "document": try .from(document)])
        XCTAssertEqual(result.selection?.omittedComparisonCount, 2)
        XCTAssertEqual(result.selection?.comparisonIDs, Array(graphs.prefix(32)).map(\.id))
        XCTAssertEqual(result.comparisons.count, 32)
        XCTAssertNotNil(result.comparisons[0].diagnostic)
        XCTAssertEqual(result.comparisons[1].points.first?.exactX, "1")
    }

    func testRejectsAmbiguityMissingSourcesAndPathsOutsideRoot() throws {
        let plot = MathBlock(kind: .plot2D, source: "y=x")
        let doc = try JSONValue.from(WorkspaceDocument(blocks: [plot]))
        let id = JSONValue.string(plot.id.uuidString)
        for args: [String: JSONValue] in [
            ["document": doc, "blockID": id, "expression": .string("x")],
            ["document": doc, "blockID": id, "compareExpressions": .array([])],
            ["blockID": id], ["document": doc, "blockID": .string("invalid")],
            ["document": doc, "blockID": .string(UUID().uuidString)],
            ["document": doc, "blockID": id, "path": .string("another.axiom")],
            ["expression": .string("x"), "path": .string("another.axiom")]
        ] {
            XCTAssertThrowsError(try analyze(args))
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertThrowsError(try analyze(["path": .string("../other.axiom"), "blockID": id], root: root)) { error in
            guard case AutomationError.pathOutsideRoot = error else { return XCTFail("Wrong error \(error)") }
        }
        let legacy = try analyze(["expression": .string("x")])
        XCTAssertNil(legacy.selection)
        XCTAssertTrue(legacy.comparisons.isEmpty)
        let schema = try XCTUnwrap(AutomationService().toolDescriptors.first { $0.name == "analyze" }?.inputSchema)
        XCTAssertEqual(schema["properties"]["blockID"]["format"], .string("uuid"))
        XCTAssertEqual(schema["oneOf"].arrayValue?.count, 2)
    }
}
