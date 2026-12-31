import XCTest
import AxiomMath
@testable import AxiomAutomation

final class UnifiedComplexMatrixInverseTests: XCTestCase {
    private func installed() -> MathEngine {
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        return engine
    }

    func testBareAndInstalledEnginesShareRoundedResidualValidation() throws {
        let matrix = try MathMatrix([[.complex(ComplexNumber(real: 0, imaginary: 3))]])
        for engine in [MathEngine(), installed()] {
            let inverse = try engine.matrixOperation(.inverse, matrix: matrix).requireMatrix()
            XCTAssertEqual(inverse[0, 0].complexValue, ComplexNumber(real: 0, imaginary: -1.0 / 3))
            // 3 * round(1/3) differs from one by exactly 2^-54.
            XCTAssertThrowsError(try engine.matrixOperation(.inverse, matrix: matrix, tolerance: 1e-20)) { error in
                guard case MathError.nonConvergence = error else {
                    return XCTFail("A rounded residual failure must not change rank or silently pass: \(error)")
                }
            }
        }
    }

    func testDenseGaussianWorkRangeHasIndependentClosedForm() throws {
        let size = 85
        // J^2 = n*J, so (I+iJ)^-1 = I-i/(1+ni)*J. Each expected
        // component below is one correctly rounded integer-ratio division.
        let rows: [[MathValue]] = (0..<size).map { row in
            (0..<size).map { column in
                .complex(ComplexNumber(real: row == column ? 1 : 0, imaginary: 1))
            }
        }
        let matrix = try MathMatrix(rows)
        let denominator = Double(size * size + 1)
        for engine in [MathEngine(), installed()] {
            let inverse = try engine.matrixOperation(.inverse, matrix: matrix).requireMatrix()
            XCTAssertEqual(inverse.rowCount, size)
            XCTAssertEqual(inverse.columnCount, size)
            for row in 0..<size {
                for column in 0..<size {
                    let z = try XCTUnwrap(inverse[row, column].complexValue)
                    let numerator = row == column ? size * size + 1 - size : -size
                    XCTAssertEqual(z.real, Double(numerator) / denominator)
                    XCTAssertEqual(z.imaginary, -1 / denominator)
                }
            }
        }
    }

    func testPermutedMaximumDimensionRetainsReciprocalZeroOrientation() throws {
        let size = 1024
        let rows: [[MathValue]] = (0..<size).map { row in
            (0..<size).map { column in
                guard column == size - 1 - row else { return .integer(0) }
                return row == 0 ? .complex(ComplexNumber(real: -0.0, imaginary: 2)) : .integer(3)
            }
        }
        let inverse = try MathEngine().matrixOperation(.inverse, matrix: MathMatrix(rows)).requireMatrix()
        XCTAssertEqual(inverse.rowCount, size)
        XCTAssertEqual(inverse.columnCount, size)
        for sourceRow in 0..<size {
            let resultRow = size - 1 - sourceRow
            let z = try XCTUnwrap(inverse[resultRow, sourceRow].complexValue)
            XCTAssertEqual(z.real, sourceRow == 0 ? 0 : 1.0 / 3)
            XCTAssertEqual(z.imaginary, sourceRow == 0 ? -0.5 : 0)
            XCTAssertEqual(inverse[resultRow, (sourceRow + 1) % size].complexValue, ComplexNumber(real: 0))
            if sourceRow == 0 { XCTAssertEqual(z.real.sign, .minus) }
        }
    }

    func testBareEngineRetainsWideExactRationalComponents() throws {
        let scale = try BigInteger(10).power(5000)
        let q = try Rational(scale + 1, scale + 3)
        let matrix = try MathMatrix([
            [.exact(q), .complex(ComplexNumber(real: 0, imaginary: 1))],
            [.complex(ComplexNumber(real: 0, imaginary: 1)), .integer(1)]
        ])
        let inverse = try MathEngine().matrixOperation(.inverse, matrix: matrix).requireMatrix()
        for row in 0..<2 {
            for column in 0..<2 {
                let z = try XCTUnwrap(inverse[row, column].complexValue)
                XCTAssertEqual(z.real, row == column ? 0.5 : 0)
                XCTAssertEqual(z.imaginary, row == column ? 0 : -0.5)
            }
        }
        XCTAssertFalse(inverse.isExact)
    }
}
