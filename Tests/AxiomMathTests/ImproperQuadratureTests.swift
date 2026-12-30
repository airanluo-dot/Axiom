import Foundation
import XCTest
@testable import AxiomMath

final class ImproperQuadratureTests: XCTestCase {
    func testIntegrableEndpointSingularitiesMatchAnalyticValues() throws {
        let engine = MathEngine()
        let left = try engine.integrateImproperly("1/sqrt(x)", lower: .finite(0), upper: .finite(1))
        XCTAssertTrue(left.converged, left.components.map(\.diagnostics).description)
        XCTAssertEqual(try XCTUnwrap(left.value), 2, accuracy: 1e-10)
        XCTAssertFalse(left.isProven)
        XCTAssertGreaterThan(left.components.first?.refinements.count ?? 0, 1)
        let right = try engine.integrateImproperly("1/sqrt(1-x)", lower: .finite(0), upper: .finite(1))
        XCTAssertTrue(right.converged, right.components.map(\.diagnostics).description)
        XCTAssertEqual(try XCTUnwrap(right.value), 2, accuracy: 1e-9)
        let logarithm = try engine.integrateImproperly("ln(x)", lower: .finite(0), upper: .finite(1))
        XCTAssertTrue(logarithm.converged, logarithm.components.map(\.diagnostics).description)
        XCTAssertEqual(try XCTUnwrap(logarithm.value), -1, accuracy: 2e-9)
        XCTAssertNoThrow(try JSONEncoder().encode(left))
    }

    func testInfiniteBoundsAndOrientationUseIndependentTailComponents() throws {
        let engine = MathEngine()
        let exponential = try engine.integrateImproperly("exp(-x)", lower: .finite(0), upper: .positiveInfinity)
        XCTAssertTrue(exponential.converged, exponential.components.map(\.diagnostics).description)
        XCTAssertEqual(try XCTUnwrap(exponential.value), 1, accuracy: 1e-9)
        let gaussian = try engine.integrateImproperly("exp(-x^2)", lower: .negativeInfinity, upper: .positiveInfinity)
        XCTAssertTrue(gaussian.converged, gaussian.components.map(\.diagnostics).description)
        XCTAssertEqual(try XCTUnwrap(gaussian.value), sqrt(Double.pi), accuracy: 2e-9)
        let reversed = try engine.integrateImproperly("1/(1+x^2)", lower: .positiveInfinity, upper: .negativeInfinity)
        XCTAssertTrue(reversed.converged, reversed.components.map(\.diagnostics).description)
        XCTAssertEqual(try XCTUnwrap(reversed.value), -Double.pi, accuracy: 2e-9)
        XCTAssertGreaterThanOrEqual(reversed.components.count, 2)
        XCTAssertEqual(reversed.evaluations, reversed.components.reduce(0) { $0 + $1.evaluations })
    }

    func testInteriorBreakpointPreservesBothIntegrableSides() throws {
        let result = try MathEngine().integrateImproperly("1/sqrt(abs(x))", lower: .finite(-1), upper: .finite(1), breakpoints: [0])
        XCTAssertTrue(result.converged, result.components.map(\.diagnostics).description)
        XCTAssertEqual(try XCTUnwrap(result.value), 4, accuracy: 1e-9)
        XCTAssertEqual(result.components.count, 2)
        XCTAssertEqual(result.components[0].upper, .finite(0))
        XCTAssertEqual(result.components[1].lower, .finite(0))
    }

    func testDivergentPartsCannotCancelIntoAReportedPrincipalValue() throws {
        let engine = MathEngine(), options = ImproperIntegralOptions(maximumRefinements: 8)
        let endpoint = try engine.integrateImproperly("1/x", lower: .finite(0), upper: .finite(1), options: options)
        XCTAssertFalse(endpoint.converged); XCTAssertNil(endpoint.value)
        XCTAssertEqual(endpoint.status, .maximumRefinements)
        XCTAssertGreaterThan(endpoint.components[0].refinements.last?.partialValue ?? 0, 5)
        let opposite = try engine.integrateImproperly("1/x", lower: .finite(-1), upper: .finite(1), breakpoints: [0], options: options)
        XCTAssertFalse(opposite.converged); XCTAssertNil(opposite.value)
        XCTAssertEqual(opposite.components.count, 2)
        XCTAssertTrue(opposite.components.allSatisfy { !$0.converged })
        let unmarked = try engine.integrateImproperly("1/x", lower: .finite(-1), upper: .finite(1), options: options)
        XCTAssertFalse(unmarked.converged); XCTAssertEqual(unmarked.status, .undefinedIntegrand)
        XCTAssertNoThrow(try JSONEncoder().encode(opposite))
    }

    func testBudgetAndUnrepresentableEndpointAreHonestStoppingConditions() throws {
        var calls = 0
        let limited = try ImproperQuadrature.integrate(lower: .finite(0), upper: .positiveInfinity,
            options: .init(maximumEvaluations: 19)) { x in calls += 1; return exp(-x) }
        XCTAssertFalse(limited.converged); XCTAssertNil(limited.value)
        XCTAssertEqual(limited.status, .evaluationBudgetExhausted)
        XCTAssertEqual(calls, 19); XCTAssertEqual(limited.evaluations, calls)
        XCTAssertEqual(limited.components.reduce(0) { $0 + $1.evaluations }, calls)
        let rounded = try MathEngine().integrateImproperly("1/sqrt(1-x)", lower: .finite(0), upper: .finite(1),
            options: .init(absoluteTolerance: 1e-14, relativeTolerance: 0, useExtrapolation: false))
        XCTAssertFalse(rounded.converged); XCTAssertNil(rounded.value)
        XCTAssertTrue([ImproperIntegralStatus.roundoffLimited, .unresolved].contains(rounded.status))
    }

    func testRegularFinitePathAndUserFunctionsShareExistingEvaluator() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["t"], expression: "1/sqrt(t)")
        let user = try engine.integrateImproperly("f(x)", lower: .finite(0), upper: .finite(1))
        XCTAssertTrue(user.converged); XCTAssertEqual(try XCTUnwrap(user.value), 2, accuracy: 1e-10)
        let ordinary = try engine.integrateImproperly("x^3", lower: .finite(0), upper: .finite(2))
        XCTAssertTrue(ordinary.converged); XCTAssertEqual(try XCTUnwrap(ordinary.value), 4, accuracy: 1e-13)
        XCTAssertEqual(ordinary.components.first?.refinements.count, 1)
        XCTAssertThrowsError(try engine.integrateImproperly("x", lower: .finite(0), upper: .finite(1), breakpoints: [1]))
        XCTAssertThrowsError(try engine.integrateImproperly("x", lower: .positiveInfinity, upper: .positiveInfinity))
    }
}

@MainActor final class ImproperQuadratureCancellationTests: XCTestCase {
    func testCancellationInsideTransformedFiniteQuadratureIsNotAConvergenceFailure() async throws {
        let task = Task.detached { () throws -> Int in
            var count = 0
            do {
                _ = try ImproperQuadrature.integrate(lower: .finite(0), upper: .finite(1)) { x in
                    count += 1
                    if count == 40 { withUnsafeCurrentTask { $0?.cancel() } }
                    if x == 0 { throw MathError.divisionByZero }
                    return 1 / sqrt(x)
                }
                return -1
            } catch is CancellationError { return count }
        }
        let count = try await task.value
        XCTAssertEqual(count, 40)
    }
}
