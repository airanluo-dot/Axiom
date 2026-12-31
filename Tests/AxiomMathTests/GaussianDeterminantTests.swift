import Foundation
import XCTest
@testable import AxiomMath

final class GaussianDeterminantTests: XCTestCase {
    private let i = MathValue.complex(ComplexNumber(real: 0, imaginary: 1))

    func testRealFractionsSurviveUntilTheFinalProjection() throws {
        let engine = MathEngine()
        let value = try engine.evaluate("det(matrix([[1/3,i],[i,2/3]]))")
        let z = try XCTUnwrap(value.complexValue)
        XCTAssertEqual(z.real, 11.0 / 9.0)
        XCTAssertEqual(z.imaginary, 0)
        XCTAssertFalse(value.isExact)
        XCTAssertEqual(try engine.evaluate("det(matrix([[1/3,1],[1,2/3]]))"),
                       .exact(try Rational(-7,9)))
    }

    func testNonrepresentableIntermediatesCancelExactly() throws {
        let a = try BigInteger(10).power(340)
        let matrix = try MathMatrix([[.exact(Rational(a)), i], [.exact(Rational(a - 1)), i]])
        let determinant = try MathEngine().matrixOperation(.determinant, matrix: matrix)
        XCTAssertEqual(determinant, i)
    }

    func testScalarSignAndRepresentableSubnormalSurvive() throws {
        let z = MathValue.complex(ComplexNumber(real: -0.0, imaginary: .leastNonzeroMagnitude))
        let engine = MathEngine()
        let scalar = try engine.matrixOperation(.determinant, matrix: MathMatrix([[z]]))
        let value = try XCTUnwrap(scalar.complexValue)
        XCTAssertEqual(value.real.sign, .minus)
        XCTAssertEqual(value.imaginary, .leastNonzeroMagnitude)
        let matrix = try MathMatrix([[.integer(1), i], [z, .integer(0)]])
        let result = try XCTUnwrap(engine.matrixOperation(.determinant, matrix: matrix).complexValue)
        XCTAssertEqual(result.real, .leastNonzeroMagnitude)
        XCTAssertEqual(result.imaginary, 0)
    }

    func testTriangularMatrixAboveDenseLimitRetainsItsProduct() throws {
        let dim = 129
        var rows = try MathMatrix.identity(dim).values
        rows[0][dim-1] = .integer(5)
        rows[dim-1][dim-1] = i
        XCTAssertEqual(try MathEngine().matrixOperation(.determinant, matrix: MathMatrix(rows)), i)
        rows[dim-1][0] = i
        XCTAssertThrowsError(try MathEngine().matrixOperation(.determinant, matrix: MathMatrix(rows))) {
            guard case MathError.resourceLimit = $0 else { return XCTFail("Unexpected error: \($0)") }
        }
    }

    func testConcurrentIndependentDenseDeterminants() async throws {
        // Expansion along the first row gives -i - i - 2i.
        let matrix = try MathMatrix([[.integer(1), i, .integer(2)], [.integer(0), .integer(1), i],
                                     [i, .integer(1), .integer(0)]])
        try await withThrowingTaskGroup(of: MathValue.self) { group in
            for _ in 0..<24 {
                group.addTask { try MathEngine().matrixOperation(.determinant, matrix: matrix) }
            }
            for try await result in group {
                XCTAssertEqual(result, .complex(ComplexNumber(real: 0, imaginary: -4)))
            }
        }
    }
}
