import XCTest
@testable import AxiomPlot

final class TangentPlaneNormalizationTests: XCTestCase {
    private let origin = Point3D(x: 0, y: 0, z: 0)

    func testSuppliedFiniteGradientNormalizesWithoutAnAbsoluteCutoff() throws {
        for scale in [1e-300, 1e300, -1e-300, -1e300] {
            let plane = try MeshSampler3D.tangentPlane(at: origin, gradient: Point3D(x: 2 * scale, y: -3 * scale, z: 6 * scale))
            let sign = scale < 0 ? -1.0 : 1.0
            XCTAssertEqual(plane.normal.x, sign * 2 / 7, accuracy: 2e-15)
            XCTAssertEqual(plane.normal.y, -sign * 3 / 7, accuracy: 2e-15)
            XCTAssertEqual(plane.normal.z, sign * 6 / 7, accuracy: 2e-15)
            XCTAssertEqual(plane.normal.dot(plane.basisU), 0, accuracy: 2e-15)
            XCTAssertEqual(plane.normal.dot(plane.basisV), 0, accuracy: 2e-15)
        }
        let subnormal = try MeshSampler3D.tangentPlane(at: origin, gradient: Point3D(x: 0, y: 0, z: Double.leastNonzeroMagnitude))
        XCTAssertEqual(subnormal.normal, Point3D(x: 0, y: 0, z: 1))
        XCTAssertThrowsError(try MeshSampler3D.tangentPlane(at: origin, gradient: origin))
        XCTAssertThrowsError(try MeshSampler3D.tangentPlane(at: origin, gradient: Point3D(x: .infinity, y: 0, z: 1)))
    }

    func testCallbackDirectionRetainsSmallAndLargeScalarMultiples() throws {
        for scale in [1e-300, 1e300, -1e-300, -1e300] {
            let plane = try MeshSampler3D.tangentPlane(at: origin) { _, _, z in scale * z }
            XCTAssertEqual(plane.normal, Point3D(x: 0, y: 0, z: scale < 0 ? -1 : 1))
        }
        // This callback estimates the level set through its point; F(point)
        // need not be zero. Automation establishes zero-surface membership.
        let nonzeroLevel = try MeshSampler3D.tangentPlane(at: origin) { _, _, z in 100 + z }
        XCTAssertEqual(nonzeroLevel.normal, Point3D(x: 0, y: 0, z: 1))
        XCTAssertEqual(nonzeroLevel.offset, 0)
    }

    func testDifferencesAvoidOverflowAndRetainSubnormalSampleSpacing() throws {
        let overflowingDifference = try MeshSampler3D.tangentPlane(at: origin, step: 1) { _, _, z in 1e308 * z }
        XCTAssertEqual(overflowingDifference.normal, Point3D(x: 0, y: 0, z: 1))
        let subnormalSpacing = try MeshSampler3D.tangentPlane(at: origin, step: Double.leastNonzeroMagnitude) { _, _, z in z }
        XCTAssertEqual(subnormalSpacing.normal, Point3D(x: 0, y: 0, z: 1))
    }

    func testCallbackChecksCenterDomainAndReportsUnresolvedGradients() throws {
        XCTAssertThrowsError(try MeshSampler3D.tangentPlane(at: origin) { x, _, _ in 1 / x })
        XCTAssertThrowsError(try MeshSampler3D.tangentPlane(at: origin) { x, y, z in x * x + y * y - z * z })
        XCTAssertThrowsError(try MeshSampler3D.tangentPlane(at: origin) { _, _, z in Double.leastNonzeroMagnitude * z }) { error in
            guard case PlotError.invalidArgument(let message) = error else {
                return XCTFail("Expected an unresolved finite-difference estimate, received \(error)")
            }
            XCTAssertTrue(message.contains("insufficient callback precision"))
        }
    }

    func testCallbackCancellationIsPropagated() throws {
        XCTAssertThrowsError(try MeshSampler3D.tangentPlane(at: origin) { _, _, _ in throw CancellationError() }) { error in
            XCTAssertTrue(error is CancellationError)
        }
    }
}
