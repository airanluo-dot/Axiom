import XCTest
import AxiomMath
import AxiomNumerics
@testable import AxiomAutomation

final class NormalTailBridgeTests: XCTestCase {
    func testExactProbabilityDoesNotBecomeAnUnboundedEndpoint() throws {
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        let expected = 0x1.06b48528cea52p+3
        let literal = try engine.evaluateReal("normaldist().inversecdf(0.9999999999999999)")
        XCTAssertEqual(literal.bitPattern, expected.bitPattern)
        let exact = try Rational(decimal: "0.9999999999999999")
        for probability in [MathValue.exact(exact), .real(Double(1).nextDown)] {
            let value = try engine.evaluate("normaldist().inversecdf(p)", bindings: ["p": probability]).requireReal()
            XCTAssertEqual(value.bitPattern, expected.bitPattern)
        }
        let structured = try AutomationService().execute(.init(operation: "distribution", arguments:
            ["name": .string("normal"), "op": .string("quantile"), "p": .number(Double(1).nextDown)]))
        XCTAssertEqual(try XCTUnwrap(structured.numberValue).bitPattern, expected.bitPattern)
        for source in ["normaldist().inversecdf(1-1e-30)", "normaldist().inversecdf(1e-400)"] {
            XCTAssertThrowsError(try engine.evaluate(source)) { error in
                guard case NumericsError.unsupported = error else {
                    return XCTFail("An interior exact probability is not an infinite endpoint: \(error)")
                }
            }
        }
    }

    func testFormulaEntryUsesSharedExtremeTailAndAffineResults() throws {
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        XCTAssertEqual(try engine.evaluateReal("normaldist().cdf(-38.48)"), Double.leastNonzeroMagnitude)
        XCTAssertEqual(try engine.evaluateReal("normaldist().inversecdf(5e-324)").bitPattern,
                       (-0x1.33bd3f27fcd03p+5 as Double).bitPattern)
        XCTAssertEqual(try engine.evaluateReal("normaldist(1e308,1e308).inversecdf(0.025)").bitPattern,
                       (-0x1.1168253ca4faap+1023 as Double).bitPattern)
        XCTAssertEqual(try engine.evaluateReal("ztest([38.49],1).null(0).p"), Double.leastNonzeroMagnitude)
        for source in ["normaldist().inversecdf(0)", "normaldist().inversecdf(1)", "normaldist().inversecdf(-0.1)"] {
            XCTAssertThrowsError(try engine.evaluate(source))
        }
    }
}
