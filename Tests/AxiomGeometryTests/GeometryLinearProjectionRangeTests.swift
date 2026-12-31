import Foundation
import XCTest
import AxiomMath
@testable import AxiomGeometry

final class GeometryLinearProjectionRangeTests: XCTestCase {
    private func point(_ id: String, _ value: GeometryPoint) -> GeometryNode {
        GeometryNode(id: id, label: id, construction: .freePoint(value))
    }
    private func segment(_ start: GeometryPoint, _ end: GeometryPoint, parameter: Double = 0.5) -> GeometryDocument {
        GeometryDocument(nodes: [
            point("a", start), point("b", end),
            GeometryNode(id: "s", label: "s", construction: .segment(from: "a", to: "b")),
            GeometryNode(id: "g", label: "g", construction: .pointOnSegment(segment: "s", parameter: parameter))
        ])
    }
    private func reopened(_ document: GeometryDocument) throws -> GeometryDocument {
        let result = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(document))
        XCTAssertEqual(result, document)
        return result
    }
    private func glider(_ document: GeometryDocument) throws -> GeometryPoint {
        guard case .point(let value)? = try reopened(document).evaluate()["g"] else {
            throw GeometryError.wrongType("g")
        }
        return value
    }
    private func parameter(_ document: GeometryDocument) throws -> Double {
        guard case .pointOnSegment(_, let value)? = document.nodes.first(where: { $0.id == "g" })?.construction else {
            throw GeometryError.wrongType("g")
        }
        return value
    }

    func testSegmentInterpolationRoundsTheFinalCoordinateOnce() {
        let tiny = Double.leastNonzeroMagnitude
        for (start, end, expected) in [(tiny, tiny, tiny), (tiny, 2 * tiny, 2 * tiny), (-tiny, -2 * tiny, -2 * tiny)] {
            let value = GeometrySegment(start: .init(x: start, y: 0), end: .init(x: end, y: 0)).point(at: 0.5)
            XCTAssertEqual(value.x, expected)
        }
    }

    func testNativeDocumentSegmentInterpolationSurvivesReopening() throws {
        let tiny = Double.leastNonzeroMagnitude
        for (start, end, expected) in [(tiny, tiny, tiny), (tiny, 2 * tiny, 2 * tiny)] {
            XCTAssertEqual(try glider(segment(.init(x: start, y: 0), .init(x: end, y: 0))).x, expected)
        }
    }

    func testNonzeroUnrepresentableGliderCoordinateIsAnError() {
        let document = segment(.init(x: 0, y: 0), .init(x: Double.leastNonzeroMagnitude, y: 0))
        XCTAssertThrowsError(try document.evaluate())
    }

    func testSegmentEndpointsAndConstantSignedZeroAxesArePreserved() {
        let first = GeometryPoint(x: -3, y: -0.0), last = GeometryPoint(x: 5, y: -0.0)
        let value = GeometrySegment(start: first, end: last)
        XCTAssertEqual(value.point(at: 0), first)
        XCTAssertEqual(value.point(at: 1), last)
        XCTAssertEqual(value.point(at: 0.25).y.bitPattern, (-0.0).bitPattern)
        XCTAssertEqual(value.point(at: 0.25).x, -1)
        XCTAssertFalse(value.point(at: .nan).isFinite)
    }

    func testDraggingUsesTheUnroundedProjectionRatio() throws {
        for scale: Double in [0x1p900, 0x1p-900, Double.leastNonzeroMagnitude] {
            var document = segment(.init(x: 0, y: 0), .init(x: 4 * scale, y: 0))
            try document.movePoint(id: "g", to: .init(x: scale, y: scale))
            XCTAssertEqual(try parameter(document), 0.25, "scale=\(scale)")
            XCTAssertEqual(try glider(document), .init(x: scale, y: 0))
        }
        let largest = Double.greatestFiniteMagnitude
        var opposite = segment(.init(x: -largest, y: 0), .init(x: largest, y: 0))
        try opposite.movePoint(id: "g", to: .init(x: 0, y: 1))
        XCTAssertEqual(try parameter(opposite), 0.5)
        XCTAssertEqual(try glider(opposite), .init(x: 0, y: 0))
    }

    func testDraggingClampsAndRejectsDegenerateSegments() throws {
        for (x, expected): (Double, Double) in [(-1, 0), (5, 1)] {
            var document = segment(.init(x: 0, y: 0), .init(x: 4, y: 0))
            try document.movePoint(id: "g", to: .init(x: x, y: 2))
            XCTAssertEqual(try parameter(document), expected)
        }
        var zero = segment(.init(x: 1, y: 1), .init(x: 1, y: 1))
        XCTAssertThrowsError(try zero.movePoint(id: "g", to: .init(x: 2, y: 2)))
    }

    func testLineDistanceCancelsBeforeProjection() throws {
        let largest = Double.greatestFiniteMagnitude
        let offset = 0.75 * largest
        let line = try GeometryLine(through: .init(x: offset, y: 0), and: .init(x: 0, y: offset))
        let exact = try Rational(exactBinary64: line.a) * Rational(exactBinary64: largest)
            + Rational(exactBinary64: line.b) * Rational(exactBinary64: largest)
            + Rational(exactBinary64: line.c)
        let expected = try exact.roundedBinary64()
        XCTAssertTrue(expected.isFinite)
        let value = line.signedDistance(to: .init(x: largest, y: largest))
        XCTAssertTrue(value.isFinite)
        XCTAssertEqual(value, expected, accuracy: 2 * expected.ulp)
        XCTAssertFalse(line.signedDistance(to: .init(x: .infinity, y: 0)).isFinite)
    }

    func testPointOnLineResidualCancelsBeforeProjectionAndReopens() throws {
        let largest = Double.greatestFiniteMagnitude, offset = 0.75 * largest
        let document = GeometryDocument(nodes: [
            point("a", .init(x: offset, y: 0)), point("b", .init(x: 0, y: offset)),
            point("p", .init(x: largest, y: largest)),
            GeometryNode(id: "l", construction: .line(through: "a", and: "b"))
        ], constraints: [.pointOnLine(point: "p", line: "l")])
        let values = try reopened(document).constraintResiduals()
        XCTAssertEqual(values.count, 1)
        XCTAssertTrue(values[0].isFinite)
        XCTAssertGreaterThan(values[0], 0)
    }

    func testNonzeroPointOnLineResidualCannotUnderflowIntoZero() throws {
        let nodes = [
            point("a", .init(x: 0, y: 0)), point("b", .init(x: 1, y: -0.25)),
            point("p", .init(x: Double.leastNonzeroMagnitude, y: 0)),
            GeometryNode(id: "l", construction: .line(through: "a", and: "b"))
        ]
        let document = GeometryDocument(nodes: nodes, constraints: [.pointOnLine(point: "p", line: "l")])
        XCTAssertThrowsError(try reopened(document).constraintResiduals())
        var exactZero = document
        exactZero.nodes[2].construction = .freePoint(.init(x: 0, y: 0))
        XCTAssertEqual(try reopened(exactZero).constraintResiduals(), [0])
    }

    func testSharedSegmentOperationsRetainExactValuesAndDimensionChecks() throws {
        let first = try MathPoint([.integer(0), .integer(0)])
        let last = try MathPoint([.integer(4), .integer(0)])
        let source = try MathSegment(start: first, end: last)
        let parameter = MathValue.exact(try Rational(1, 4))
        let result = try source.interpolated(at: parameter)
        XCTAssertTrue(result.isExact)
        XCTAssertEqual(result, try MathPoint([.integer(1), .integer(0)]))
        let nearest = try source.closestParameter(to: MathPoint([.integer(1), .integer(1)]))
        XCTAssertTrue(nearest.isExact)
        XCTAssertEqual(nearest, parameter)
        XCTAssertFalse(try source.interpolated(at: .real(0.25)).isExact)
        XCTAssertThrowsError(try source.closestParameter(to: MathPoint([.integer(0), .integer(0), .integer(0)])))
        XCTAssertEqual(try source.interpolated(at: .integer(2)),
                       try MathPoint([.integer(8), .integer(0)]))
    }

    func testUnrepresentableDragParameterLeavesTheDocumentUnchanged() throws {
        var document = segment(.init(x: 0, y: 0), .init(x: Double.greatestFiniteMagnitude, y: 0))
        let original = document
        XCTAssertThrowsError(try document.movePoint(id: "g", to: .init(x: Double.leastNonzeroMagnitude, y: 0)))
        XCTAssertEqual(document, original)
        XCTAssertThrowsError(try GeometrySegment(start: .init(x: 0, y: 0), end: .init(x: 1, y: 0))
            .interpolated(at: .infinity))
    }
}
