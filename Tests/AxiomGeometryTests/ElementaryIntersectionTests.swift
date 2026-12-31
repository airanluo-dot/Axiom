import Foundation
import XCTest
@testable import AxiomGeometry

final class ElementaryIntersectionTests: XCTestCase {
    private let origin = GeometryPoint(x: 0, y: 0)
    private func circle(_ radius: Double, x: Double = 0, y: Double = 0) throws -> GeometryValue {
        .circle(try GeometryCircle(center: GeometryPoint(x: x, y: y), radius: radius))
    }
    private func horizontal(_ y: Double) throws -> GeometryValue { .line(try GeometryLine(a: 0, b: 1, c: -y)) }
    private func segment(_ a: GeometryPoint, _ b: GeometryPoint) -> GeometryValue { .segment(GeometrySegment(start: a, end: b)) }
    private func ray(_ x: Double, direction: Double) throws -> GeometryValue {
        .ray(try GeometryRay(origin: GeometryPoint(x: x, y: 0), direction: GeometryPoint(x: direction, y: 0)))
    }
    private func assertInfinite(_ first: GeometryValue, _ second: GeometryValue, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try GeometryOperations.intersections(first, second), file: file, line: line) { error in
            guard case GeometryError.nonUniqueIntersection = error else { return XCTFail("Expected a positive-dimensional intersection, got \(error)", file: file, line: line) }
        }
    }

    func testDiameterIntersectionsRetainBothPointsAcrossBinary64Scales() throws {
        let line = try horizontal(0)
        for radius in [Double.leastNonzeroMagnitude, 1e-200, 1e-12, 1e-6, 1, 1e200] {
            // y=0 gives x=+-r without an approximate oracle or squared Double.
            let expected = [GeometryPoint(x: -radius, y: 0), GeometryPoint(x: radius, y: 0)]
            XCTAssertEqual(try GeometryOperations.intersections(circle(radius), line), expected, "radius=\(radius)")
        }
    }

    func testTwoCirclesUseTheThreeFourFiveIdentityAtSmallAndLargeScales() throws {
        for exponent in [-1000, -500, 0, 500, 1000] {
            let scale = Double(sign: .plus, exponent: exponent, significand: 1)
            let first = try circle(5 * scale), second = try circle(5 * scale, x: 6 * scale)
            // Equal radii put the common chord at x=3s; the 3-4-5 identity
            // gives y=+-4s. Powers of two keep every input/output exact.
            let expected = [GeometryPoint(x: 3 * scale, y: -4 * scale), GeometryPoint(x: 3 * scale, y: 4 * scale)]
            XCTAssertEqual(try GeometryOperations.intersections(first, second), expected, "exponent=\(exponent)")
            XCTAssertEqual(try GeometryOperations.intersections(second, first), expected, "reversed operands")
        }
    }

    func testOneULPInsideOutsideAndExactTangencyHaveDifferentTopology() throws {
        let unit = try circle(1)
        XCTAssertEqual(try GeometryOperations.intersections(unit, horizontal(1)), [GeometryPoint(x: 0, y: 1)])
        XCTAssertTrue(try GeometryOperations.intersections(unit, horizontal(1.0.nextUp), tolerance: 0.1).isEmpty)
        let inside = try GeometryOperations.intersections(unit, horizontal(1.0.nextDown))
        XCTAssertEqual(inside.count, 2)
        XCTAssertLessThan(try XCTUnwrap(inside.first).x, 0)
        XCTAssertGreaterThan(try XCTUnwrap(inside.last).x, 0)
        XCTAssertTrue(inside.allSatisfy { $0.y == 1.0.nextDown })

        XCTAssertTrue(try GeometryOperations.intersections(unit, circle(1, x: 2.0.nextUp), tolerance: 0.1).isEmpty)
        XCTAssertEqual(try GeometryOperations.intersections(unit, circle(1, x: 2)), [GeometryPoint(x: 1, y: 0)])
        XCTAssertEqual(try GeometryOperations.intersections(unit, circle(1, x: 2.0.nextDown)).count, 2)
    }

    func testConcentricAndZeroRadiusCirclesRetainTheirActualDimensions() throws {
        let unit = try circle(1)
        assertInfinite(unit, unit)
        XCTAssertTrue(try GeometryOperations.intersections(unit, circle(2)).isEmpty)
        XCTAssertEqual(try GeometryOperations.intersections(circle(0), circle(0)), [origin])
        XCTAssertEqual(try GeometryOperations.intersections(unit, circle(0, x: 1)), [GeometryPoint(x: 1, y: 0)])
        XCTAssertTrue(try GeometryOperations.intersections(unit, circle(0)).isEmpty)
        XCTAssertEqual(try GeometryOperations.intersections(circle(0), horizontal(0)), [origin])
    }

    func testNearParallelSegmentsHaveOneExactCrossingInsteadOfInfinitePoints() throws {
        let horizontal = segment(origin, GeometryPoint(x: 1, y: 0))
        for offset in [1e-12, 1e-200] {
            let crossing = segment(GeometryPoint(x: 0, y: -offset), GeometryPoint(x: 1, y: offset))
            XCTAssertEqual(try GeometryOperations.intersections(horizontal, crossing), [GeometryPoint(x: 0.5, y: 0)])
        }
    }

    func testCollinearSegmentsAndOppositeRaysDistinguishGapTouchAndOverlap() throws {
        let first = segment(origin, GeometryPoint(x: 1, y: 0))
        let gap = segment(GeometryPoint(x: 1.0.nextUp, y: 0), GeometryPoint(x: 2, y: 0))
        XCTAssertTrue(try GeometryOperations.intersections(first, gap).isEmpty)
        XCTAssertEqual(try GeometryOperations.intersections(first, segment(GeometryPoint(x: 1, y: 0), GeometryPoint(x: 2, y: 0))), [GeometryPoint(x: 1, y: 0)])
        assertInfinite(first, segment(GeometryPoint(x: 0.5, y: 0), GeometryPoint(x: 2, y: 0)))
        XCTAssertTrue(try GeometryOperations.intersections(ray(0, direction: 1), ray(-1, direction: -1)).isEmpty)
        XCTAssertEqual(try GeometryOperations.intersections(ray(0, direction: 1), ray(0, direction: -1)), [origin])
        assertInfinite(try ray(0, direction: 1), try ray(1, direction: -1))
        assertInfinite(try ray(0, direction: 1), try ray(1, direction: 1))
    }

    func testIrrationalCircleRootUsesExactSegmentBoundsBeforeCoordinateRounding() throws {
        let below = 0.8660254037844386 // Exact binary64 value is below sqrt(3)/2.
        let unit = try circle(1), start = GeometryPoint(x: 0, y: 0.5)
        XCTAssertTrue(try GeometryOperations.intersections(unit, segment(start, GeometryPoint(x: below, y: 0.5))).isEmpty)
        XCTAssertTrue(try GeometryOperations.intersections(unit, segment(GeometryPoint(x: -below, y: 0.5), start)).isEmpty)
        let inside = try GeometryOperations.intersections(unit, segment(start, GeometryPoint(x: below.nextUp, y: 0.5)))
        XCTAssertEqual(inside.count, 1)
        XCTAssertEqual(try XCTUnwrap(inside.first).x, below)
        XCTAssertEqual(try XCTUnwrap(inside.first).y, 0.5)
    }

    func testUnrepresentableOrMergedCoordinatesDoNotBecomeAnEmptyOrSingleResult() throws {
        let line = try horizontal(0)
        XCTAssertThrowsError(try GeometryOperations.intersections(circle(1e-30, x: 1), line)) { error in
            XCTAssertTrue(error.localizedDescription.contains("Distinct intersections"))
        }
        XCTAssertThrowsError(try GeometryOperations.intersections(circle(Double.greatestFiniteMagnitude, x: Double.greatestFiniteMagnitude), line)) { error in
            XCTAssertTrue(error.localizedDescription.contains("binary64 range"))
        }
    }

    func testFormerlyUnsupportedArcLineCaseNowUsesItsActualRadianBounds() throws {
        let arc = GeometryValue.arc(try GeometryArc(center: origin, radius: 1, startAngle: 0, sweepAngle: .pi / 2))
        XCTAssertEqual(try GeometryOperations.intersections(arc, horizontal(0)), [GeometryPoint(x: 1, y: 0)])
        let conic = GeometryValue.conic(.ellipse(center: origin, semiMajor: 2, semiMinor: 1, rotation: 0))
        // The ellipse meets the supporting circle at (0,+-1). The stored
        // binary64 pi/2 is below the true angle, so neither point is on this arc.
        XCTAssertTrue(try GeometryOperations.intersections(arc, conic).isEmpty)
        let rotated = GeometryValue.conic(.ellipse(center: origin, semiMajor: 2, semiMinor: 1, rotation: .pi/4))
        XCTAssertThrowsError(try GeometryOperations.intersections(arc, rotated)) { error in
            guard case GeometryError.unsupported = error else { return XCTFail("Expected explicit unsupported arc-conic, got \(error)") }
        }
    }

    func testCancelledIntersectionDoesNotReturnAComputedCandidate() async throws {
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try GeometryOperations.intersections(.circle(GeometryCircle(center: GeometryPoint(x: 0, y: 0), radius: 1)), .line(GeometryLine(a: 0, b: 1, c: 0)))
        }
        do { _ = try await task.value; XCTFail("The cancelled intersection must stop") }
        catch is CancellationError { }
    }
}
