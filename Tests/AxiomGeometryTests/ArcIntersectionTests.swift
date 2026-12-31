import Foundation
import XCTest
import AxiomMath
@testable import AxiomGeometry

final class ArcIntersectionTests: XCTestCase {
    private let o = GeometryPoint(x: 0, y: 0), e = GeometryPoint(x: 1, y: 0)
    private let n = GeometryPoint(x: 0, y: 1), w = GeometryPoint(x: -1, y: 0), s = GeometryPoint(x: 0, y: -1)
    private func arc(_ start: GeometryPoint, _ end: GeometryPoint, ccw: Bool = true, center: GeometryPoint = .init(x: 0, y: 0)) throws -> GeometryValue {
        func point(_ p: GeometryPoint) throws -> MathPoint { try MathPoint([.real(p.x), .real(p.y)]) }
        return .arc(try GeometryArc(source: .centered(center: point(center), start: point(start), end: point(end), counterclockwise: ccw)))
    }
    private func line(_ a: Double, _ b: Double, _ c: Double) throws -> GeometryValue { .line(try GeometryLine(a: a, b: b, c: c)) }
    private func assertInfinite(_ a: GeometryValue, _ b: GeometryValue, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try GeometryOperations.intersections(a, b), file: file, line: line) { error in
            guard case GeometryError.nonUniqueIntersection = error else { return XCTFail("Expected proven positive-length overlap, got \(error)", file: file, line: line) }
        }
    }

    func testPointLineSegmentAndRayUseOriginalClosedEndpoints() throws {
        let quarter = try arc(e, n)
        XCTAssertEqual(try GeometryOperations.intersections(.point(e), quarter), [e])
        XCTAssertEqual(try GeometryOperations.intersections(quarter, .point(n)), [n])
        XCTAssertTrue(try GeometryOperations.intersections(.point(w), quarter).isEmpty)
        XCTAssertEqual(try GeometryOperations.intersections(line(0, 1, 0), quarter), [e])
        XCTAssertEqual(try GeometryOperations.intersections(quarter, line(1, 0, 0)), [n])
        XCTAssertEqual(try GeometryOperations.intersections(quarter, .segment(.init(start: o, end: e))), [e])
        XCTAssertTrue(try GeometryOperations.intersections(quarter, .segment(.init(start: o, end: .init(x: 1.0.nextDown, y: 0)))).isEmpty)
        XCTAssertEqual(try GeometryOperations.intersections(quarter, .ray(GeometryRay(origin: o, direction: e))), [e])
        XCTAssertTrue(try GeometryOperations.intersections(quarter, .ray(GeometryRay(origin: o, direction: w))).isEmpty)
    }

    func testCoincidentSupportDistinguishesEmptyOneAndTwoEndpointsFromOverlap() throws {
        let first = try arc(e, n)
        XCTAssertTrue(try GeometryOperations.intersections(first, arc(w, s)).isEmpty)
        XCTAssertEqual(try GeometryOperations.intersections(first, arc(n, w)), [n])
        XCTAssertEqual(try GeometryOperations.intersections(arc(e, w), arc(w, e)), [w, e])
        XCTAssertEqual(try GeometryOperations.intersections(first, arc(e, n, ccw: false)), [n, e])
        assertInfinite(first, first)
        assertInfinite(try arc(e, w), try arc(n, s))
        assertInfinite(first, .circle(try GeometryCircle(center: o, radius: 1)))
    }

    func testZeroSweepAndZeroRadiusKeepTheirPointDimension() throws {
        let pointArc = try arc(e, e)
        XCTAssertEqual(try GeometryOperations.intersections(pointArc, arc(e, n)), [e])
        XCTAssertEqual(try GeometryOperations.intersections(pointArc, .circle(GeometryCircle(center: o, radius: 1))), [e])
        XCTAssertTrue(try GeometryOperations.intersections(pointArc, line(1, 0, 1)).isEmpty)
        let zero = GeometryValue.arc(try GeometryArc(center: o, radius: 0, startAngle: 12, sweepAngle: -25))
        XCTAssertEqual(try GeometryOperations.intersections(zero, line(0, 1, 0)), [o])
        XCTAssertTrue(try GeometryOperations.intersections(zero, line(0, 1, -1)).isEmpty)
    }

    func testRawRadianBoundsNeverSnapToSymbolicPi() throws {
        let rawQuarter = GeometryValue.arc(try GeometryArc(center: o, radius: 1, startAngle: 0, sweepAngle: Double.pi / 2))
        XCTAssertTrue(try GeometryOperations.intersections(rawQuarter, .point(n)).isEmpty,
                      "The actual binary64 sweep is strictly below pi/2")
        XCTAssertEqual(try GeometryOperations.intersections(rawQuarter, .point(e)), [e])
        let above = GeometryValue.arc(try GeometryArc(center: o, radius: 1, startAngle: 0, sweepAngle: (Double.pi / 2).nextUp))
        XCTAssertEqual(try GeometryOperations.intersections(above, .point(n)), [n])
        for sweep in [7.0, -7.0, 14.0] {
            let value = GeometryValue.arc(try GeometryArc(center: o, radius: 1, startAngle: 0.3, sweepAngle: sweep))
            XCTAssertEqual(try GeometryOperations.intersections(value, line(0, 1, 0)), [w, e])
            assertInfinite(value, try arc(e, n))
        }
    }

    func testRawRadianArcsShareActualEndpointsAndReturnSingletonCoordinates() throws {
        let first = GeometryValue.arc(try GeometryArc(center: o, radius: 1, startAngle: 0, sweepAngle: 1))
        let second = GeometryValue.arc(try GeometryArc(center: o, radius: 1, startAngle: 1, sweepAngle: 1))
        let intersection = try GeometryOperations.intersections(first, second)
        XCTAssertEqual(intersection, [GeometryPoint(x: 0.5403023058681398, y: 0.8414709848078965)])
        let singleton = GeometryValue.arc(try GeometryArc(center: o, radius: 1, startAngle: 1, sweepAngle: 0))
        XCTAssertEqual(try GeometryOperations.intersections(singleton, first), intersection)
        assertInfinite(first, first)
    }

    func testDifferentCircleSupportFiltersTheLowerRootAndKeepsTangency() throws {
        let upper = try arc(e, w)
        let shifted = GeometryValue.circle(try GeometryCircle(center: e, radius: 1))
        let points = try GeometryOperations.intersections(upper, shifted)
        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(try XCTUnwrap(points.first).x, 0.5)
        XCTAssertEqual(try XCTUnwrap(points.first).y, 0.8660254037844386)
        XCTAssertEqual(try GeometryOperations.intersections(upper, line(0, 1, -1)), [n])
        XCTAssertTrue(try GeometryOperations.intersections(upper, line(0, 1, -(1.0.nextUp))).isEmpty)
        let secondUpper = try arc(.init(x: 2, y: 0), o, center: e)
        XCTAssertEqual(try GeometryOperations.intersections(upper, secondUpper), points)
    }

    func testArcTopologySurvivesSmallLargeAndSubnormalRadii() throws {
        for radius in [Double.leastNonzeroMagnitude, 1e-200, 1e200] {
            let right = GeometryPoint(x: radius, y: 0), up = GeometryPoint(x: 0, y: radius)
            let value = try arc(right, up)
            XCTAssertEqual(try GeometryOperations.intersections(value, line(0, 1, 0)), [right])
            XCTAssertEqual(try GeometryOperations.intersections(value, line(1, 0, 0)), [up])
        }
    }

    func testNativeArcCodableAndReflectionPreserveOriginalEndpoints() throws {
        guard case .arc(let original) = try arc(e, n) else { return XCTFail("Expected arc") }
        let copy = try JSONDecoder().decode(GeometryArc.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(copy, original)
        XCTAssertEqual(copy.point(at: 1), n)
        let reflected = try GeometryOperations.transform(.arc(copy), by: .init(m11: 1, m12: 0, m21: 0, m22: -1, tx: 0, ty: 0))
        XCTAssertEqual(try GeometryOperations.intersections(reflected, line(1, 0, 0)), [s])
        guard case .arc(let reflectedArc) = reflected else { return XCTFail("Expected arc image") }
        XCTAssertLessThan(reflectedArc.sweepAngle, 0)
        XCTAssertEqual(reflectedArc.length, original.length, accuracy: 1e-15)
    }

    func testNativeDocumentArcAndDiagonalReflectionConsumeTheirConstruction() throws {
        let document = GeometryDocument(nodes: [
            GeometryNode(id: "o", construction: .freePoint(o)),
            GeometryNode(id: "e", construction: .freePoint(e)),
            GeometryNode(id: "n", construction: .freePoint(n)),
            GeometryNode(id: "d", construction: .freePoint(.init(x: 1, y: 1))),
            GeometryNode(id: "a", construction: .arc(center: "o", start: "e", end: "n", counterclockwise: true)),
            GeometryNode(id: "axis", construction: .line(through: "o", and: "d")),
            GeometryNode(id: "reflected", construction: .reflect(object: "a", line: "axis"))
        ])
        let restored = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(document))
        let values = try restored.evaluate()
        guard case .arc(let original)? = values["a"], case .arc(let image)? = values["reflected"] else {
            return XCTFail("The document must retain its arc construction and image")
        }
        XCTAssertNotNil(original.source)
        XCTAssertNotNil(image.source)
        XCTAssertEqual(image.point(at: 0), n)
        XCTAssertEqual(image.point(at: 1), e)
        XCTAssertLessThan(image.sweepAngle, 0)
        XCTAssertEqual(try GeometryOperations.intersections(.arc(image), line(1, 0, 0)), [n])
        XCTAssertEqual(try GeometryOperations.intersections(.arc(image), line(0, 1, 0)), [e])
        XCTAssertEqual(image.length, original.length, accuracy: 1e-15)
    }

    func testNativeArcSimilarityIsValidatedBeforeOverflowingDoubleProducts() throws {
        // All values are exactly representable binary numbers. Columns
        // (3q,4q),(-4q,3q) have equal norm 5q and dot zero. Radius 1/q
        // therefore maps to exactly 5, with starting point exactly (3,4).
        for (q, inverse) in [(0x1p900, 0x1p-900), (0x1p-900, 0x1p900)] {
            let original = GeometryValue.arc(try GeometryArc(center: o, radius: inverse, startAngle: 0, sweepAngle: 1))
            let rotation = SimilarityTransform(m11: 3 * q, m12: -4 * q, m21: 4 * q, m22: 3 * q, tx: 0, ty: 0)
            guard case .arc(let image) = try GeometryOperations.transform(original, by: rotation) else {
                return XCTFail("A nonsingular exact similarity must retain the arc")
            }
            XCTAssertNotNil(image.source)
            XCTAssertEqual(image.radius, 5)
            XCTAssertEqual(image.point(at: 0), GeometryPoint(x: 3, y: 4))
            XCTAssertEqual(image.sweepAngle, 1)

            // These columns still have equal norm 5q but dot 15q^2 != 0.
            // At either extreme the old Double comparison could lose that
            // fact; no approximate-similarity acceptance is valid for arcs.
            let shear = SimilarityTransform(m11: 5 * q, m12: 3 * q, m21: 0, m22: 4 * q, tx: 0, ty: 0)
            XCTAssertThrowsError(try GeometryOperations.transform(original, by: shear)) { error in
                XCTAssertEqual((error as? MathError)?.code, "domain_error")
            }
        }
    }

    func testArcCancellationIsNotConvertedToEmptyOrFullSupport() async throws {
        let task = Task.detached {
            let value = GeometryValue.arc(try GeometryArc(center: .init(x: 0, y: 0), radius: 1, startAngle: 0, sweepAngle: 1))
            withUnsafeCurrentTask { $0?.cancel() }
            return try GeometryOperations.intersections(value, value)
        }
        do { _ = try await task.value; XCTFail("Cancellation must stop arc intersections") }
        catch is CancellationError { }
    }
}
