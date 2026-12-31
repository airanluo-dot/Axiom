import Foundation
import XCTest
import AxiomMath
@testable import AxiomGeometry

final class CenteredConicRangeTests: XCTestCase {
    private func image(center: Double, factor: Double) throws -> [Double] {
        let original = GeometryDocument(nodes: [
            .init(id: "p", construction: .freePoint(.init(x: center, y: 0))),
            .init(id: "q", construction: .conic(.quadratic(a: 0, b: 1, c: 0, d: 0, e: 0, f: 0))),
            .init(id: "d", construction: .dilate(object: "q", center: "p", factor: factor))
        ])
        let reopened = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(reopened, original)
        guard case .conic(let conic)? = try reopened.evaluate()["d"] else {
            XCTFail("Expected the actual implicit conic image")
            throw GeometryError.wrongType("d")
        }
        return conic.coefficients
    }

    func testConicFinalCoefficientsDoNotRequireAFiniteIntermediateTranslation() throws {
        let coefficients = try image(center: 0x1p1023, factor: 3)
        XCTAssertEqual(coefficients.count, 6)
        for index in [0, 2, 3, 5] { XCTAssertEqual(coefficients[index], 0) }
        XCTAssertTrue(coefficients[1].isFinite && coefficients[1] != 0)
        XCTAssertTrue(coefficients[4].isFinite && coefficients[4] != 0)
        let ratio = try Rational(exactBinary64: coefficients[4]).divided(by: Rational(exactBinary64: coefficients[1]))
        XCTAssertEqual(ratio, try Rational(2).power(1024))
    }

    func testConicRetainsItsFinalNonzeroSubnormalLinearCoefficient() throws {
        let coefficients = try image(center: .leastNonzeroMagnitude, factor: 0.5)
        XCTAssertEqual(coefficients, [0, 4, 0, 0, -2 * Double.leastNonzeroMagnitude, 0])
    }

    func testAffineZeroSignFromFiniteDoubleInputsIsPreserved() throws {
        let circle = try GeometryCircle(center: .init(x: -0.0, y: 1), radius: 1)
        let matrix = SimilarityTransform(m11: 1, m12: -0.0, m21: 0, m22: 1, tx: -0.0, ty: 0)
        guard case .circle(let result) = try GeometryOperations.transform(.circle(circle), by: matrix) else {
            return XCTFail("Expected the actual circle image")
        }
        XCTAssertEqual(result.center.x.bitPattern, (-0.0 as Double).bitPattern)
        XCTAssertEqual(result.center.y, 1)
    }
}
