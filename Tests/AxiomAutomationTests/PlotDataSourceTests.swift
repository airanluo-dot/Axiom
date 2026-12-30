import Foundation
import XCTest
import AxiomMath
import AxiomPlot
import AxiomDocument
@testable import AxiomAutomation

final class PlotDataSourceTests: XCTestCase {
    func testTypedPointsStayDiscreteAndPolylinePreservesTheirSuppliedOrder() throws {
        let document = WorkspaceDocument()
        let bounds = PlotBounds2D()
        let discrete = try WorkspacePlotter.curve2D(source: "[(2,3),(1,4),(2,3)]", document: document, bounds: bounds)
        let expected = [Point2D(x: 2, y: 3), Point2D(x: 1, y: 4), Point2D(x: 2, y: 3)]
        XCTAssertEqual(discrete.segments, expected.map { [$0] })
        let connected = try WorkspacePlotter.curve2D(source: "polyline([(2,3),(1,4),(2,3)])", document: document, bounds: bounds)
        XCTAssertEqual(connected.segments, [expected])
        XCTAssertEqual(connected.evaluationCount, 1)
        XCTAssertFalse(connected.warnings.isEmpty)
        let point = try WorkspacePlotter.curve2D(source: "(1/2,3)", document: document, bounds: bounds)
        XCTAssertEqual(point.segments, [[Point2D(x: 0.5, y: 3)]])
        XCTAssertThrowsError(try WorkspacePlotter.curve2D(source: "[[1,2],[3,4]]", document: document, bounds: bounds))
        XCTAssertThrowsError(try WorkspacePlotter.curve2D(source: "polyline([1,2])", document: document, bounds: bounds))
        XCTAssertThrowsError(try WorkspacePlotter.curve2D(source: "(1,2,3)", document: document, bounds: bounds))
    }

    func testTableCoordinateListsUseSharedBroadcastingAndRejectUnequalLengths() throws {
        let table = MathBlock(kind: .table, table: TableData(columns: ["times", "states", "depths"], rows: [["0", "2", "3"], ["0.125", "4", "7"], ["0.5", "5", "9"]]))
        let document = WorkspaceDocument(blocks: [table])
        let value = try WorkspaceEvaluator.makeEngine(document).0.evaluate("(times,states)")
        let expected = try XCTUnwrap(value.listValue).map { try XCTUnwrap($0.pointValue).coordinates.map { try $0.requireReal() } }
        let curve = try WorkspacePlotter.curve2D(source: "polyline((times,states))", document: document, bounds: .init())
        XCTAssertEqual(curve.segments[0].map { [$0.x, $0.y] }, expected)
        let space = try WorkspacePlotter.curve3D(source: "polyline((times,states,depths))", document: document)
        XCTAssertEqual(space.segments[0].map(\.z), [3, 7, 9])
        XCTAssertThrowsError(try WorkspacePlotter.curve2D(source: "polyline(([1,2],[3]))", document: document, bounds: .init()))
        XCTAssertThrowsError(try WorkspacePlotter.curve3D(source: "polyline([(1,2)])", document: document))
    }

    func testFreeParametersAndAnExistingPolylineFunctionKeepTheirMeaning() throws {
        let bounds = PlotBounds2D(xMin: -2, xMax: 2, yMin: -3, yMax: 5)
        let curve = try WorkspacePlotter.curve2D(source: "(t,t^2)", document: .init(), bounds: bounds, samples: 32)
        XCTAssertGreaterThan(curve.segments.flatMap { $0 }.count, 20)
        for point in curve.segments.flatMap({ $0 }) { XCTAssertEqual(point.y, point.x * point.x, accuracy: 1e-12) }
        let space = try WorkspacePlotter.curve3D(source: "(t,t^2,t^3)", document: .init(), range: -1...1, samples: 32)
        XCTAssertGreaterThan(space.segments.flatMap { $0 }.count, 20)
        let surface = try WorkspacePlotter.mesh3D(source: "(u,v,u+v)", document: .init(), bounds: .init(), resolution: 4)
        XCTAssertFalse(surface.triangles.isEmpty)
        let custom = WorkspaceDocument(blocks: [MathBlock(source: "polyline(p)=2*p")])
        let actual = try WorkspacePlotter.curve2D(source: "polyline([(1,2),(3,4)])", document: custom, bounds: bounds)
        XCTAssertEqual(actual.segments, [[Point2D(x: 2, y: 4)], [Point2D(x: 6, y: 8)]])
        XCTAssertThrowsError(try WorkspacePlotter.curve2D(source: "polyline((t,t^2))", document: .init(), bounds: bounds))
    }

    func testPlotAPIAndSVGExportUseTheSameStoredPointSource() throws {
        let graph = MathBlock(kind: .plot2D, source: "polyline((sampleTime,sampleValue))")
        let document = WorkspaceDocument(blocks: [
            MathBlock(kind: .table, table: TableData(columns: ["sampleTime", "sampleValue"], rows: [["0", "0"], ["1", "2"], ["3", "1"]])), graph
        ])
        let service = AutomationService()
        let reply = try service.execute(.init(operation: "plot2d", arguments: ["expression": .string(graph.source), "document": try .from(document)]))
        let curve = try reply["curve"].decode(Curve2D.self)
        XCTAssertEqual(curve.segments[0], [Point2D(x: 0, y: 0), Point2D(x: 1, y: 2), Point2D(x: 3, y: 1)])
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Axiom-Point-Export-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("trajectory.svg")
        let exported = try service.execute(.init(operation: "export", arguments: ["format": .string("svg"), "document": try .from(document),
            "blockID": .string(graph.id.uuidString), "destination": .string(destination.path)]))
        XCTAssertEqual(exported["scope"].stringValue, "graph")
        let svg = try String(contentsOf: destination, encoding: .utf8)
        XCTAssertTrue(svg.contains("<svg"))
        XCTAssertTrue(svg.contains("stroke=\"url(#color-edge-0)\""))
        XCTAssertTrue(svg.contains("stroke=\"url(#color-edge-1)\""))
        XCTAssertFalse(svg.contains("id=\"color-edge-2\""))
        XCTAssertFalse(svg.contains("NaN"))
    }
}
