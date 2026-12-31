import Foundation
import XCTest
import AxiomMath
import AxiomGeometry
import AxiomDocument
@testable import AxiomAutomation

final class WorkspaceLinearRangeTests: XCTestCase {
    private func point(_ name: String, _ x: Double, _ y: Double) -> GeometryNode {
        .init(id: name, construction: .freePoint(.init(x: x, y: y)))
    }

    func testRawDecimalCoordinatesDefineTheSameLinearSupportAtExtremeScales() throws {
        for r in [0.75 * Double.greatestFiniteMagnitude, 0x1p-900, Double.leastNonzeroMagnitude * 4] {
            let geometry = GeometryDocument(nodes: [
                point("a", r, 0), point("b", 0, r), .init(id: "l", construction: .line(through: "a", and: "b"))
            ])
            let native = try geometry.evaluate()
            let workspace = try WorkspaceGeometryEvaluator.evaluate(geometry)
            XCTAssertTrue(workspace.renderErrors.isEmpty)
            XCTAssertEqual(workspace.renderValues["l"], native["l"])
            XCTAssertEqual(workspace.values["l"]?.isExact, false)
        }
    }

    func testExtremeLineProjectionAndDragDoNotFormInfiniteIntermediateDisplacements() throws {
        let m = Double.greatestFiniteMagnitude
        let line = try GeometryLine(a: 1, b: 0, c: m)
        let target = GeometryPoint(x: m, y: 5)
        XCTAssertEqual(line.projection(of: target), .init(x: -m, y: 5))
        var geometry = GeometryDocument(nodes: [
            point("a", -m, 0), point("b", -m, 1),
            GeometryNode(id: "l", construction: .line(through: "a", and: "b")),
            GeometryNode(id: "g", construction: .pointOnLine(line: "l", parameter: 0))
        ])
        try geometry.movePoint(id: "g", to: target)
        XCTAssertEqual(try geometry.evaluate()["g"], .point(.init(x: -m, y: 5)))
        let shared = try WorkspaceGeometryEvaluator.movingPoint("g", to: .init(x: m, y: -2), in: geometry)
        XCTAssertEqual(try WorkspaceGeometryEvaluator.evaluate(shared).renderValues["g"], .point(.init(x: -m, y: -2)))
    }

    func testStoredPointRetainsRealTypeThroughoutArcMotion() throws {
        for radius: Double in [1, 3, 12] {
            let geometry = GeometryDocument(nodes: [
                point("O", 0, 0), point("A", radius, 0), point("B", 0, radius),
                .init(id: "arc", construction: .arc(center: "O", start: "A", end: "B", counterclockwise: true)),
                .init(id: "axis", construction: .line(through: "O", and: "B")),
                .init(id: "hit", construction: .intersection(first: "arc", second: "axis", branch: 0))
            ])
            let snapshot = try WorkspaceGeometryEvaluator.evaluate(geometry)
            XCTAssertEqual(snapshot.values["A"]?.pointValue?.x, .real(radius))
            XCTAssertEqual(snapshot.values["hit"]?.pointValue?.y, .real(radius))
            let moved = try WorkspaceGeometryEvaluator.movingPoint("B", to: .init(x: 0, y: -radius), in: geometry)
            let changed = try WorkspaceGeometryEvaluator.evaluate(moved)
            XCTAssertEqual(changed.values["B"]?.pointValue?.y, .real(-radius))
            XCTAssertEqual(changed.values["hit"]?.pointValue?.y, .real(-radius))
        }
    }

    func testStoredNonintegralSupportsRemainApproximateAndDynamic() throws {
        var geometry = GeometryDocument(nodes: [
            point("a", 0.1, 0), point("b", 4, 0),
            .init(id: "l", construction: .line(through: "a", and: "b"))
        ])
        XCTAssertEqual(try WorkspaceGeometryEvaluator.evaluate(geometry).values["l"]?.isExact, false)
        geometry.nodes[0].parameterExpressions = ["x":"a", "y":"0"]
        for a: Double in [0.1, 0.5] {
            let result = try WorkspaceGeometryEvaluator.evaluate(geometry, in: WorkspaceDocument(variables: ["a": a]))
            XCTAssertEqual(result.values["a"]?.pointValue?.x, .real(a))
            XCTAssertEqual(result.values["l"]?.isExact, false)
        }
    }

    func testSingularMidpointKeepsTypedMachineErrorAndLabeledDocumentDiagnostic() throws {
        let geometry = GeometryDocument(nodes: [
            point("a", 0, 0), point("b", Double.leastNonzeroMagnitude, 0),
            .init(id: "segment", construction: .segment(from: "a", to: "b")),
            .init(id: "g", label: "Unresolved midpoint", construction: .pointOnSegment(segment: "segment", parameter: 0.5))
        ])
        let block = MathBlock(kind: .geometry, title: "Geometry test", source: try WorkspaceGeometryBindings.encode(geometry))
        let workspace = WorkspaceDocument(blocks: [block])
        let result = WorkspaceEvaluator.evaluate(workspace)
        XCTAssertTrue(try XCTUnwrap(result.diagnostics.first).contains("Unresolved midpoint"))
        XCTAssertThrowsError(try WorkspaceEvaluator.makeEngine(workspace)) {
            XCTAssertEqual(($0 as? MathError)?.code, "resource_limit")
        }
    }
}
