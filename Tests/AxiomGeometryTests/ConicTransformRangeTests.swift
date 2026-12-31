import Foundation
import XCTest
import AxiomMath
@testable import AxiomGeometry

final class ConicTransformRangeTests: XCTestCase {
    private let origin = GeometryPoint(x: 0, y: 0)
    private var ellipse: GeometryConic {
        .ellipse(center: origin, semiMajor: 1, semiMinor: 2, rotation: 0)
    }
    private func dilation(_ factor: Double) -> SimilarityTransform {
        SimilarityTransform(m11: factor, m12: 0, m21: 0, m22: factor, tx: 0, ty: 0)
    }
    private func power(_ exponent: Int) throws -> Rational { try Rational(2).power(exponent) }
    private func coefficients(_ value: GeometryValue, file: StaticString = #filePath, line: UInt = #line) throws -> [Rational] {
        guard case .conic(let conic) = value else {
            XCTFail("The image must retain a conic", file: file, line: line)
            throw GeometryError.wrongType("transformed conic")
        }
        try conic.validate()
        return try conic.coefficients.map { try Rational(exactBinary64: $0) }
    }
    private func proportional(_ actual: [Rational], _ expected: [Rational],
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.count, 6, file: file, line: line)
        XCTAssertEqual(expected.count, 6, file: file, line: line)
        guard actual.count == 6, expected.count == 6,
              let pivot = expected.firstIndex(where: { !$0.isZero }) else { return }
        XCTAssertFalse(actual[pivot].isZero, "The quadratic cannot disappear", file: file, line: line)
        for i in 0..<6 {
            XCTAssertEqual(actual[i].isZero, expected[i].isZero, "Coefficient \(i) lost its nonzero status", file: file, line: line)
            XCTAssertEqual(actual[i] * expected[pivot], expected[i] * actual[pivot],
                           "Coefficient ratios differ from the independent rational identity", file: file, line: line)
        }
    }
    private func checkDilation(_ factor: Double, exponent: Int,
                               file: StaticString = #filePath, line: UInt = #line) throws {
        let actual = try coefficients(GeometryOperations.transform(.conic(ellipse), by: dilation(factor)), file: file, line: line)
        proportional(actual, try [power(-2 * exponent), 0, power(-2 * exponent - 2), 0, 0, -1],
                     file: file, line: line)
    }

    func testOriginalLargeDilationRetainsTheRepresentableQuadratic() throws {
        try checkDilation(0x1p520, exponent: 520)
    }
    func testNegativeLargeDilationRetainsTheSameLocus() throws {
        try checkDilation(-0x1p520, exponent: 520)
    }
    func testSubnormalDeterminantDoesNotOverflowInverseProducts() throws {
        try checkDilation(0x1p-520, exponent: -520)
    }
    func testUnderflowingDeterminantDoesNotMakeTheInverseInfinite() throws {
        try checkDilation(0x1p-540, exponent: -540)
    }
    func testWideButRepresentableHomogeneousCoefficientsRemainNonzero() throws {
        try checkDilation(0x1p1023, exponent: 1023)
    }
    func testIdentityOfLargeEllipseDoesNotSquareItsAxesInDouble() throws {
        let source = GeometryConic.ellipse(center: origin, semiMajor: 0x1p520, semiMinor: 0x1p521, rotation: 0)
        let actual = try coefficients(GeometryOperations.transform(.conic(source), by: dilation(1)))
        proportional(actual, try [power(-1040), 0, power(-1042), 0, 0, -1])
    }
    func testTranslationCancelsBeforeAnExpandedConstantIsProjected() throws {
        let source = GeometryConic.ellipse(center: .init(x: 0x1p520, y: 0), semiMajor: 1, semiMinor: 2, rotation: 0)
        let transform = SimilarityTransform(m11: 1, m12: 0, m21: 0, m22: 1, tx: -0x1p520, ty: 0)
        proportional(try coefficients(GeometryOperations.transform(.conic(source), by: transform)),
                     try [1, 0, Rational(1).divided(by: 4), 0, 0, -1])
    }
    func testOrdinaryCombinedSimilarityKeepsItsExactDyadicLocus() throws {
        let transform = SimilarityTransform(m11: 0, m12: -2, m21: 2, m22: 0, tx: 3, ty: 4)
        proportional(try coefficients(GeometryOperations.transform(.conic(ellipse), by: transform)),
                     try [Rational(1).divided(by: 16), 0, Rational(1).divided(by: 4),
                          Rational(-3).divided(by: 8), -2, Rational(57).divided(by: 16)])
    }
    func testUnrepresentableRatiosProduceAnExplicitRangeError() {
        let source = GeometryConic.quadratic(a: .leastNonzeroMagnitude, b: 0, c: 1, d: 0, e: 0, f: -1)
        XCTAssertThrowsError(try GeometryOperations.transform(.conic(source), by: dilation(0x1p1023))) { error in
            guard case MathError.resourceLimit(let message) = error else {
                return XCTFail("Expected a coefficient range error, got \(error)")
            }
            XCTAssertTrue(message.lowercased().contains("conic"))
            XCTAssertTrue(message.lowercased().contains("binary64"))
        }
    }
    func testSavedConstructionGraphReopensWithTheSameValidImage() throws {
        let document = GeometryDocument(nodes: [
            GeometryNode(id: "o", construction: .freePoint(origin)),
            GeometryNode(id: "e", construction: .conic(ellipse)),
            GeometryNode(id: "d", construction: .dilate(object: "e", center: "o", factor: 0x1p520))
        ])
        let reopened = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(document))
        XCTAssertEqual(reopened, document)
        let before = try XCTUnwrap(document.evaluate()["d"])
        let after = try XCTUnwrap(reopened.evaluate()["d"])
        XCTAssertEqual(try coefficients(before), try coefficients(after))
        proportional(try coefficients(after), try [power(-1040), 0, power(-1042), 0, 0, -1])
    }
    func testSingularAndNonfiniteTransformsRemainRejected() {
        for transform in [dilation(0), dilation(.infinity),
                          SimilarityTransform(m11: 1, m12: 0, m21: 0, m22: 1, tx: .nan, ty: 0)] {
            XCTAssertThrowsError(try GeometryOperations.transform(.conic(ellipse), by: transform))
        }
    }
    func testCanonicalProjectionRetainsTheFullFiniteBinary64Span() throws {
        let greatest = try Rational(exactBinary64: Double.greatestFiniteMagnitude)
        let least = try Rational(exactBinary64: Double.leastNonzeroMagnitude)
        let ratio = try greatest.divided(by: least)
        let polynomial = try RationalConicPolynomial([1, 0, 1, 0, 0, -ratio])
        let projected = try polynomial.binary64CoefficientsPreservingRatios()
        XCTAssertEqual(projected[0].bitPattern, Double.leastNonzeroMagnitude.bitPattern)
        XCTAssertEqual(projected[2].bitPattern, Double.leastNonzeroMagnitude.bitPattern)
        XCTAssertEqual(projected[5].bitPattern, (-Double.greatestFiniteMagnitude).bitPattern)
    }
    func testProjectionBeyondTheFullFiniteSpanDoesNotInventAZeroCoefficient() throws {
        let greatest = try Rational(exactBinary64: Double.greatestFiniteMagnitude)
        let least = try Rational(exactBinary64: Double.leastNonzeroMagnitude)
        let ratio = try greatest.divided(by: least) + 1
        let polynomial = try RationalConicPolynomial([1, 0, 1, 0, 0, -ratio])
        XCTAssertThrowsError(try polynomial.binary64CoefficientsPreservingRatios()) { error in
            guard case MathError.nonConvergence(let message) = error else {
                return XCTFail("Expected the existing exact-ratio projection diagnostic, got \(error)")
            }
            XCTAssertTrue(message.contains("ratios"))
        }
    }
    func testLargestPowerOfTwoSpanRetainsTheMinimumNonzeroCoefficient() throws {
        let source = GeometryConic.quadratic(a: 0x1p-51, b: 0, c: 1, d: 0, e: 0, f: -1)
        proportional(try coefficients(GeometryOperations.transform(.conic(source), by: dilation(0x1p1023))),
                     try [power(-2097), 0, power(-2046), 0, 0, -1])
    }

}
