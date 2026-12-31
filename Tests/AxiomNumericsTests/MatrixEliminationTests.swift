import XCTest
@testable import AxiomNumerics

final class MatrixEliminationTests: XCTestCase {
    func testExtremeColumnUnitsRetainRREFDeterminantInverseAndSolution() throws {
        let a = try Matrix([[1e-308,1e308],[1e-308,-1e308]])
        XCTAssertEqual(try a.rref().matrix, try Matrix.identity(2))
        XCTAssertEqual(try a.determinant(), -2, accuracy: 2 * Double.ulpOfOne)
        let inverse = try a.inverse()
        XCTAssertEqual(inverse[0, 0], 5e307, accuracy: (5e307).ulp)
        XCTAssertEqual(inverse[0, 1], inverse[0, 0])
        XCTAssertEqual(inverse[1, 0], try XCTUnwrap(Double("5e-309")), accuracy: Double.leastNonzeroMagnitude)
        XCTAssertEqual(inverse[1, 1], -inverse[1, 0])
        let solved = try a.solve([1, 1])
        XCTAssertEqual(solved.kind, .unique)
        let coordinates = try XCTUnwrap(solved.particular)
        XCTAssertEqual(coordinates[0], 1e308, accuracy: (1e308).ulp)
        XCTAssertEqual(coordinates[1], 0)
        XCTAssertLessThanOrEqual(try XCTUnwrap(solved.maximumResidual), 2e-15)
    }

    func testRelativePivotPolicySeparatesZeroRowsFromTruePivots() throws {
        let a = try Matrix([[1,1],[1,1+0x1p-45]])
        let ordinary = try a.rref()
        XCTAssertEqual(ordinary.matrix.values, [[1,1],[0,0]])
        XCTAssertEqual(ordinary.pivotColumns, [0])
        XCTAssertEqual(try a.rowSpace(), [[1,1]])
        XCTAssertEqual(try a.columnSpace(), [[1,1]])
        XCTAssertEqual(try a.rref(tolerance: 1e-16).matrix, try Matrix.identity(2))
        XCTAssertEqual(try a.rank(tolerance: 1e-16), 2)
        XCTAssertThrowsError(try a.rank(tolerance: 0))
        let laterPivot = try Matrix([[1,1,0],[1,1+0x1p-45,1]]).rref()
        XCTAssertEqual(laterPivot.pivotColumns, [0,2])
        XCTAssertEqual(laterPivot.matrix.values, [[1,1,0],[0,0,1]])
    }

    func testWideCoordinateProjectionCannotFabricateAnInfiniteOrZeroVector() throws {
        let a = try Matrix([[1e-308,1e308]])
        XCTAssertEqual(try a.rank(), 1)
        XCTAssertEqual(try a.columnSpace(), [[1e-308]])
        XCTAssertThrowsError(try a.rref())
        XCTAssertThrowsError(try a.nullspace())
        let b = try Matrix([[1e308,1e-308]])
        XCTAssertEqual(try b.rank(), 1)
        XCTAssertThrowsError(try b.rref())
        XCTAssertThrowsError(try b.nullspace())
        XCTAssertEqual(try Matrix([[1e-308],[1e308]]).solve([1e-308,1e308]).kind, .unique)
        XCTAssertEqual(try Matrix([[1e-308],[1e308]]).solve([1e-308,1.5e308]).kind, .none)
    }

    func testTraceAndProductsOnlyRoundAfterRecoverableCancellation() throws {
        XCTAssertEqual(try Matrix([[1e20,0,0],[0,3,0],[0,0,-1e20]]).trace(), 3)
        let a = try Matrix([[1e20,3,-1e20]])
        XCTAssertEqual(try a.multiplied(by: [1,1,1]), [3])
        let b = try Matrix([[1e308,-1e308,3]])
        XCTAssertEqual(try b.multiplied(by: Matrix([[2],[2],[1]])).values, [[3]])
        let tiny = Double.leastNonzeroMagnitude
        XCTAssertEqual(try Matrix([[tiny,tiny]]).multiplied(by: [0.5,0.5]), [tiny])
        XCTAssertThrowsError(try Matrix([[tiny]]).multiplied(by: [0.25]))
        XCTAssertThrowsError(try Matrix([[1e308]]).multiplied(by: [2]))
    }
}
