import Foundation
import XCTest
@testable import AxiomMath

final class IntegrationFunctionContextTests: XCTestCase {
    private func increment(_ engine: MathEngine, _ primitive: MathExpression, from lower: Double, to upper: Double, variable: String = "x") throws -> Double {
        try engine.evaluateReal(primitive, variables: [variable: upper]) - engine.evaluateReal(primitive, variables: [variable: lower])
    }

    func testUserFunctionNamedLikeBuiltinIntegratesItsActualPolynomial() throws {
        var engine = MathEngine()
        try engine.define(name: "sin", parameters: ["t"], expression: "t^2")
        let primitive = try engine.integrateSymbolically("sin(x)")
        XCTAssertEqual(try engine.evaluate(primitive, bindings: ["x": .integer(2)]), .exact(try Rational(8, 3)))
        XCTAssertEqual(try increment(engine, primitive, from: 1, to: 2), 7.0 / 3, accuracy: 1e-14)
        // The value is checked against an independent polynomial integral,
        // not only by differentiating with the same symbolic rule system.
        XCTAssertEqual(try engine.evaluateReal("sin(2)"), 4)
    }

    func testPrimitiveAuxiliaryFunctionsCannotBeShadowed() throws {
        var engine = MathEngine()
        try engine.defineAll([
            .init(name: "cos", parameters: ["t"], expression: "100*t"),
            .init(name: "ln", parameters: ["t"], expression: "t^2"),
            .init(name: "abs", parameters: ["t"], expression: "-t")
        ])
        engine.registerFunction(name: "atan") { _ in .integer(0) }
        let sine = try engine.integrateSymbolically("sin(x)")
        let reciprocal = try engine.integrateSymbolically("1/x")
        let cauchy = try engine.integrateSymbolically("1/(1+x^2)")
        XCTAssertEqual(try increment(engine, sine, from: 0, to: .pi), 2, accuracy: 1e-14)
        XCTAssertEqual(try increment(engine, reciprocal, from: 1, to: 2), Foundation.log(2.0), accuracy: 1e-14)
        XCTAssertEqual(try increment(engine, cauchy, from: 0, to: 1), Double.pi / 4, accuracy: 1e-14)
        XCTAssertTrue(sine.description.contains("builtin(cos"))
        XCTAssertTrue(reciprocal.description.contains("builtin(ln"))
        XCTAssertTrue(cauchy.description.contains("builtin(atan"))
    }

    func testOpaqueNativeOverridesAreRejectedAndExplicitBuiltinStillWorks() throws {
        var engine = MathEngine()
        try engine.define(name: "sin", parameters: ["t"], expression: "t^3")
        engine.registerFunction(name: "sin") { arguments in
            let x = try arguments[0].requireReal()
            return .real(x * x)
        }
        XCTAssertEqual(try engine.evaluateReal("sin(2)"), 4)
        XCTAssertThrowsError(try engine.integrateSymbolically("sin(x)")) { error in
            XCTAssertEqual((error as? MathError)?.code, "unsupported_operation")
        }
        let standard = try engine.integrateSymbolically("builtin(sin,x)")
        XCTAssertEqual(try increment(engine, standard, from: 0, to: .pi), 2, accuracy: 1e-14)
        try engine.define(name: "f", parameters: ["t"], expression: "sin(t)+1")
        XCTAssertThrowsError(try engine.integrateSymbolically("f(x)")) { error in
            XCTAssertEqual((error as? MathError)?.code, "unsupported_operation")
        }
    }

    func testDegreeModeUsesStandardPiEvenWhenDocumentPiIsOverridden() throws {
        var engine = MathEngine(angleMode: .degrees)
        engine.setVariable(name: "pi", value: .integer(3))
        try engine.define(name: "cos", parameters: ["t"], expression: "t")
        let sine = try engine.integrateSymbolically("sin(x)")
        XCTAssertEqual(try increment(engine, sine, from: 0, to: 180), 360 / Double.pi, accuracy: 1e-11)
        let cauchy = try engine.integrateSymbolically("1/(1+x^2)")
        XCTAssertEqual(try increment(engine, cauchy, from: 0, to: 1), Double.pi / 4, accuracy: 1e-14)
        let actualConstant = try engine.integrateSymbolically("pi*x")
        XCTAssertEqual(try increment(engine, actualConstant, from: 0, to: 2), 6, accuracy: 1e-14)
    }

    func testNestedDefinitionsKeepLexicalGlobalsSeparateFromCallerParameters() throws {
        var engine = MathEngine()
        engine.setVariable(name: "t", value: .integer(100))
        try engine.defineAll([
            .init(name: "f", parameters: ["t"], expression: "g(1)+t"),
            .init(name: "g", parameters: ["u"], expression: "u+t")
        ])
        XCTAssertEqual(try engine.evaluateReal("f(2)"), 103)
        let primitive = try engine.integrateSymbolically("f(x)")
        XCTAssertEqual(try increment(engine, primitive, from: 0, to: 2), 204, accuracy: 1e-12)
        let overridden = try engine.integrateSymbolically("f(x) with t=2")
        XCTAssertEqual(try increment(engine, overridden, from: 0, to: 2), 8, accuracy: 1e-12)
    }

    func testBoundIndexDoesNotCaptureFreeGlobalOrSubstitutedArgument() throws {
        var engine = MathEngine()
        engine.setVariable(name: "k", value: .integer(100))
        try engine.defineAll([
            .init(name: "g", parameters: [], expression: "k"),
            .init(name: "h", parameters: [], expression: "sum(g()+k,k,1,2)"),
            .init(name: "f", parameters: ["t"], expression: "sum(t+k,k,1,2)")
        ])
        XCTAssertEqual(try engine.evaluateReal("h()"), 203)
        let primitive = try engine.integrateSymbolically("h()")
        XCTAssertEqual(try increment(engine, primitive, from: 0, to: 2), 406, accuracy: 1e-12)
        XCTAssertEqual(try engine.evaluateReal("f(k)", variables: ["k": 2]), 7)
        // A symbolic sum is outside the present integration rules. Expanding
        // f(k) must not accidentally bind both occurrences of k and return the
        // incorrect constant integrand 6 instead of reporting that boundary.
        XCTAssertThrowsError(try engine.integrateSymbolically("f(k)", variable: "k")) { error in
            XCTAssertEqual((error as? MathError)?.code, "unsupported_operation")
        }
    }

    func testOriginalEagerArgumentAndFunctionBodyDomainsSurviveExpansion() throws {
        var engine = MathEngine()
        try engine.defineAll([
            .init(name: "ignore", parameters: ["t"], expression: "1"),
            .init(name: "ratio", parameters: ["t"], expression: "t/t"),
            .init(name: "outer", parameters: ["t"], expression: "ratio(t-1)")
        ])
        let ignored = try engine.integrateSymbolically("ignore(1/x)")
        XCTAssertEqual(try increment(engine, ignored, from: 1, to: 2), 1, accuracy: 1e-14)
        XCTAssertThrowsError(try engine.evaluate(ignored, variables: ["x": 0]))
        let canceled = try engine.integrateSymbolically("outer(x)")
        XCTAssertThrowsError(try engine.evaluate(canceled, variables: ["x": 1]))
        XCTAssertEqual(try engine.evaluateReal(canceled, variables: ["x": 2]), 2, accuracy: 1e-14)
    }

    func testRecursiveExpansionAndSamplingOperationsAreNotGuessed() throws {
        var engine = MathEngine()
        try engine.defineAll([
            .init(name: "f", parameters: ["t"], expression: "g(t)"),
            .init(name: "g", parameters: ["u"], expression: "f(u)")
        ])
        XCTAssertThrowsError(try engine.integrateSymbolically("f(x)")) { error in
            XCTAssertEqual((error as? MathError)?.code, "unsupported_operation")
        }
        XCTAssertThrowsError(try MathEngine().integrateSymbolically("random()")) { error in
            XCTAssertEqual((error as? MathError)?.code, "unsupported_operation")
        }
    }
}
