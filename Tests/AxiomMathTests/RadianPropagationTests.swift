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

    func testTransparentReturnsKeepOffsetsAndOpaqueResultsStayNumeric() throws {
        var engine = MathEngine()
        try engine.define(name: "pass", parameters: ["u"], expression: "u")
        for expression in ["sin(pass((pi+1e-30)-pi))",
                           "sin(pass(if(true,(pi+1e-30)-pi,1/0)))"] {
            XCTAssertEqual(try engine.evaluateReal(expression), 1e-30)
            let plan = try engine.componentPlan(expression, independentVariables: []).makeSession()
            XCTAssertEqual(try plan.evaluate(path: .init()).requireReal(), 1e-30)
        }
        for expression in ["sin(sin(pi/2))", "sin(real(complex(pi,0)))"] {
            let expected = expression == "sin(sin(pi/2))" ? sin(1.0) : sin(Double.pi)
            XCTAssertEqual(try engine.evaluateReal(expression), expected, accuracy: 2 * expected.ulp)
            let plan = try engine.componentPlan(expression, independentVariables: []).makeSession()
            XCTAssertEqual(try plan.evaluate(path: .init()).requireReal(), expected, accuracy: 2 * expected.ulp)
        }
    }

    func testDelayedListSelectionCarriesOnlySelectedSources() throws {
        var engine = MathEngine()
        try engine.define(name: "wave", parameters: ["u"], expression: "sin(u)")
        let expressions = [
            "sin(if([true,false],[pi,1/0],[1/0,pi/2]))",
            "wave(if([true,false],[pi,1/0],[1/0,pi/2]))"
        ]
        for expression in expressions {
            XCTAssertEqual(try engine.evaluate(expression), .list([.real(0), .real(1)]))
            let plan = try engine.componentPlan(expression, independentVariables: []).makeSession()
            XCTAssertEqual(try plan.evaluate(path: .init(indices: [1])), .real(0))
            XCTAssertEqual(try plan.evaluate(path: .init(indices: [2])), .real(1))
        }
    }

    func testRawRebindingClearsTheOuterSourceAcrossDelayedScopes() throws {
        var engine = MathEngine()
        try engine.define(name: "g", parameters: ["t"], expression: "sin(u)")
        let plain = "with(with(g(0),u,real(complex(1,0))),u,pi)"
        let delayed = "with(if([true],with(g(0),u,real(complex(1,0))),0),u,pi)"
        XCTAssertEqual(try engine.evaluateReal(plain), sin(1), accuracy: 2 * sin(1.0).ulp)
        let actual = try engine.evaluate(delayed).requireList()
        XCTAssertEqual(actual.count, 1)
        XCTAssertEqual(try actual[0].requireReal(), sin(1), accuracy: 2 * sin(1.0).ulp)
        let plan = try engine.componentPlan(delayed, independentVariables: []).makeSession()
        XCTAssertEqual(try plan.evaluate(path: .init(indices: [1])).requireReal(), sin(1),
                       accuracy: 2 * sin(1.0).ulp)
    }

    func testSourceCaptureDoesNotRepeatConditionsOrNativeCalls() throws {
        let calls = RadianPropagationCounter()
        var engine = MathEngine()
        engine.registerFunction(name: "gate") { _ in calls.increment(); return .boolean(true) }
        let expression = "sin(if(gate(),pi,1/0))"
        XCTAssertEqual(try engine.evaluate(expression), .real(0))
        XCTAssertEqual(calls.count, 1)
        let plan = try engine.componentPlan(expression, independentVariables: []).makeSession()
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(try plan.evaluate(path: .init()), .real(0))
        XCTAssertEqual(calls.count, 2)

        engine.registerFunction(name: "opaque") { values in calls.increment(); return values[0] }
        XCTAssertEqual(try engine.evaluateReal("sin(opaque(pi))"), sin(Double.pi),
                       accuracy: 2 * sin(Double.pi).ulp)
        XCTAssertEqual(calls.count, 3)
    }

    func testPercentArithmeticRetainsTheSameSelectedSourceInBothEvaluators() throws {
        let engine = MathEngine()
        let zero = "sin((100*pi)%)"
        XCTAssertEqual(try engine.evaluate(zero), .real(0))
        let zeroPlan = try engine.componentPlan(zero, independentVariables: []).makeSession()
        XCTAssertEqual(try zeroPlan.evaluate(path: .init()), .real(0))

        let pole = "tan((50*pi)%)"
        XCTAssertThrowsError(try engine.evaluate(pole)) {
            XCTAssertEqual(($0 as? MathError)?.code, "domain_error")
        }
        let polePlan = try engine.componentPlan(pole, independentVariables: []).makeSession()
        XCTAssertThrowsError(try polePlan.evaluate(path: .init())) {
            XCTAssertEqual(($0 as? MathError)?.code, "domain_error")
        }
    }

    func testCachedSourceSurvivesAnUnsupportedStructuralProduct() throws {
        let engine = MathEngine()
        let variables: [String: Double] = ["a": 1e16, "b": 1]
        // The ordinary binary64 subexpression produces zero. The successful
        // execution therefore leaves pi as the outer argument; a structural
        // attempt that cannot represent its product must retain that source.
        let expression = "sin((pi*((a+b)-a)+1)*pi)"
        XCTAssertEqual(try engine.evaluateReal(expression, variables: variables), 0)
        let plan = try engine.componentPlan(expression, independentVariables: ["a", "b"]).makeSession()
        XCTAssertEqual(try plan.evaluate(path: .init(), variables: variables).requireReal(), 0)
    }

    func testSequenceReducersRetainTheSourcesTheyActuallyCombine() throws {
        let engine = MathEngine()
        for expression in ["sin(sum(pi,k,1,1))", "sin(product(pi,k,1,1))"] {
            XCTAssertEqual(try engine.evaluate(expression), .real(0))
            let plan = try engine.componentPlan(expression, independentVariables: []).makeSession()
            XCTAssertEqual(try plan.evaluate(path: .init()), .real(0))
        }
    }

    func testDerivativeListArgumentsRetainPerLeafSources() throws {
        var engine = MathEngine()
        try engine.define(name: "quadratic", parameters: ["u"], expression: "u^2/2")
        let expression = "sin(quadratic'([pi/2,pi]))"
        XCTAssertEqual(try engine.evaluate(expression), .list([.real(1), .real(0)]))
        let plan = try engine.componentPlan(expression, independentVariables: []).makeSession()
        XCTAssertEqual(try plan.evaluate(path: .init(indices: [1])), .real(1))
        XCTAssertEqual(try plan.evaluate(path: .init(indices: [2])), .real(0))
    }
}

private final class RadianPropagationCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0
    func increment() { lock.lock(); defer { lock.unlock() }; storage += 1 }
    var count: Int { lock.lock(); defer { lock.unlock() }; return storage }
}
