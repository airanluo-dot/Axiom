import XCTest
import AxiomMath
@testable import AxiomAutomation

final class ComplexMatrixInverseBoundaryTests: XCTestCase {
    private func engine() -> MathEngine {
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        return engine
    }

    func testLargeExactRatiosDoNotInheritTheOld4096ByteProjectionLimit() throws {
        let scale = try BigInteger(10).power(5000)
        let q = try Rational(scale + 1, scale + 3)
        let matrix = try MathMatrix([
            [.exact(q), .complex(ComplexNumber(real: 0, imaginary: 1))],
            [.complex(ComplexNumber(real: 0, imaginary: 1)), .integer(1)]
        ])
        let inverse = try engine().matrixOperation(.inverse, matrix: matrix).requireMatrix()
        // q=1-2/(10^5000+3). Each nonzero inverse component is on the
        // indicated side of 1/2 by less than 10^-4999, hence rounds to ±1/2.
        for row in 0..<2 {
            for column in 0..<2 {
                let value = try XCTUnwrap(inverse[row, column].complexValue)
                XCTAssertEqual(value.real, row == column ? 0.5 : 0)
                XCTAssertEqual(value.imaginary, row == column ? 0 : -0.5)
            }
        }
        XCTAssertFalse(inverse.isExact)
    }

    func testToleranceChecksRoundedResidualWithoutChangingExactRank() throws {
        let engine = engine()
        let exactInverse = try MathMatrix([
            [.integer(0), .complex(ComplexNumber(real: 0, imaginary: 1))],
            [.complex(ComplexNumber(real: 0, imaginary: 1)), .integer(0)]
        ])
        let inverse = try engine.matrixOperation(.inverse, matrix: exactInverse, tolerance: 1e-300).requireMatrix()
        XCTAssertEqual(inverse[0, 1].complexValue?.imaginary, -1)
        let fractional = try engine.evaluate("matrix([[1/3,i],[i,2/3]])").requireMatrix()
        XCTAssertThrowsError(try engine.matrixOperation(.inverse, matrix: fractional, tolerance: 1e-20)) { error in
            guard case MathError.nonConvergence = error else {
                return XCTFail("An unattainable projected residual must not be called singular: \(error)")
            }
        }
    }
}
