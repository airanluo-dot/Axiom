import XCTest
@testable import AxiomMath

final class GaussianInverseScalingTests: XCTestCase {
    func testInverseRestoresDifferentRowScalesOnOutputColumns() throws {
        let result = try MathEngine().evaluate("inverse(matrix([[1/3,i],[i,1/7]]))").requireMatrix()
        XCTAssertEqual(result[0, 0].complexValue, ComplexNumber(real: 3.0/22))
        XCTAssertEqual(result[1, 1].complexValue, ComplexNumber(real: 7.0/22))
        XCTAssertEqual(result[0, 1].complexValue, ComplexNumber(real: 0, imaginary: -21.0/22))
        XCTAssertEqual(result[1, 0].complexValue, result[0, 1].complexValue)
    }

    func testDenseInversePreservesDifferencesThatWouldDisappearInBinary64() throws {
        let a = try BigInteger(10).power(45)
        let i = MathValue.complex(ComplexNumber(real: 0, imaginary: 1))
        let matrix = try MathMatrix([[.exact(Rational(a + 1)), i], [.exact(Rational(a)), i]])
        // The exact determinant is i. Projecting the real column first
        // would make the two rows equal and incorrectly report singularity.
        let inverse = try MathEngine().matrixOperation(.inverse, matrix: matrix).requireMatrix()
        XCTAssertEqual(inverse[0, 0].complexValue, ComplexNumber(real: 1))
        XCTAssertEqual(inverse[0, 1].complexValue, ComplexNumber(real: -1))
        XCTAssertEqual(inverse[1, 0].complexValue, ComplexNumber(real: 0, imaginary: 1e45))
        XCTAssertEqual(inverse[1, 1].complexValue, ComplexNumber(real: 0, imaginary: -1e45))
    }

    func testPermutedScalarExactReciprocalKeepsSignedZero() throws {
        let zero = MathValue.integer(0)
        let j = MathValue.complex(ComplexNumber(real: -0.0, imaginary: 2))
        let matrix = try MathMatrix([[zero, .integer(3)], [j, zero]])
        let inverse = try MathEngine().matrixOperation(.inverse, matrix: matrix).requireMatrix()
        let upper = try XCTUnwrap(inverse[0, 1].complexValue)
        XCTAssertEqual(upper.real, 0)
        XCTAssertEqual(upper.real.sign, .minus)
        XCTAssertEqual(upper.imaginary, -0.5)
        XCTAssertEqual(inverse[1, 0].complexValue, ComplexNumber(real: 1.0/3))
    }
}
