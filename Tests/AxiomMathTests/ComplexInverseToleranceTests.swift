import XCTest
@testable import AxiomMath

final class ComplexInverseToleranceTests: XCTestCase {
    private func inverse(_ values: [[MathValue]], _ tolerance: Double) throws -> MathMatrix {
        try MathEngine().matrixOperation(.inverse, matrix: MathMatrix(values), tolerance: tolerance).requireMatrix()
    }

    func testRoundedUnitFractionHonorsBothSidesOfItsResidual() throws {
        // The nearest binary64 to 1/3 is (1 - 2^-54)/3.
        let third = MathValue.complex(ComplexNumber(real: 0, imaginary: 3))
        let boundary = 0x1p-54
        let result = try inverse([[third]], boundary)
        XCTAssertEqual(result[0, 0].complexValue?.imaginary, -1.0/3)
        XCTAssertThrowsError(try inverse([[third]], boundary.nextDown)) { error in
            guard case MathError.nonConvergence = error else {
                return XCTFail("Rounded reciprocal should fail only its residual: \(error)")
            }
        }
        XCTAssertThrowsError(try inverse([[.integer(0), third], [.integer(1), .integer(0)]], boundary.nextDown)) { error in
            guard case MathError.nonConvergence = error else {
                return XCTFail("Off-diagonal reciprocal should fail only its residual: \(error)")
            }
        }
    }

    func testInconclusiveEntryBoundUsesActualTwoSidedResidual() throws {
        // B = [[1, -i/3], [0, 1/3]]. The entrywise relative error exceeds
        // 2^-55, but both product residuals equal 2^-54 in infinity norm,
        // with a scale close to 4. A pessimistic bound cannot reject B.
        let i = MathValue.complex(ComplexNumber(real: 0, imaginary: 1))
        let rows: [[MathValue]] = [[.integer(1), i], [.integer(0), .integer(3)]]
        let result = try inverse(rows, 0x1p-55)
        XCTAssertEqual(result[1, 1].complexValue?.real, 1.0/3)
        XCTAssertEqual(result[0, 1].complexValue?.imaginary, -1.0/3)
        XCTAssertThrowsError(try inverse(rows, 0x1p-58)) { error in
            guard case MathError.nonConvergence = error else {
                return XCTFail("An unattainable residual does not change the rank: \(error)")
            }
        }
    }

    func testExactlyRepresentedSubnormalSurvivesStrictTolerance() throws {
        let large = MathValue.complex(ComplexNumber(real: 0, imaginary: 0x1p1023))
        let result = try inverse([[large]], .leastNonzeroMagnitude)
        let v = try XCTUnwrap(result[0, 0].complexValue?.imaginary)
        XCTAssertTrue(v.isSubnormal)
        XCTAssertEqual(v, -Double.leastNormalMagnitude / 2)
    }
}
