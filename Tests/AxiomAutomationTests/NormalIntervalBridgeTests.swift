import XCTest
import AxiomMath
import AxiomNumerics
@testable import AxiomAutomation

final class NormalIntervalBridgeTests: XCTestCase {
    func testFormulaAndDistributionPreserveAdjacentBounds() throws {
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        let expected: Double = 0x1.ef8e58e331738p-56
        XCTAssertEqual(try engine.evaluateReal("normaldist().cdf(0.9999999999999999,1)"), expected)
        let earlier = try Rational(decimal: "0.9999999999999999")
        let name = "normaldist().cdf(a,b)"
        XCTAssertEqual(try engine.evaluate(name, bindings: ["a": .exact(earlier), "b": .real(1)]).requireReal(), expected)
        XCTAssertEqual(try engine.evaluate(name, bindings: ["a": .real(1.0.nextDown), "b": .exact(1)]).requireReal(), expected)
        XCTAssertEqual(try engine.evaluate(name, bindings: ["a": .exact(1), "b": .real(1)]).requireReal(), 0)
        let answer = try AutomationService().execute(.init(operation: "distribution", arguments: [
            "name": .string("normal"), "op": .string("probability"),
            "lower": .number(1.0.nextDown), "upper": .number(1)]))
        XCTAssertEqual(try XCTUnwrap(answer.numberValue), expected)
    }

    func testOriginalErrorsAndUnresolvedBoundsRemainDistinct() throws {
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        for (expression, code) in [
            ("normaldist().cdf(1+1e-30,1)", "domain_error"),
            ("normaldist().cdf(1,1+1e-30)", "unsupported_operation"),
            ("normaldist().cdf(1e-400,2)", "resource_limit"),
            ("normaldist().cdf(0,1e400)", "non_real_result")
        ] {
            XCTAssertThrowsError(try engine.evaluate(expression)) { error in
                XCTAssertEqual((error as? MathError)?.code, code, expression)
            }
        }
        XCTAssertEqual(try engine.evaluateReal("normaldist().cdf(1/3,2/6)"), 0)
        let result = try engine.evaluate("normaldist().cdf([38.46,-38.48,38.48],[38.48,-38.46,38.49])")
        let tiny = Double.leastNonzeroMagnitude
        XCTAssertEqual(try result.requireList().map { try $0.requireReal() }, [tiny, tiny, 0])
    }

    func testLongExactRatiosUseTheGeneralProjectionBudget() throws {
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        let scale = try BigInteger("1" + String(repeating: "0", count: 4999))
        // gcd(N+1,2N+1)=1, so normalization retains both 5000-digit operands.
        // q = 1/2 + 1/(4N+2) rounds to the binary64 input 1/2.
        let ratio = try Rational(scale + 1, 2 * scale + 1)
        XCTAssertEqual(ratio.numerator.decimalDigitCount, 5000)
        XCTAssertEqual(ratio.denominator.decimalDigitCount, 5000)
        XCTAssertGreaterThan(ratio, try Rational(1, 2))
        let bindings: [String: MathValue] = ["p": .exact(ratio)]

        // erf(1/(2*sqrt(2))) from independent 200- and 300-digit mpmath
        // evaluations; the normal bridge accepts projected binary64 bounds.
        let expected: Double = 0x1.881d788cab1dbp-2
        let probability = try engine.evaluate("normaldist().cdf(-p,p)", bindings: bindings).requireReal()
        XCTAssertEqual(probability.bitPattern, expected.bitPattern)
        let median = try engine.evaluate("normaldist().inversecdf(p)", bindings: bindings).requireReal()
        XCTAssertEqual(median, 0)
    }

    func testLongExactRatioDomainChecksPrecedeRoundedEndpoints() throws {
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        let scale = try BigInteger("1" + String(repeating: "0", count: 4999))
        let ratio = try Rational(scale + 1, 2 * scale + 1)
        let bindings: [String: MathValue] = ["p": .exact(ratio)]
        for (source, code) in [
            ("normaldist().cdf(p,1/2)", "domain_error"),
            ("normaldist().cdf(1/2,p)", "unsupported_operation")
        ] {
            XCTAssertThrowsError(try engine.evaluate(source, bindings: bindings)) { error in
                XCTAssertEqual((error as? MathError)?.code, code, source)
            }
        }
        XCTAssertThrowsError(try engine.evaluate("normaldist().inversecdf(2*p)", bindings: bindings)) { error in
            guard case NumericsError.invalidArgument = error else {
                return XCTFail("An exact probability above one remains outside the domain: \(error)")
            }
        }
        let nearOne = try Rational(2 * scale, 2 * scale + 1)
        XCTAssertThrowsError(try engine.evaluate("normaldist().inversecdf(p)", bindings: ["p": .exact(nearOne)])) { error in
            guard case NumericsError.unsupported = error else {
                return XCTFail("An interior exact probability is not an infinite endpoint: \(error)")
            }
        }
    }
}
