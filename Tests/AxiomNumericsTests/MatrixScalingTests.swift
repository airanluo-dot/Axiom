import XCTest
@testable import AxiomNumerics

final class MatrixScalingTests: XCTestCase {
    func testIndependentRowUnitsDoNotErasePivots() throws {
        let diagonal = try Matrix([[1e20,0],[0,1]])
        XCTAssertEqual(try diagonal.determinant() / 1e20, 1, accuracy: 1e-14)
        XCTAssertEqual(try diagonal.rref().rank, 2)
        let inverse = try diagonal.inverse()
        XCTAssertEqual(inverse[0,0] * 1e20, 1, accuracy: 1e-14)
        XCTAssertEqual(inverse[1,1], 1)
        let system = try Matrix([[1e20,2e20],[3,4]]).solve([5e20,11])
        XCTAssertEqual(system.kind, .unique)
        let answer = try XCTUnwrap(system.particular)
        XCTAssertEqual(answer[0], 1, accuracy: 1e-12)
        XCTAssertEqual(answer[1], 2, accuracy: 1e-12)
    }

    func testDeterminantAvoidsIntermediateOverflowAndUnderflow() throws {
        let large = try Matrix([[1e200,0,0],[0,1e200,0],[0,0,1e-200]])
        XCTAssertEqual(try large.determinant() / 1e200, 1, accuracy: 1e-14)
        let small = try Matrix([[1e-200,0,0],[0,1e-200,0],[0,0,1e200]])
        XCTAssertEqual(try small.determinant() / 1e-200, 1, accuracy: 1e-14)
        XCTAssertThrowsError(try Matrix([[1e-200,0],[0,1e-200]]).determinant())
        XCTAssertThrowsError(try Matrix([[1e200,0],[0,1e200]]).determinant())
    }

    func testConsistencyUsesEachEliminatedEquationsScale() throws {
        let matrix = try Matrix([[1e20,1e20],[1,1]])
        XCTAssertEqual(try matrix.solve([1e20,1]).kind, .infinite)
        XCTAssertEqual(try matrix.solve([1e20,2]).kind, .none)
        XCTAssertEqual(try Matrix([[0]]).solve([Double.leastNonzeroMagnitude]).kind, .none)
        XCTAssertEqual(try Matrix([[0]]).solve([0]).kind, .infinite)
    }
}
