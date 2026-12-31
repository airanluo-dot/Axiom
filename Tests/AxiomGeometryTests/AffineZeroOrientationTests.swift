import XCTest
@testable import AxiomGeometry

final class AffineZeroOrientationTests: XCTestCase {
    func testActualZeroTermsRetainTheSignsOfBothRows() throws {
        let source = GeometryPoint(x: -0.0, y: -0.0)
        let inputs = [0.0, -0.0]
        for a in inputs {
            for b in inputs {
                for tx in inputs {
                    for ty in inputs {
                        let map = SimilarityTransform(m11: 1, m12: a, m21: b, m22: 1, tx: tx, ty: ty)
                        let ordinary = map.apply(source)
                        guard case .point(let result) = try GeometryOperations.transform(.point(source), by: map) else {
                            return XCTFail("Expected a point")
                        }
                        XCTAssertEqual(result.x.bitPattern, ordinary.x.bitPattern)
                        XCTAssertEqual(result.y.bitPattern, ordinary.y.bitPattern)
                    }
                }
            }
        }
    }

    func testNonzeroTermsCancelToPositiveZeroAndKeepTheOtherSubnormal() throws {
        let minimum = Double.leastNonzeroMagnitude
        let point = GeometryPoint(x: minimum, y: minimum)
        let map = SimilarityTransform(m11: 0.5, m12: -0.5, m21: 0.5, m22: 0.5, tx: -0.0, ty: -0.0)
        guard case .point(let result) = try GeometryOperations.transform(.point(point), by: map) else {
            return XCTFail("Expected a point")
        }
        XCTAssertEqual(result.x.bitPattern, Double.zero.bitPattern)
        XCTAssertEqual(result.y.bitPattern, minimum.bitPattern)
    }

    func testZeroRadiusDoesNotLoseItsSignOrRequireARepresentableIntermediateLength() throws {
        let circle = try GeometryCircle(center: .init(x: 0, y: 0), radius: -0.0)
        let h = Double.greatestFiniteMagnitude
        let map = SimilarityTransform(m11: h, m12: -h, m21: h, m22: h, tx: 0, ty: 0)
        guard case .circle(let result) = try GeometryOperations.transform(.circle(circle), by: map) else {
            return XCTFail("Expected a circle")
        }
        XCTAssertEqual(result.radius.bitPattern, (-0.0 as Double).bitPattern)
    }
}
