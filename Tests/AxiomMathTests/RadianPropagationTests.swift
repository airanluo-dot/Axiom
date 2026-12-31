import Foundation
import XCTest
@testable import AxiomMath

/// Both evaluators must preserve the source of a value that was actually
/// selected or returned, without evaluating a discarded branch.
final class RadianPropagationTests: XCTestCase {
    func testReturnedUserArgumentRetainsItsRadianSource() throws {
        var engine = MathEngine()
        try engine.define(name: "pass", parameters: ["u"], expression: "u")
        let source = "tan(pass(pi/2))"
        XCTAssertThrowsError(try engine.evaluate(source)) {
            XCTAssertEqual(($0 as? MathError)?.code, "domain_error")
        }
        let planned = try engine.componentPlan(source, independentVariables: []).makeSession()
        XCTAssertThrowsError(try planned.evaluate(path: .init())) {
            XCTAssertEqual(($0 as? MathError)?.code, "domain_error")
        }

        let x = Double.pi / 2
        let expected = tan(x)
        XCTAssertEqual(try engine.evaluateReal("tan(pass(x))", variables: ["x": x]),
                       expected, accuracy: 2 * expected.ulp)
        let numeric = try engine.componentPlan("tan(pass(x))", independentVariables: ["x"]).makeSession()
        XCTAssertEqual(try numeric.evaluate(path: .init(), variables: ["x": x]).requireReal(),
                       expected, accuracy: 2 * expected.ulp)
    }

    func testUserListArgumentRetainsEachMembersRadianSource() throws {
        var engine = MathEngine()
        try engine.define(name: "wave", parameters: ["u"], expression: "sin(u)")
        let source = "wave([pi,pi/2])"
        XCTAssertEqual(try engine.evaluate(source), .list([.real(0), .real(1)]))
        let planned = try engine.componentPlan(source, independentVariables: []).makeSession()
        XCTAssertEqual(try planned.evaluate(path: .init(indices: [1])), .real(0))
        XCTAssertEqual(try planned.evaluate(path: .init(indices: [2])), .real(1))

        let raw: [Double] = [.pi, .pi / 2]
        engine.setVariable(name: "v", value: .list(raw.map { .real($0) }))
        let rawValue = try engine.evaluate("wave(v)")
        guard case .list(let values) = rawValue else {
            return XCTFail("The user function must retain the argument's list shape")
        }
        XCTAssertEqual(values.count, raw.count)
        let numeric = try engine.componentPlan("wave(v)", independentVariables: []).makeSession()
        for (index, value) in values.enumerated() {
            let expected = sin(raw[index])
            XCTAssertEqual(try value.requireReal(), expected, accuracy: 2 * expected.ulp)
            XCTAssertEqual(try numeric.evaluate(path: .init(indices: [index + 1])).requireReal(),
                           expected, accuracy: 2 * expected.ulp)
        }
    }

    func testSelectedBranchesRetainRadianSourceWithoutEvaluatingDiscardedValues() throws {
        let engine = MathEngine()
        for source in ["sin(if(true,pi,1/0))", "sin(if(false,1/0,pi))"] {
            XCTAssertEqual(try engine.evaluate(source), .real(0))
            let planned = try engine.componentPlan(source, independentVariables: []).makeSession()
            XCTAssertEqual(try planned.evaluate(path: .init()), .real(0))
        }
        let pole = "tan(if(true,pi/2,1/0))"
        XCTAssertThrowsError(try engine.evaluate(pole)) {
            XCTAssertEqual(($0 as? MathError)?.code, "domain_error")
        }
        let polePlan = try engine.componentPlan(pole, independentVariables: []).makeSession()
        XCTAssertThrowsError(try polePlan.evaluate(path: .init())) {
            XCTAssertEqual(($0 as? MathError)?.code, "domain_error")
        }

        let dynamic = "sin(if(flag,pi,1/0))"
        XCTAssertEqual(try engine.evaluate(dynamic, bindings: ["flag": .boolean(true)]), .real(0))
        let selected = try engine.componentPlan(dynamic, independentVariables: ["flag"]).makeSession()
        XCTAssertEqual(try selected.evaluate(path: .init(), bindings: ["flag": .boolean(true)]), .real(0))
    }

    func testRawBinary64InputsRemainNumericAfterSelectionAndCalls() throws {
        var engine = MathEngine()
        try engine.define(name: "pass", parameters: ["u"], expression: "u")
        let x = 3537118876014220.0
        let expected = sin(x)
        let source = "sin(pass(if(flag,x,1/0)))"
        let bindings: [String: MathValue] = ["flag": .boolean(true), "x": .real(x)]
        XCTAssertEqual(try engine.evaluate(source, bindings: bindings).requireReal(),
                       expected, accuracy: 2 * expected.ulp)
        let planned = try engine.componentPlan(source, independentVariables: ["flag", "x"]).makeSession()
        XCTAssertEqual(try planned.evaluate(path: .init(), bindings: bindings).requireReal(),
                       expected, accuracy: 2 * expected.ulp)

        engine.constants["pi"] = .real(.pi)
        XCTAssertEqual(try engine.evaluateReal("sin(pass(pi))"), sin(Double.pi),
                       accuracy: 2 * sin(Double.pi).ulp)
        XCTAssertEqual(try engine.evaluate("sin(pass(builtin(pi)))"), .real(0))
    }
}
