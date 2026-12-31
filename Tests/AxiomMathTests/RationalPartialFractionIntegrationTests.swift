import Foundation
import XCTest
@testable import AxiomMath

final class RationalPartialFractionIntegrationTests: XCTestCase {
    private let tolerance = 2e-11

    private func verify(_ source: String, variable: String = "x", engine: MathEngine = MathEngine(),
                        points: [Double], components: [ClosedRange<Double>],
                        original: (Double) -> Double, primitive reference: (Double) -> Double) throws {
        let primitive = try engine.integrateSymbolically(source, variable: variable)
        let derivative = try engine.derivative(primitive, variable: variable)
        for point in points {
            XCTAssertEqual(try engine.evaluateReal(derivative, variables: [variable: point]),
                           original(point), accuracy: tolerance, "\(source) at \(point)")
        }
        for component in components {
            let actual = try engine.evaluateReal(primitive, variables: [variable: component.upperBound])
                - engine.evaluateReal(primitive, variables: [variable: component.lowerBound])
            XCTAssertEqual(actual, reference(component.upperBound) - reference(component.lowerBound),
                           accuracy: tolerance, "\(source) on \(component)")
        }
        // Check text returned to a client, not only the in-memory expression.
        XCTAssertEqual(try engine.evaluateReal(primitive.description, variables: [variable: points[0]]),
                       try engine.evaluateReal(primitive, variables: [variable: points[0]]), accuracy: tolerance)
    }

    func testDistinctLinearFactorsOnEveryOriginalConnectedComponent() throws {
        try verify("1/(x^3-x)", points: [-3, -2, -0.75, -0.25, 0.25, 0.75, 2, 3],
                   components: [-3 ... -2, -0.75 ... -0.25, 0.25 ... 0.75, 2 ... 3],
                   original: { 1 / ($0 * $0 * $0 - $0) },
                   primitive: { Foundation.log(abs($0 * $0 - 1)) / 2 - Foundation.log(abs($0)) })
    }

    func testRepeatedLinearFactorsAndNonmonicContent() throws {
        try verify("1/(x^2*(x+1))", points: [-3, -2, -0.75, -0.25, 1, 2],
                   components: [-3 ... -2, -0.75 ... -0.25, 1 ... 2],
                   original: { 1 / ($0 * $0 * ($0 + 1)) },
                   primitive: { -Foundation.log(abs($0)) - 1 / $0 + Foundation.log(abs($0 + 1)) })
        try verify("1/(x*(x-1)^3)", points: [-2, -1, 0.25, 0.75, 2, 3],
                   components: [-2 ... -1, 0.25 ... 0.75, 2 ... 3],
                   original: { 1 / ($0 * Foundation.pow($0 - 1, 3)) },
                   primitive: { -Foundation.log(abs($0)) + Foundation.log(abs($0 - 1))
                       + 1 / ($0 - 1) - 1 / (2 * ($0 - 1) * ($0 - 1)) })
        try verify("(7*x+11)/((2*x+1)*(x^2+1))", points: [-2, -1, 0, 1, 2],
                   components: [-2 ... -1, 0 ... 2],
                   original: { (7 * $0 + 11) / ((2 * $0 + 1) * ($0 * $0 + 1)) },
                   primitive: { 3 * Foundation.log(abs(2 * $0 + 1))
                       - 1.5 * Foundation.log($0 * $0 + 1) + 5 * Foundation.atan($0) })
    }

    func testQuadraticFactorsAndRepeatedQuadraticsHaveIndependentIncrements() throws {
        let samples: [(String, (Double) -> Double, (Double) -> Double)] = [
            ("1/(x^3+x)", { 1 / ($0 * $0 * $0 + $0) },
             { Foundation.log(abs($0)) - Foundation.log($0 * $0 + 1) / 2 }),
            ("1/((x^2+1)*(x^2+4))", { 1 / (($0 * $0 + 1) * ($0 * $0 + 4)) },
             { Foundation.atan($0) / 3 - Foundation.atan($0 / 2) / 6 }),
            ("1/(x^2+1)^2", { 1 / Foundation.pow($0 * $0 + 1, 2) },
             { $0 / (2 * ($0 * $0 + 1)) + Foundation.atan($0) / 2 }),
            ("(2*x+3)/(x^2+1)^2", { (2 * $0 + 3) / Foundation.pow($0 * $0 + 1, 2) },
             { -1 / ($0 * $0 + 1) + 3 * $0 / (2 * ($0 * $0 + 1)) + 1.5 * Foundation.atan($0) }),
            ("1/(x^2+1)^3", { 1 / Foundation.pow($0 * $0 + 1, 3) },
             { $0 / (4 * Foundation.pow($0 * $0 + 1, 2))
                 + 3 * $0 / (8 * ($0 * $0 + 1)) + 3 * Foundation.atan($0) / 8 }),
            ("1/(x^4-1)", { 1 / (Foundation.pow($0, 4) - 1) },
             { Foundation.log(abs(($0 - 1) / ($0 + 1))) / 4 - Foundation.atan($0) / 2 })
        ]
        for (source, original, reference) in samples {
            try verify(source, points: [-3, -2, 2, 3], components: [-3 ... -2, 2 ... 3],
                       original: original, primitive: reference)
        }
    }

    func testPolynomialPartAndCancelledHolesRetainOriginalDomains() throws {
        try verify("(x^4+1)/(x^3-x)", points: [-3, -2, 0.25, 0.75, 2, 3],
                   components: [-3 ... -2, 0.25 ... 0.75, 2 ... 3],
                   original: { (Foundation.pow($0, 4) + 1) / ($0 * $0 * $0 - $0) },
                   primitive: { $0 * $0 / 2 - Foundation.log(abs($0)) + Foundation.log(abs($0 * $0 - 1)) })
        let engine = MathEngine()
        for source in ["((x-2)/(x-2))/(x^3-x)", "0/((x-2)*(x^3-x))"] {
            let primitive = try engine.integrateSymbolically(source)
            let derivative = try engine.derivative(primitive)
            for excluded in [-1.0, 0, 1, 2] {
                XCTAssertThrowsError(try engine.evaluate(primitive, variables: ["x": excluded]))
                XCTAssertThrowsError(try engine.evaluate(derivative, variables: ["x": excluded]))
            }
        }
    }

    func testAuxiliaryNamesAndDegreeModeDoNotCaptureGeneratedBuiltins() throws {
        var engine = MathEngine(angleMode: .degrees)
        engine.setVariable(name: "pi", value: .integer(3))
        try engine.defineAll([
            .init(name: "ln", parameters: ["t"], expression: "100*t"),
            .init(name: "abs", parameters: ["t"], expression: "-t"),
            .init(name: "atan", parameters: ["t"], expression: "-t"),
            .init(name: "sqrt", parameters: ["t"], expression: "3")
        ])
        try verify("(7*x+11)/((2*x+1)*(x^2+1))", engine: engine,
                   points: [-2, -1, 0, 1, 2], components: [-2 ... -1, 0 ... 2],
                   original: { (7 * $0 + 11) / ((2 * $0 + 1) * ($0 * $0 + 1)) },
                   primitive: { 3 * Foundation.log(abs(2 * $0 + 1))
                       - 1.5 * Foundation.log($0 * $0 + 1) + 5 * Foundation.atan($0) })
    }

    func testUserDefinitionAndAlternateVariablePreserveActualIntegrand() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["u"], expression: "1/(u^3-u)")
        try verify("f(t)", variable: "t", engine: engine,
                   points: [-3, -2, 0.25, 0.75, 2, 3], components: [-3 ... -2, 0.25 ... 0.75, 2 ... 3],
                   original: { 1 / ($0 * $0 * $0 - $0) },
                   primitive: { Foundation.log(abs($0 * $0 - 1)) / 2 - Foundation.log(abs($0)) })
        let primitive = try engine.integrateSymbolically("f(t)", variable: "t")
        XCTAssertThrowsError(try engine.evaluate(primitive, variables: ["t": 1]))
    }

    func testExistingLargeCoefficientSubstitutionIsNotRestrictedByNewFactoringBudget() throws {
        let engine = MathEngine(), coefficient = try BigInteger(2).power(5000)
        let source = "(3*\(coefficient)*x^2)/(\(coefficient)*x^3+1)"
        let primitive = try engine.integrateSymbolically(source)
        let derivative = try engine.derivative(primitive)
        let expected = try Rational(BigInteger(3) * coefficient, coefficient + BigInteger(1))
        XCTAssertEqual(try engine.evaluate(derivative, bindings: ["x": .integer(1)]), .exact(expected))
        XCTAssertTrue(primitive.description.contains("builtin(ln"))
        XCTAssertThrowsError(try engine.integrateSymbolically("1/(x^4+x+1)")) { error in
            XCTAssertEqual((error as? MathError)?.code, "unsupported_operation")
        }
    }

    func testNewPartialFractionNativeResourceLimitIsNotSilentlyDiscarded() throws {
        let coefficient = try BigInteger(2).power(5000)
        XCTAssertThrowsError(try MathEngine().integrateSymbolically("1/(\(coefficient)*x^3+x)")) { error in
            guard case MathError.resourceLimit = error else {
                return XCTFail("Expected the unchanged native factor coefficient limit, got \(error)")
            }
        }
    }

    func testCancellationRemainsCancellation() async throws {
        let task = Task { () throws -> MathExpression in
            withUnsafeCurrentTask { $0?.cancel() }
            return try MathEngine().integrateSymbolically("1/(x^3-x)")
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled integration returned a primitive")
        } catch is CancellationError {
            // The existing operation cancellation contract remains in force.
        }
    }
}
