import XCTest
@testable import AxiomMath

final class NativePolynomialFactorTests: XCTestCase {
    private func blocks(_ expression: MathExpression, engine: MathEngine, variable: String = "x") throws
        -> (content: Rational, factors: [String: Int]) {
        var content: Rational = 1
        var factors: [String: Int] = [:]
        func visit(_ expression: MathExpression, multiplicity: Int = 1) throws {
            switch expression {
            case .binary("*", let left, let right):
                try visit(left, multiplicity: multiplicity)
                try visit(right, multiplicity: multiplicity)
            case .unary("-", let child):
                if multiplicity % 2 == 1 { content = -content }
                try visit(child, multiplicity: multiplicity)
            case .binary("^", let base, .number(let exponent)):
                guard exponent.isInteger, let power = exponent.numerator.int64Value, (1...64).contains(power) else {
                    throw MathError.unsupported("Unexpected exponent in factor test output")
                }
                try visit(base, multiplicity: multiplicity * Int(power))
            case .piecewise(let branches, let otherwise):
                guard branches.count == 1, otherwise == nil else { throw MathError.unsupported("Unexpected factor domain output") }
                try visit(branches[0].value, multiplicity: multiplicity)
            default:
                guard let polynomial = try engine.polynomial(expression, variable: variable) else {
                    throw MathError.unsupported("Nonpolynomial factor test output")
                }
                if polynomial.degree == 0 {
                    for _ in 0..<multiplicity { content = content * polynomial.coefficients[0] }
                } else {
                    let key = polynomial.coefficients.map(\.description).joined(separator: ";")
                    factors[key, default: 0] += multiplicity
                }
            }
        }
        try visit(expression)
        return (content, factors)
    }

    func testRuntimeFactorBackendAndOriginalQuadraticGaps() throws {
        let backend = NativeMathBackendInfo.current
        XCTAssertEqual(backend.polynomialLibrary, "SymEngine")
        XCTAssertEqual(backend.polynomialVersion, "0.16.1")
        XCTAssertEqual(backend.polynomialFactorLibrary, "FLINT")
        XCTAssertEqual(backend.polynomialFactorVersion, "3.6.0")
        let engine = MathEngine()
        let cases: [(String, [String: Int])] = [
            ("x^4+4", ["2;-2;1": 1, "2;2;1": 1]),
            ("x^4+5*x^2+4", ["1;0;1": 1, "4;0;1": 1]),
            ("1000001*x^3+2*x^2+1000001*x+2", ["2;1000001": 1, "1;0;1": 1]),
            ("x^3+x+1", ["1;1;0;1": 1]),
            ("x^2-2", ["-2;0;1": 1])
        ]
        for (source, expected) in cases {
            let factored = try engine.factor(source)
            let actual = try blocks(factored, engine: engine)
            XCTAssertEqual(actual.content, 1, source)
            XCTAssertEqual(actual.factors, expected, source)
            let original = try XCTUnwrap(engine.polynomial(engine.parse(source), variable: "x"))
            let product = try XCTUnwrap(engine.polynomial(factored, variable: "x"))
            XCTAssertEqual(product.coefficients, original.coefficients, source)
        }
    }

    func testRationalContentRepeatedFactorsAndExactCoefficientRange() throws {
        let engine = MathEngine()
        let repeated = try blocks(engine.factor("(-3/10)*(2*x+1)^3*(x^2+x+1)^2"), engine: engine)
        XCTAssertEqual(repeated.content, try Rational(-3, 10))
        XCTAssertEqual(repeated.factors, ["1;2": 3, "1;1;1": 2])
        let rational = try blocks(engine.factor("x^2/6+5*x/12-1/4"), engine: engine)
        XCTAssertEqual(rational.content, try Rational(1, 12))
        XCTAssertEqual(rational.factors, ["-1;2": 1, "3;1": 1])
        let degree64 = try blocks(engine.factor("(x^2+1)^32"), engine: engine)
        XCTAssertEqual(degree64.content, 1)
        XCTAssertEqual(degree64.factors, ["1;0;1": 32])
        let large = "100000000000000000000000000000000000000000000000007"
        let exact = try blocks(engine.factor("x^3+\(large)*x^2+x+\(large)"), engine: engine)
        XCTAssertEqual(exact.content, 1)
        XCTAssertEqual(exact.factors, [large + ";1": 1, "1;0;1": 1])
        let overBudget = try BigInteger(2).power(5000).description
        XCTAssertThrowsError(try engine.factor("\(overBudget)*x+1")) { error in
            guard let mathematical = error as? MathError, case .resourceLimit = mathematical else {
                return XCTFail("Expected the documented factor coefficient budget, got \(error)")
            }
        }
    }

    func testSelectedVariableCanonicalNamesAndBindingsRemainInAxiom() throws {
        var engine = MathEngine()
        engine.setVariable(name: "theta", value: .integer(17))
        engine.constants["a"] = .exact(try Rational(3, 2))
        let result = try engine.factor("a*θ^4+4*a", variable: "θ")
        XCTAssertEqual(result.symbols, Set(["theta"]))
        let actual = try blocks(result, engine: engine, variable: "theta")
        XCTAssertEqual(actual.content, try Rational(3, 2))
        XCTAssertEqual(actual.factors, ["2;-2;1": 1, "2;2;1": 1])
        XCTAssertEqual(try engine.evaluateReal(result, variables: ["θ": 2]), 30)
        XCTAssertThrowsError(try engine.factor("x^2+a", variable: "t"))
        try engine.define(name: "f", parameters: ["x"], expression: "x^2+1")
        XCTAssertThrowsError(try engine.factor("f(x)"))
        engine.constants["a"] = .real(1.5)
        XCTAssertThrowsError(try engine.factor("a*x^2+1"))
    }

    func testFactorExplanationKeepsTheLimitsOfItsDisplayedStepsHonest() throws {
        let engine = MathEngine()
        let derivation = try engine.explainAlgebra("x^4+4", operation: "factor")
        XCTAssertEqual(try blocks(derivation.result, engine: engine).factors, ["2;-2;1": 1, "2;2;1": 1])
        XCTAssertTrue(derivation.steps.isEmpty)
        XCTAssertTrue(derivation.domainNotes.contains { $0.contains("native exact polynomial backend") && $0.contains("not included") })
    }

    func testOriginalDomainHolesAndConstantInputArePreserved() throws {
        let engine = MathEngine()
        let excluded = try engine.factor("(x^4+4)*(x-1)^0")
        XCTAssertThrowsError(try engine.evaluate(excluded, variables: ["x": 1]))
        XCTAssertEqual(try engine.evaluateReal(excluded, variables: ["x": 2]), 20)
        XCTAssertEqual(try blocks(excluded, engine: engine).factors, ["2;-2;1": 1, "2;2;1": 1])
        let nestedDivision = try engine.factor("((x^4+5*x^2+4)/2)/(1/x)")
        XCTAssertThrowsError(try engine.evaluate(nestedDivision, variables: ["x": 0]))
        XCTAssertEqual(try engine.evaluateReal(nestedDivision, variables: ["x": 2]), 40)
        let nestedBlocks = try blocks(nestedDivision, engine: engine)
        XCTAssertEqual(nestedBlocks.content, try Rational(1, 2))
        XCTAssertEqual(nestedBlocks.factors, ["0;1": 1, "1;0;1": 1, "4;0;1": 1])
        for source in ["0", "-7/11", "(1/(1/x))^0"] {
            XCTAssertEqual(try engine.factor(source), try engine.parse(source))
        }
        let constantWithHole = try engine.factor("(1/(1/x))^0")
        XCTAssertThrowsError(try engine.evaluate(constantWithHole, variables: ["x": 0]))
        XCTAssertEqual(try engine.evaluateReal(constantWithHole, variables: ["x": 2]), 1)
        XCTAssertThrowsError(try engine.factor("(x-x)^0"))
        XCTAssertThrowsError(try engine.factor("1/(x-x)"))
    }
}
