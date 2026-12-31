import Foundation
import XCTest
@testable import AxiomGeometry

final class RangeGeometryConstructionTests: XCTestCase {
    private let zero = GeometryPoint(x: 0, y: 0)
    private let maximum = Double.greatestFiniteMagnitude
    private let minimum = Double.leastNonzeroMagnitude

    func testUnitEquationsAndPerpendicularBisectorsRetainOrientation() throws {
        for size in [maximum, 1, minimum] {
            let a = GeometryPoint(x: -size, y: -size), b = GeometryPoint(x: size, y: size)
            let line = try GeometryLine(through: b, and: a)
            let bisector = try GeometryLine.perpendicularBisector(a, b)
            XCTAssertEqual(line, try GeometryLine(a: size, b: -size, c: 0))
            XCTAssertEqual(line.a, sqrt(0.5))
            XCTAssertEqual(line.b, -line.a)
            XCTAssertEqual(line.c, 0)
            XCTAssertEqual(bisector.a, line.a)
            XCTAssertEqual(bisector.b, line.a)
            XCTAssertEqual(bisector.c, 0)
            let bytes = try JSONEncoder().encode(line)
            XCTAssertEqual(try JSONDecoder().decode(GeometryLine.self, from: bytes), line)
        }
        XCTAssertThrowsError(try GeometryLine(a: 0, b: 0, c: 1))
        XCTAssertThrowsError(try GeometryLine(a: maximum, b: minimum, c: 0))
    }

    func testUntrustedDirectionsAndLineNormalsMustBeUnitLength() {
        for value in [0, 2] {
            let ray = #"{"origin":{"x":0,"y":0},"direction":{"x":\#(value),"y":0}}"#
            let line = #"{"a":\#(value),"b":0,"c":1}"#
            XCTAssertThrowsError(try JSONDecoder().decode(GeometryRay.self, from: Data(ray.utf8)))
            XCTAssertThrowsError(try JSONDecoder().decode(GeometryLine.self, from: Data(line.utf8)))
        }
    }

    func testRoundedCenterDoesNotChangeRadiusOrOrientedArea() throws {
        let n: Double = 0x1p54
        let a = GeometryPoint(x: n, y: 0), b = GeometryPoint(x: n + 4, y: 0), c = GeometryPoint(x: n, y: 4)
        let circle = try GeometryOperations.circumcircle(a, b, c)
        // x=n+2 rounds to n, but the radius is measured before projection.
        XCTAssertEqual(circle.center, GeometryPoint(x: n, y: 2))
        XCTAssertEqual(circle.radius, sqrt(8))
        XCTAssertEqual(try GeometryMeasurements.signedArea([c, b, a]), -8)
        XCTAssertEqual(try GeometryMeasurements.area([c, b, a]), 8)
        XCTAssertEqual(try GeometryMeasurements.perimeter([a, b, c]), 8 + sqrt(32))
        XCTAssertEqual(try GeometryMeasurements.perimeter([zero, .init(x: maximum, y: 0)]), maximum)
    }

    func testLargeOffsetPreservesTransformedLineAndRayDirections() throws {
        let transform = SimilarityTransform(m11: 0, m12: -2, m21: 2, m22: 0, tx: 0x1p80, ty: -0x1p70)
        let ray = try GeometryRay(origin: zero, direction: .init(x: 3, y: 4))
        let line = try GeometryLine(a: 0, b: 1, c: 0)
        guard case .ray(let image) = try GeometryOperations.transform(.ray(ray), by: transform),
              case .line(let support) = try GeometryOperations.transform(.line(line), by: transform) else {
            return XCTFail("Unexpected image type")
        }
        XCTAssertEqual(image.direction, .init(x: -0.8, y: 0.6))
        XCTAssertEqual(image.origin, .init(x: transform.tx, y: transform.ty))
        XCTAssertEqual(support, try GeometryLine(a: 1, b: 0, c: -transform.tx))
    }

    func testSimilarityValidationAtExtremeScaleRejectsNonorthogonalColumns() throws {
        for scale: Double in [0x1p900, 0x1p-900, minimum] {
            let rotation = SimilarityTransform(m11: 3*scale, m12: -4*scale, m21: 4*scale, m22: 3*scale, tx: 0, ty: 0)
            let shear = SimilarityTransform(m11: 5*scale, m12: 3*scale, m21: 0, m22: 4*scale, tx: 0, ty: 0)
            XCTAssertNoThrow(try rotation.validate())
            XCTAssertThrowsError(try shear.validate())
        }
    }

    func testDocumentBisectorsAndMidpointSurviveOverflowingCoordinates() throws {
        let doc = GeometryDocument(nodes: [
            GeometryNode(id: "o", construction: .freePoint(zero)),
            GeometryNode(id: "x", construction: .freePoint(.init(x: maximum, y: 0))),
            GeometryNode(id: "y", construction: .freePoint(.init(x: 0, y: maximum))),
            GeometryNode(id: "z", construction: .freePoint(.init(x: maximum, y: maximum))),
            GeometryNode(id: "in", construction: .angleBisector(first: "x", vertex: "o", second: "y", external: false)),
            GeometryNode(id: "out", construction: .angleBisector(first: "x", vertex: "o", second: "y", external: true)),
            GeometryNode(id: "mid", construction: .midpoint("x", "z")),
            GeometryNode(id: "bis", construction: .perpendicularBisector("x", "z"))
        ])
        let values = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(doc)).evaluate()
        XCTAssertEqual(values["in"], .line(try GeometryLine(a: 1, b: -1, c: 0)))
        XCTAssertEqual(values["out"], .line(try GeometryLine(a: 1, b: 1, c: 0)))
        XCTAssertEqual(values["mid"], .point(.init(x: maximum, y: maximum / 2)))
        XCTAssertEqual(values["bis"], .line(try GeometryLine(a: 0, b: 1, c: -maximum / 2)))
    }

    func testNarrowDisplayAngleUsesOriginalCrossProduct() throws {
        // Consecutive integer slopes differ by a determinant of exactly one.
        let n: Double = 0x1p40
        let a = GeometryPoint(x: n, y: n - 1), b = GeometryPoint(x: n + 1, y: n)
        let angle = try GeometryAngle(first: a, vertex: zero, second: b, directed: true)
        let expected = atan(1 / (2 * n * n))
        XCTAssertEqual(angle.radians, expected, accuracy: expected.ulp)
        XCTAssertEqual(try GeometryMeasurements.angle(a, vertex: zero, b), expected, accuracy: expected.ulp)
    }

    func testConstraintUpdatesCompareActualResidualsAcrossRange() throws {
        for scale: Double in [0x1p600, 0x1p-700] {
            let doc = GeometryDocument(nodes: [GeometryNode(id: "p", construction: .freePoint(.init(x: scale, y: -scale)))],
                                       constraints: [.fixedPoint(point: "p", position: zero)])
            let tolerance = scale * 1e-9
            let result = try doc.solvingConstraints(maxIterations: 8, tolerance: tolerance)
            XCTAssertTrue(result.converged)
            XCTAssertGreaterThan(result.iterations, 0)
            XCTAssertTrue(try result.document.constraintResiduals().allSatisfy { abs($0) <= tolerance })
        }
    }
}
