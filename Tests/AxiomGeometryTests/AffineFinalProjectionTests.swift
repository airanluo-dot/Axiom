import Foundation
import XCTest
@testable import AxiomGeometry

final class AffineFinalProjectionTests: XCTestCase {
    func testEndpointImagesSurviveOppositeOverflowingTerms() throws {
        let x = 0x1p1023
        let start = GeometryPoint(x: x, y: 1), end = GeometryPoint(x: x, y: 3)
        let a = GeometryPoint(x: x, y: 2), b = GeometryPoint(x: x, y: 6)
        let segment = GeometrySegment(start: start, end: end)
        let expected = GeometrySegment(start: a, end: b)
        let map = SimilarityTransform(m11: 2, m12: 0, m21: 0, m22: 2, tx: -x, ty: 0)
        func image(_ value: GeometryValue) throws -> GeometryValue {
            try GeometryOperations.transform(value, by: map)
        }
        XCTAssertEqual(try image(.point(start)), .point(a))
        XCTAssertEqual(try image(.segment(segment)), .segment(expected))
        XCTAssertEqual(try image(.vector(segment)), .vector(expected))
        let vertical = GeometryPoint(x: 0, y: 1)
        XCTAssertEqual(try image(.ray(GeometryRay(origin: start, direction: vertical))),
                       .ray(try GeometryRay(origin: a, direction: vertical)))
        let third = GeometryPoint(x: x / 2, y: 0)
        XCTAssertEqual(try image(.polygon([start, end, third])), .polygon([a, b, .init(x: 0, y: 0)]))
    }

    func testCenteredRotationKeepsBothCoordinatesAndItsProvenance() throws {
        let p = GeometryPoint(x: 0x1p1023, y: -.leastNonzeroMagnitude)
        let document = GeometryDocument(nodes: [
            .init(id: "p", construction: .freePoint(p)),
            .init(id: "r", construction: .rotate(object: "p", center: "p", angle: .pi))
        ])
        let copy = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(document))
        XCTAssertEqual(try copy.evaluate()["r"], .point(p))
    }

    func testCircleScalesTheRadiusBeforeComputingTheFinalNorm() throws {
        let unit = 0x1p1019
        let map = SimilarityTransform(m11: 21 * unit, m12: -28 * unit,
                                      m21: 28 * unit, m22: 21 * unit, tx: 0, ty: 0)
        let origin = GeometryPoint(x: 0, y: 0)
        let small = try GeometryCircle(center: origin, radius: 0.5)
        // The 21-28-35 triangle gives an overflowing norm before scaling.
        // The final radius 35 * 2^1018 is an exactly representable dyadic.
        let expected = try GeometryCircle(center: origin, radius: 35 * 0x1p1018)
        XCTAssertEqual(try GeometryOperations.transform(.circle(small), by: map), .circle(expected))
        let large = try GeometryCircle(center: origin, radius: 1)
        XCTAssertThrowsError(try GeometryOperations.transform(.circle(large), by: map))
    }

    func testPointDoesNotCollapseIntoOriginOnProjectionUnderflow() {
        let map = SimilarityTransform(m11: 0.5, m12: 0, m21: 0, m22: 0.5, tx: 0, ty: 0)
        XCTAssertThrowsError(try GeometryOperations.transform(.point(.init(x: .leastNonzeroMagnitude, y: 0)), by: map))
    }
}
