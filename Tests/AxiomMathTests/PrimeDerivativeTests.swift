import XCTest
@testable import AxiomMath

final class PrimeDerivativeTests: XCTestCase {
    func testUnicodeTeXAndRepeatedPrimeUseTheSameSymbolicFunction() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["x"], expression: "x^4-2*x^2+3")
        XCTAssertEqual(try engine.evaluate("f'(2)"), .integer(24))
        XCTAssertEqual(try engine.evaluate("f′(2)"), .integer(24))
        XCTAssertEqual(try engine.evaluate("f″(2)"), .integer(44))
        XCTAssertEqual(try engine.evaluate("f‴(2)"), .integer(48))
        XCTAssertEqual(try engine.evaluate(#"f^{\prime\prime}(2)"#), .integer(44))
        XCTAssertEqual(try engine.evaluate("f''''(2)"), .integer(24))
        let expression = try engine.parse("f''(x)")
        XCTAssertEqual(try JSONDecoder().decode(MathExpression.self, from: JSONEncoder().encode(expression)), expression)
        let function = try engine.functionDerivative("f", order: 2)
        let decoded = try JSONDecoder().decode(FunctionDerivative.self, from: JSONEncoder().encode(function))
        XCTAssertEqual(decoded, function)
        XCTAssertEqual(try engine.evaluate(decoded.expression, bindings: [decoded.parameter: .integer(2)]), .integer(44))
        XCTAssertEqual(try engine.evaluate(decoded.expression.description, bindings: [decoded.parameter: .integer(2)]), .integer(44))
    }

    func testPrimeCompositionAndLearningUseVerifiedSymbolicRules() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["x"], expression: "x^3")
        let derived = try engine.derivative("f'(x^2)", variable: "x")
        XCTAssertEqual(try engine.evaluate(derived, bindings: ["x": .integer(2)]), .integer(96))
        XCTAssertEqual(try engine.evaluate("f'([1,2,3])"), .list([.integer(3), .integer(12), .integer(27)]))
        let explanation = try engine.explainDerivative("f'(x^2)", variable: "x")
        XCTAssertEqual(try engine.evaluate(explanation.result, bindings: ["x": .integer(2)]), .integer(96))
        XCTAssertTrue(explanation.steps.contains { $0.rule == "prime-chain" && !$0.explanationChinese.isEmpty })
    }

    func testExplicitPrimedNamesAndInteriorApostrophesKeepTheirOwnDefinitions() throws {
        var engine = MathEngine()
        try engine.defineAll([
            .init(name: "h", parameters: ["x"], expression: "x^2"),
            .init(name: "h'", parameters: ["x"], expression: "x^3"),
            .init(name: "q'q", parameters: ["x"], expression: "x^2"),
            .init(name: "φ", parameters: ["θ"], expression: "θ^3")
        ])
        XCTAssertEqual(try engine.evaluate("h'(2)"), .integer(8))
        XCTAssertEqual(try engine.evaluate("h''(2)"), .integer(12))
        XCTAssertEqual(try engine.evaluate("q'q'(3)"), .integer(6))
        XCTAssertEqual(try engine.evaluate("φ′(2)"), .integer(12))
        let derivativeOfH = try engine.functionDerivative("h")
        XCTAssertEqual(try engine.evaluate(derivativeOfH.expression, bindings: [derivativeOfH.parameter: .integer(2)]), .integer(4))
    }

    func testMultivariablePrimeIsRejectedAndExplicitPartialDerivativeWorks() throws {
        var engine = MathEngine()
        try engine.define(name: "pair", parameters: ["u", "v"], expression: "u^2*v+v^3")
        XCTAssertThrowsError(try engine.evaluate("pair'(2,3)"))
        XCTAssertThrowsError(try engine.evaluate("pair'(2)"))
        XCTAssertEqual(try engine.evaluate(engine.derivative("pair(x,y)", variable: "x"), bindings: ["x": .integer(2), "y": .integer(3)]), .integer(12))
        try engine.define(name: "f", parameters: ["x"], expression: "x^10")
        let tenth = try engine.functionDerivative("f", order: 10)
        XCTAssertEqual(try engine.evaluate(tenth.expression, bindings: [tenth.parameter: .integer(0)]), .integer(3_628_800))
        XCTAssertThrowsError(try engine.functionDerivative("f", order: 0))
        XCTAssertThrowsError(try engine.evaluate("f'''''''''''(1)"))
    }

    func testOriginalDomainsAndKnownNondifferentiablePointsArePreserved() throws {
        var engine = MathEngine()
        try engine.defineAll([
            .init(name: "ratio", parameters: ["x"], expression: "x/x"),
            .init(name: "corner", parameters: ["x"], expression: "abs(x)"),
            .init(name: "piece", parameters: ["x"], expression: "{x<=0:x^2,x^2}"),
            .init(name: "steps", parameters: ["x"], expression: "floor(ceil(x)+1/4)")
        ])
        XCTAssertEqual(try engine.evaluate("ratio'(2)"), .integer(0))
        XCTAssertEqual(try engine.evaluate("corner'(-2)"), .integer(-1))
        XCTAssertEqual(try engine.evaluate("floor'(1/4)"), .integer(0))
        XCTAssertEqual(try engine.evaluate("round'(1)"), .integer(0))
        XCTAssertEqual(try engine.evaluate("trunc'(0)"), .integer(0))
        XCTAssertEqual(try engine.evaluate("trunc''(0)"), .integer(0))
        for source in ["ratio'(0)", "ratio''(0)", "corner'(0)", "corner''(0)", "floor'(0)", "ceil'(-2)", "round'(1/2)", "round'(-1/2)", "sign'(0)", "piece'(0)", "steps'(0)", "onDomain(1/0,0)"] {
            XCTAssertThrowsError(try engine.evaluate(source), source)
        }
        let explanation = try engine.explainDerivative("floor(x)")
        XCTAssertTrue(explanation.steps.contains { $0.rule == "piecewise-constant" })
    }

    func testNativeOverridesNeverBorrowBuiltinDerivativesOrHighPrecision() throws {
        var engine = MathEngine()
        try engine.define(name: "sin", parameters: ["x"], expression: "x^2")
        engine.registerFunction(name: "sin") { values in
            try BuiltinFunctions.arity("sin", values, 1...1)
            return try arithmetic("+", values[0], .integer(1))
        }
        XCTAssertEqual(try engine.evaluate("sin(2)"), .integer(3))
        XCTAssertThrowsError(try engine.derivative("sin(x)"))
        XCTAssertThrowsError(try engine.evaluate("sin'(2)"))
        XCTAssertThrowsError(try engine.highPrecision("sin(2)", digits: 30))
        XCTAssertThrowsError(try engine.highPrecision("sin'(2)", digits: 30))
        XCTAssertEqual(try engine.evaluateReal("builtin(sin,2)"), sin(2), accuracy: 1e-14)
        let cosineDerivative = try engine.derivative("cos(x)")
        XCTAssertEqual(try engine.evaluateReal(cosineDerivative, variables: ["x": 2]), -sin(2), accuracy: 1e-14)
        XCTAssertEqual(try engine.highPrecision("builtin(sin,0)", digits: 30).decimal, "0.000000000000000000000000000000")
        XCTAssertEqual(try engine.evaluate(engine.simplify("sin(0)")), .integer(1))
    }

    func testGeneratedRulesRetainStandardFunctionsAndPiUnderUserOverrides() throws {
        var engine = MathEngine()
        try engine.define(name: "cos", parameters: ["x"], expression: "x^2")
        XCTAssertEqual(try engine.evaluate("cos(2)"), .integer(4))
        XCTAssertEqual(try engine.evaluateReal("sin'(2)"), cos(2), accuracy: 1e-14)
        XCTAssertEqual(try engine.highPrecision("sin'(0)", digits: 30).decimal, "1.000000000000000000000000000000")
        let expression = try engine.derivative("sin(x)")
        XCTAssertTrue(expression.description.contains("builtin"))
        XCTAssertEqual(expression.symbols, Set(["x"]))
        let changed = engine.substitute(expression, bindings: ["cos": .number(100), "x": .number(2)])
        XCTAssertEqual(try engine.evaluate(changed).requireReal(), cos(2), accuracy: 1e-14)
        var degrees = MathEngine(angleMode: .degrees)
        degrees.setVariable(name: "pi", value: .integer(3))
        XCTAssertEqual(try degrees.evaluateReal("sin'(0)"), .pi / 180, accuracy: 1e-15)
        XCTAssertEqual(try degrees.highPrecision("sin'(0)", digits: 30).decimal, "0.017453292519943295769236907685")
    }

    func testHighPrecisionPrimeAndRecursiveFunctionDiagnostics() throws {
        var engine = MathEngine()
        engine.setVariable(name: "x", value: .integer(2))
        try engine.defineAll([
            .init(name: "f", parameters: ["t"], expression: "t^3+x"),
            .init(name: "r", parameters: ["n"], expression: "{n<=0:0,r(n-1)+1}")
        ])
        XCTAssertEqual(try engine.highPrecision("f''(2)", digits: 30).decimal, "12.000000000000000000000000000000")
        XCTAssertEqual(try engine.highPrecision("f'(2)", digits: 30, definitions: ["x": "sqrt(2)"]).decimal, "12.000000000000000000000000000000")
        XCTAssertThrowsError(try engine.highPrecision("onDomain(1/0,0)", digits: 30))
        XCTAssertEqual(try engine.evaluate("r(5)"), .integer(5))
        XCTAssertThrowsError(try engine.evaluate("r'(5)")) { XCTAssertEqual(($0 as? MathError)?.code, "unsupported_operation") }
        XCTAssertThrowsError(try engine.derivative("r(x)")) { XCTAssertEqual(($0 as? MathError)?.code, "unsupported_operation") }
    }
}
