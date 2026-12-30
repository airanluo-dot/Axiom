import XCTest
@testable import AxiomMath

final class ArithmeticPrecisionTests: XCTestCase {
    func testExactDecimalRoundingDoesNotPassThroughBinary64() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("round(1.005,2)"), .exact(try Rational(201, 200)))
        XCTAssertEqual(try engine.evaluate("round(-1.005,2)"), .exact(try Rational(-201, 200)))
        XCTAssertEqual(try engine.evaluate("round(2.675,2)"), .exact(try Rational(107, 40)))
        XCTAssertEqual(try engine.evaluate("round(1250,-2)"), .integer(1300))
        XCTAssertEqual(try engine.evaluate("round(-1250,-2)"), .integer(-1300))
        XCTAssertEqual(try engine.evaluate("round(999/1000,2)"), .integer(1))
        XCTAssertEqual(try engine.evaluate("round(10^400+0.005,2)-10^400"), .exact(try Rational(1, 100)))
        XCTAssertEqual(try engine.evaluate("round(1e-400,400)"), .exact(try Rational(decimal: "1e-400")))
        XCTAssertEqual(try engine.evaluate("round(1e-400,399)"), .integer(0))
        XCTAssertThrowsError(try engine.evaluate("round(1,10001)"))
        XCTAssertEqual(try engine.evaluateReal("round(x,20)", variables: ["x": 1e300]), 1e300)
    }

    func testModuloAndRemainderRetainExactHugeAndFractionalOperands() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("mod(10^400,3)"), .integer(1))
        XCTAssertEqual(try engine.evaluate("mod(-10^400,3)"), .integer(2))
        XCTAssertEqual(try engine.evaluate("mod(10^400,-3)"), .integer(-2))
        XCTAssertEqual(try engine.evaluate("remainder(-10^400,3)"), .integer(-1))
        XCTAssertEqual(try engine.evaluate("mod(7/3,2/3)"), .exact(try Rational(1, 3)))
        XCTAssertEqual(try engine.evaluate("mod(-7/3,2/3)"), .exact(try Rational(1, 3)))
        XCTAssertEqual(try engine.evaluate("remainder(-7/3,2/3)"), .exact(try Rational(-1, 3)))
        XCTAssertEqual(try engine.evaluate("mod(1e-400,3e-401)"), .exact(try Rational(decimal: "1e-401")))
        XCTAssertThrowsError(try engine.evaluate("mod(10^400,0)"))
        XCTAssertTrue(try engine.evaluateReal("mod(x,y)", variables: ["x": 1e300, "y": 3e-300]).isFinite)
    }

    func testCorrelationIsInvariantUnderExtremeFiniteScaling() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluateReal("corr([1e200,2e200],[1e200,2e200])"), 1, accuracy: 1e-14)
        XCTAssertEqual(try engine.evaluateReal("corr([1e200,2e200],[-1e200,-2e200])"), -1, accuracy: 1e-14)
        XCTAssertEqual(try engine.evaluateReal("corr([1e-300,2e-300],[2e-300,4e-300])"), 1, accuracy: 1e-14)
        XCTAssertEqual(try engine.evaluateReal("corr([-1e308,0,1e308],[-1,0,1])"), 1, accuracy: 1e-14)
        XCTAssertEqual(try engine.evaluateReal("corr([1,2,3],[1,4,2])"), sqrt(3.0 / 28), accuracy: 1e-14)
        XCTAssertThrowsError(try engine.evaluate("corr([1,1],[1,2])"))
        XCTAssertThrowsError(try engine.evaluate("corr([1],[2])"))
    }
}
