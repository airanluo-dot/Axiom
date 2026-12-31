import XCTest
import AxiomMath
@testable import AxiomNumerics

final class MatrixRangeReplayTests: XCTestCase {
    func testRetainsOffDiagonalInformationBeforeRestoringUnits() throws {
        let tiny = 0x1p-1022, huge = 0x1p1023
        let a = try Matrix([[tiny, huge], [tiny, 0]])
        let inverse = try a.inverse()
        XCTAssertEqual(inverse.values, [[0, 0x1p1022], [0x1p-1023, -0x1p-1023]])
        XCTAssertEqual(try inverse.multiplied(by: a), try Matrix.identity(2))
        XCTAssertEqual(try a.multiplied(by: inverse), try Matrix.identity(2))
        let result = try a.solve([0, 1])
        XCTAssertEqual(result.kind, .unique)
        XCTAssertEqual(result.particular, [0x1p1022, -0x1p-1023])
        XCTAssertEqual(result.maximumResidual, 0)
        XCTAssertEqual(try a.determinant(), -2)
        XCTAssertEqual(try a.rref().matrix, try Matrix.identity(2))
    }

    func testRestorationIsOnlyRequiredForRequestedCoordinates() throws {
        let a = try Matrix([[0x1p-1022,0x1p1023,0],[0x1p-1022,0,1]])
        XCTAssertEqual(try a.rank(), 2)
        XCTAssertEqual(try a.columnSpace(), [[0x1p-1022,0x1p-1022],[0x1p1023,0]])
        let basis = try a.nullspace()
        XCTAssertEqual(basis, [[-0x1p1022, 0x1p-1023, 1]])
        XCTAssertEqual(try a.multiplied(by: basis[0]), [0, 0])
        let b = try Matrix([[0x1p-1022,0x1p1023,0],[0x1p-1022,0,0x1p1023]])
        XCTAssertEqual(try b.rank(), 2)
        XCTAssertThrowsError(try b.rref())
    }

    func testExactReplayKeepsRelativePivotAndConsistencyThresholds() throws {
        let t = 0x1p-1022, h = 0x1p1023
        let a = try Matrix([[t,h,0,0],[t,0,0,0],[0,0,1,1],[0,0,1,1+0x1p-45]])
        XCTAssertEqual(try a.rank(), 3)
        XCTAssertEqual(try a.determinant(), 0)
        XCTAssertThrowsError(try a.inverse())
        XCTAssertEqual(try a.rank(tolerance: 1e-16), 4)
        XCTAssertEqual(try a.determinant(tolerance: 1e-16), -0x1p-44)
        XCTAssertEqual(try a.solve([0,1,0,1]).kind, .none)
        XCTAssertEqual(try a.solve([0,1,1,1+0x1p-45]).kind, .infinite)
        XCTAssertEqual(try a.solve([0,1,1,1+0x1p-45], tolerance: 1e-16).kind, .unique)
    }

    func testCancellationReachesOriginalInputReplay() async throws {
        let a = try Matrix([[1,0],[0,1]])
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try a.replayElimination(augment: nil, tolerance: 1e-12, restoreRows: true)
        }
        do { try await task.value; XCTFail("Unexpected completion") }
        catch is CancellationError {}
    }

    func testRestoredSmallestCoordinateSurvivesAndUnrepresentableCoordinatesFail() throws {
        let a = try Matrix([[0x1p-1022, 0x1p1023], [0x1p-1022, 0]])
        let result = try a.solve([0, 0x1p-51])
        XCTAssertEqual(result.kind, .unique)
        XCTAssertEqual(result.particular, [0x1p971, -Double.leastNonzeroMagnitude])
        XCTAssertEqual(result.maximumResidual, 0)
        XCTAssertEqual(try a.multiplied(by: XCTUnwrap(result.particular)), [0, 0x1p-51])

        // These exact solutions contain -2^-1075 and 2^1024 respectively.
        // Neither may be serialized as a successful zero or infinity.
        for rhs in [0x1p-52, 4.0] {
            XCTAssertThrowsError(try a.solve([0, rhs])) { error in
                XCTAssertEqual((error as? MathError)?.code, "unsupported_operation")
            }
        }
    }

    func testInconsistencyIsDecidedBeforeProjectingUnrepresentableCoordinates() throws {
        let t = 0x1p-1022, h = 0x1p1023
        let a = try Matrix([[t, h], [t, 0], [t, 0]])
        let consistent = try a.solve([0, 1, 1])
        XCTAssertEqual(consistent.kind, .unique)
        XCTAssertEqual(consistent.particular, [0x1p1022, -0x1p-1023])
        XCTAssertEqual(consistent.maximumResidual, 0)

        // The last two left sides are identical but the right sides differ.
        // Attempting to project a partial solution first would overflow.
        let inconsistent = try a.solve([0, h, 1])
        XCTAssertEqual(inconsistent.kind, .none)
        XCTAssertEqual(inconsistent.rank, 2)
        XCTAssertNil(inconsistent.particular)
    }

}
