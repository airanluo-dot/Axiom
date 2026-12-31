import Foundation
import XCTest
import AxiomMath
@testable import AxiomGeometry

/// Independent range regressions for the native geometry adapter. The power-of-two
/// coordinates retain an exact slope of 1/4 at every tested binary64 scale.
final class GeometryMeasurementRangeTests: XCTestCase {
    private let zero = GeometryPoint(x: 0, y: 0)
    private var scales: [Double] { [0x1p1023, 1, 0x1p-1022, 4 * Double.leastNonzeroMagnitude] }

    private func point(_ id: String, _ value: GeometryPoint) -> GeometryNode {
        GeometryNode(id: id, construction: .freePoint(value))
    }
    private func mathPoint(_ value: GeometryPoint) throws -> MathPoint {
        try MathPoint([.real(value.x), .real(value.y)])
    }

    func testUnsignedAngleRetainsTheSameSlopeAcrossBinary64Scales() throws {
        let expected = atan(0.25)
        for scale in scales {
            let a = GeometryPoint(x: scale, y: 0), b = GeometryPoint(x: scale, y: scale / 4)
            let value = try GeometryMeasurements.angle(a, vertex: zero, b)
            XCTAssertTrue(value.isFinite)
            XCTAssertEqual(value, expected, accuracy: 2 * expected.ulp, "scale=\(scale)")
            let rays = try [mathPoint(a), mathPoint(zero), mathPoint(b)]
            XCTAssertThrowsError(try MathGeometryObject(kind: .angle, points: rays))
            let typed = try MathGeometryObject(kind: .angle, points: rays, angleUnit: .radians)
            XCTAssertEqual(value, try typed.radians, accuracy: 2 * expected.ulp)
        }
    }

    func testDirectedAngleRetainsItsOriginalWrappedConvention() throws {
        let expected = 2 * Double.pi - atan(0.25)
        for scale in scales {
            let a = GeometryPoint(x: scale, y: 0), b = GeometryPoint(x: scale, y: -scale / 4)
            let value = try GeometryMeasurements.directedAngle(a, vertex: zero, b)
            XCTAssertTrue(value >= 0 && value < 2 * Double.pi)
            XCTAssertEqual(value, expected, accuracy: 2 * expected.ulp, "scale=\(scale)")
        }
        XCTAssertEqual(try GeometryMeasurements.angle(.init(x: 1, y: 0), vertex: zero, .init(x: -1, y: 0)), .pi)
        XCTAssertEqual(try GeometryMeasurements.directedAngle(.init(x: 1, y: 0), vertex: zero, .init(x: 1, y: 0)), 0)
    }

    func testAngleRejectsNonfiniteOrZeroRays() {
        for invalid in [GeometryPoint(x: .infinity, y: 0), .init(x: .nan, y: 1), zero] {
            XCTAssertThrowsError(try GeometryMeasurements.angle(invalid, vertex: zero, .init(x: 1, y: 1)))
            XCTAssertThrowsError(try GeometryMeasurements.directedAngle(.init(x: 1, y: 1), vertex: zero, invalid))
        }
    }

    func testConstraintResidualsAgreeAfterDocumentEncoding() throws {
        for scale in scales {
            let document = GeometryDocument(nodes: [
                point("a", .init(x: scale, y: 0)), point("o", zero),
                point("b", .init(x: scale, y: scale / 4))
            ], constraints: [.angle(first: "a", vertex: "o", second: "b", radians: atan(0.25))])
            let reopened = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(document))
            XCTAssertEqual(reopened, document)
            let residuals = try reopened.constraintResiduals()
            XCTAssertEqual(residuals.count, 1)
            XCTAssertEqual(try XCTUnwrap(residuals.first), 0, accuracy: 2 * atan(0.25).ulp, "scale=\(scale)")
        }
    }

    func testFiniteRayDirectionsSurviveOverflowingAndSubnormalNorms() throws {
        let diagonal = sqrt(0.5)
        for magnitude in [Double.greatestFiniteMagnitude, 1, Double.leastNonzeroMagnitude] {
            let ray = try GeometryRay(origin: zero, direction: .init(x: magnitude, y: magnitude))
            XCTAssertTrue(ray.direction.isFinite)
            XCTAssertEqual(ray.direction.x, diagonal, accuracy: 2 * diagonal.ulp, "magnitude=\(magnitude)")
            XCTAssertEqual(ray.direction.y, diagonal, accuracy: 2 * diagonal.ulp, "magnitude=\(magnitude)")
        }
        let axial = try GeometryRay(origin: zero, direction: .init(x: Double.leastNonzeroMagnitude, y: 0))
        XCTAssertEqual(axial.direction, .init(x: 1, y: 0))
    }

    func testRaySignedZeroAndCodingRoundTripArePreserved() throws {
        let ray = try GeometryRay(origin: zero, direction: .init(x: -0.0, y: -Double.leastNonzeroMagnitude))
        XCTAssertEqual(ray.direction.x, 0)
        XCTAssertEqual(ray.direction.x.sign, .minus)
        XCTAssertEqual(ray.direction.y, -1)
        let decoded = try JSONDecoder().decode(GeometryRay.self, from: JSONEncoder().encode(ray))
        XCTAssertEqual(decoded, ray)
        XCTAssertEqual(decoded.direction.x.sign, .minus)
    }

    func testNonzeroRayCoordinateCannotBeSilentlyProjectedToZero() {
        XCTAssertThrowsError(try GeometryRay(origin: zero,
            direction: .init(x: Double.greatestFiniteMagnitude, y: Double.leastNonzeroMagnitude)))
    }

    func testRayConstructionKeepsFiniteEndpointsWhoseDifferenceOverflows() throws {
        let m = Double.greatestFiniteMagnitude
        let document = GeometryDocument(nodes: [
            point("a", .init(x: -m, y: -m)), point("b", .init(x: m, y: m)),
            GeometryNode(id: "r", construction: .ray(origin: "a", through: "b"))
        ])
        let reopened = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(document))
        guard case .ray(let ray)? = try reopened.evaluate()["r"] else { return XCTFail("Missing actual ray") }
        XCTAssertEqual(ray.origin, .init(x: -m, y: -m))
        XCTAssertEqual(ray.direction.x, sqrt(0.5), accuracy: 2 * sqrt(0.5).ulp)
        XCTAssertEqual(ray.direction.y, sqrt(0.5), accuracy: 2 * sqrt(0.5).ulp)
    }

    func testInvalidRaysRemainErrors() {
        for direction in [zero, .init(x: .infinity, y: 1), .init(x: 1, y: .nan)] {
            XCTAssertThrowsError(try GeometryRay(origin: zero, direction: direction))
        }
        XCTAssertThrowsError(try GeometryRay(origin: .init(x: .infinity, y: 0), direction: .init(x: 1, y: 0)))
    }
}
