import Foundation
import XCTest
@testable import AxiomMath

final class ScientificFunctionTests: XCTestCase {
    func testExactDegreesReduceBeforeRoundingToAnAxis() throws {
        let degrees = MathEngine(angleMode: .degrees)
        XCTAssertEqual(try degrees.evaluate("sin(-360*10^400-30)"), .real(-0.5))
        XCTAssertEqual(try degrees.evaluate("cos(90)"), .real(0))
        XCTAssertEqual(try degrees.evaluate("cot(90)"), .real(0))
        XCTAssertEqual(try degrees.evaluate("tan(45)"), .real(1))
        XCTAssertThrowsError(try degrees.evaluate("tan(123456*180+90)"))
        XCTAssertThrowsError(try degrees.evaluate("sec(-90)"))
        XCTAssertEqual(try degrees.evaluateReal("tan(90+1e-30)"), -5.729577951308232e31)
        XCTAssertLessThan(try degrees.evaluateReal("cos(x)", variables: ["x": Double(90).nextUp]), 0)
        XCTAssertGreaterThan(try degrees.evaluateReal("cos(x)", variables: ["x": Double(90).nextDown]), 0)
    }

    func testTinyRealDenominatorsAreNotPoles() throws {
        let engine = MathEngine()
        XCTAssertThrowsError(try engine.evaluate("tan(pi/2)"))
        XCTAssertThrowsError(try engine.evaluate("csc(pi)"))
        XCTAssertThrowsError(try engine.evaluate("cot(0)"))
        XCTAssertEqual(try engine.evaluateReal("csc(1e-40)"), 1e40)
        XCTAssertEqual(try engine.evaluateReal("cot(-1e-40)"), -1e40)
        XCTAssertEqual(try engine.evaluateReal("tan(1.5707963267948966192313216916398)"), -2.05939707205902e31)
        for x in [(Double.pi / 2).nextUp, (Double.pi / 2).nextDown] {
            XCTAssertEqual(try engine.evaluateReal("sec(x)", variables: ["x": x]), 1 / cos(x))
        }
    }

    func testExactInputsDecideInverseDomains() throws {
        let engine = MathEngine()
        for source in ["arcsin(1+1e-50)", "acos(-1-1e-50)", "asec(1-1e-50)",
                       "arccsc(1-1e-50)", "atanh(1+1e-40)", "acosh(1-1e-40)"] {
            XCTAssertThrowsError(try engine.evaluate(source), source) {
                XCTAssertEqual(($0 as? MathError)?.code, "domain_error", source)
            }
        }
        XCTAssertEqual(try engine.evaluateReal("acos(1-1e-40)"), 1.414213562373095e-20)
        XCTAssertEqual(try engine.evaluateReal("asec(1+1e-40)"), 1.414213562373095e-20)
        XCTAssertEqual(try engine.evaluateReal("acsch(1e-320)"), 737.5203769386545)
        XCTAssertThrowsError(try engine.evaluate("asin(1e-500)"))
    }

    func testLogChangeOfBaseDoesNotProjectEitherLogFirst() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluateReal("ln(1+1e-50)"), 1e-50)
        XCTAssertEqual(try engine.evaluateReal("ln(1-1e-50)"), -1e-50)
        XCTAssertEqual(try engine.evaluateReal("log(1+2e-500,1+1e-500)"), 2)
        XCTAssertEqual(try engine.evaluateReal("log(1e400,1e-400)"), -1)
        XCTAssertThrowsError(try engine.evaluate("ln(1+1e-500)"))
        XCTAssertThrowsError(try engine.evaluate("log(10,1)"))
        XCTAssertEqual(try engine.evaluate("log(-8,2)").complexValue, .init(real: 3, imaginary: .pi / log(2.0)))
        let below = ComplexNumber(real: -1, imaginary: -0.0)
        XCTAssertEqual(try engine.evaluate("ln(z)", bindings: ["z": .complex(below)]).complexValue?.imaginary, -.pi)
    }

    func testReciprocalHyperbolicTailsSurviveIntermediateOverflow() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluateReal("sech(745)"), Double.leastNonzeroMagnitude)
        for source in ["sech(711)", "csch(-720)"] {
            let value = try engine.evaluateReal(source)
            XCTAssertTrue(value.isSubnormal, source)
            XCTAssertEqual(value, try engine.highPrecisionBinary64(source))
        }
        XCTAssertEqual(try engine.evaluateReal("sech(x)", variables: ["x": 711]), try engine.evaluateReal("sech(711)"))
        XCTAssertEqual(try engine.evaluateReal("csch(x)", variables: ["x": -720]), try engine.evaluateReal("csch(-720)"))
        XCTAssertThrowsError(try engine.evaluate("csch(0)"))
    }

    func testPerfectAndNonperfectRationalRootsAtExtremeScales() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("nthroot(-1/8,-3)"), .real(-2))
        XCTAssertEqual(try engine.evaluate("cbrt(-1e-600)"), .real(-1e-200))
        for (source, exact) in [("root(81/625,4)", "3/5"), ("nthroot(1e600,3)", "1e200"),
                                ("nthroot(1/3,1)", "1/3")] {
            XCTAssertEqual(try engine.evaluate(source), try engine.evaluate(exact), source)
        }
        XCTAssertEqual(try engine.evaluateReal("root(2e600,3)"), 1.2599210498948731e200)
        XCTAssertEqual(try engine.evaluateReal("root(2e-600,3)"), 1.2599210498948731e-200)
        XCTAssertEqual(try engine.evaluateReal("sqrt(2e600)"), 1.4142135623730952e300)
        XCTAssertEqual(try engine.evaluateReal("sqrt(2e-600)"), 1.414213562373095e-300)
        XCTAssertEqual(try engine.evaluate("root(-16,2)").complexValue, .init(real: 0, imaginary: 4))
        XCTAssertEqual(try engine.evaluate("root(-16,-2)").complexValue, .init(real: 0, imaginary: -0.25))
        XCTAssertThrowsError(try engine.evaluate("root(0,-3)"))
        XCTAssertThrowsError(try engine.evaluate("root(1,0)"))
    }

    func testBinaryRoundingAndFactorialKeepInputProvenance() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("round(2.675,2)"), .exact(try Rational(67,25)))
        XCTAssertEqual(try engine.evaluate("round(x,2)", variables: ["x": 2.675]), .real(2.67))
        XCTAssertEqual(try engine.evaluate("round(x,2)", variables: ["x": -2.675]), .real(-2.67))
        XCTAssertEqual(try engine.evaluateReal("round(x,2)", variables: ["x": -0.0001]).sign, .minus)
        XCTAssertEqual(try engine.evaluate("factorial(8+1e-40)"), .real(40320))
        XCTAssertEqual(try engine.evaluate("factorial(8)"), .integer(40320))
        XCTAssertEqual(try engine.evaluateReal("factorial(-1+1e-30)"), 1e30)
        XCTAssertThrowsError(try engine.evaluate("factorial(-1)"))
    }

    func testFunctionBindingsAndLazyBranchesRemainAuthoritative() throws {
        var engine = MathEngine()
        try engine.define(name: "sin", parameters: ["x"], expression: "x+2")
        XCTAssertEqual(try engine.evaluate("sin(0)"), .integer(2))
        XCTAssertEqual(try engine.evaluate("builtin(sin,0)"), .real(0))
        XCTAssertEqual(try engine.evaluate("if(true,ln(1+1e-30),csc(0))"), .real(1e-30))
        XCTAssertEqual(try engine.evaluate("nthroot([8,-27,64],3)"),
                       .list([.integer(2), .real(-3), .integer(4)]))
    }
}
