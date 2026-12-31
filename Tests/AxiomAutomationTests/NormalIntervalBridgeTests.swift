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
}
