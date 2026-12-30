import XCTest
@testable import AxiomNumerics

final class PolynomialIsolationTests: XCTestCase {
    func testQuarticFindsEvenMultiplicityAndCrossingRoots() throws {
        // (x-1)^2(x+2)(x-3) = x^4 - 3x^3 - 3x^2 + 11x - 6.
        let roots = try LowDegreePolynomial.realRoots([-6,11,-3,-3,1])
        XCTAssertEqual(roots.count, 3)
        for (actual, expected) in zip(roots, [-2.0,1,3]) { XCTAssertEqual(actual, expected, accuracy: 1e-10) }
    }
    func testNoRealRootsAndTinySymmetricRoots() throws {
        XCTAssertTrue(try LowDegreePolynomial.realRoots([1,0,0,0,1]).isEmpty)
        let roots = try LowDegreePolynomial.realRoots([-1e-40,0,1])
        XCTAssertEqual(roots.count, 2)
        XCTAssertEqual(roots[0] / 1e-20, -1, accuracy: 1e-10)
        XCTAssertEqual(roots[1] / 1e-20, 1, accuracy: 1e-10)
        XCTAssertThrowsError(try LowDegreePolynomial.realRoots([0,0,0]))
    }
}
