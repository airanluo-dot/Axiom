import Foundation
import XCTest
@testable import AxiomMath

final class NumericalLimitsTests: XCTestCase {
    func testExtendedEndpointsRoundtripWithoutNonfiniteJSONNumbers() throws {
        let endpoints: [CalculusEndpoint] = [.finite(-2.5), .negativeInfinity, .positiveInfinity]
        let data = try JSONEncoder().encode(endpoints)
        XCTAssertEqual(try JSONDecoder().decode([CalculusEndpoint].self, from: data), endpoints)
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertEqual(rows[0]["value"] as? Double, -2.5)
        XCTAssertNil(rows[1]["value"]); XCTAssertNil(rows[2]["value"])
        XCTAssertThrowsError(try JSONEncoder().encode(CalculusEndpoint.finite(.infinity)))
        XCTAssertThrowsError(try JSONDecoder().decode(CalculusEndpoint.self, from: Data(#"{"kind":"positiveInfinity","value":3}"#.utf8)))
    }

    func testRationalRemovableSingularitiesUseExactOrdersInsteadOfUndefinedPointEvaluation() throws {
        let engine = MathEngine()
        let removable = try engine.analyzeLimit("(x^2-1)/(x-1)", approaching: .finite(1))
        XCTAssertEqual(removable.classification, .finite)
        XCTAssertEqual(removable.exactValue, "2"); XCTAssertEqual(removable.value, 2)
        XCTAssertTrue(removable.isProven); XCTAssertEqual(removable.evaluations, 0)
        XCTAssertThrowsError(try engine.evaluateReal("(x^2-1)/(x-1)", variables: ["x": 1]))
        let repeated = try engine.analyzeLimit("(x-1)^7/(x-1)^5", approaching: .finite(1))
        XCTAssertEqual(repeated.exactValue, "0"); XCTAssertTrue(repeated.isProven)
        let invalid = try engine.analyzeLimit("x/0", approaching: .finite(0))
        XCTAssertEqual(invalid.classification, .doesNotExist); XCTAssertFalse(invalid.converged)
        XCTAssertTrue(invalid.isProven); XCTAssertNil(invalid.value)
        for source in ["1/(1/0)", "(1/0)^(-1)", "(1/(x-x))^(-1)", "(x/(x-x))^(-1)", "0^(-1)"] {
            let undefined = try engine.analyzeLimit(source, approaching: .finite(0))
            XCTAssertEqual(undefined.classification, .doesNotExist, source)
            XCTAssertTrue(undefined.isProven, source); XCTAssertNil(undefined.value, source)
            XCTAssertThrowsError(try engine.evaluateReal(source, variables: ["x": 2]), source)
        }
    }

    func testPoleSignsAndInfiniteEndpointsHaveExplicitAlgebraicClassifications() throws {
        let engine = MathEngine()
        let pole = try engine.analyzeLimit("1/x", approaching: .finite(0))
        XCTAssertEqual(pole.classification, .doesNotExist)
        XCTAssertEqual(pole.left?.classification, .negativeInfinity)
        XCTAssertEqual(pole.right?.classification, .positiveInfinity)
        XCTAssertTrue(pole.isProven); XCTAssertNil(pole.value)
        let evenPole = try engine.analyzeLimit("1/x^2", approaching: .finite(0))
        XCTAssertEqual(evenPole.classification, .positiveInfinity); XCTAssertTrue(evenPole.converged)
        let negativeOdd = try engine.analyzeLimit("-1/(x-2)^3", approaching: .finite(2), side: .left)
        XCTAssertEqual(negativeOdd.classification, .positiveInfinity)
        let ratio = try engine.analyzeLimit("(3*x^2+1)/(2*x^2-5)", approaching: .positiveInfinity)
        XCTAssertEqual(ratio.exactValue, "3/2"); XCTAssertEqual(ratio.value, 1.5)
        let polynomial = try engine.analyzeLimit("x^3", approaching: .negativeInfinity)
        XCTAssertEqual(polynomial.classification, .negativeInfinity)
        XCTAssertNoThrow(try JSONEncoder().encode(pole))
        XCTAssertNoThrow(try JSONEncoder().encode(polynomial))
    }

    func testExactFiniteLimitOutsideBinary64KeepsExactValue() throws {
        let result = try MathEngine().analyzeLimit("1e400+x", approaching: .finite(0))
        XCTAssertEqual(result.classification, .finite); XCTAssertTrue(result.isProven)
        XCTAssertNil(result.value)
        XCTAssertEqual(result.exactValue, "1" + String(repeating: "0", count: 400))
        XCTAssertNoThrow(try JSONEncoder().encode(result))
    }

    func testNumericalAnalyticLimitRetainsSamplesAndActualFunctionOverrides() throws {
        var engine = MathEngine()
        let sinc = try engine.analyzeLimit("sin(x)/x", approaching: .finite(0))
        XCTAssertEqual(sinc.classification, .finite); XCTAssertFalse(sinc.isProven)
        XCTAssertEqual(try XCTUnwrap(sinc.value), 1, accuracy: 1e-8)
        XCTAssertGreaterThan(sinc.evaluations, 0)
        XCTAssertEqual(sinc.evaluations, (sinc.left?.samples.count ?? 0) + (sinc.right?.samples.count ?? 0))
        engine.registerFunction(name: "sin") { values in
            let x = try values[0].requireReal(); return .real(x * x)
        }
        let overridden = try engine.analyzeLimit("sin(x)/x", approaching: .finite(0))
        XCTAssertEqual(try XCTUnwrap(overridden.value), 0, accuracy: 1e-12)
        XCTAssertFalse(overridden.isProven)
    }

    func testDisagreementOscillationAndMissingDomainRemainDistinctEvidence() throws {
        let jump = try NumericalLimits.analyze(approaching: .finite(0)) { $0 < 0 ? -1 : 1 }
        XCTAssertEqual(jump.classification, .doesNotExist); XCTAssertFalse(jump.isProven)
        let oscillation = try NumericalLimits.analyze(approaching: .finite(0), options: .init(maximumIterations: 30)) { sin(1 / $0) }
        XCTAssertEqual(oscillation.classification, .undetermined); XCTAssertFalse(oscillation.converged)
        let missing = try NumericalLimits.analyze(approaching: .finite(0), options: .init(maximumIterations: 16)) { x in
            guard x > 0 else { throw MathError.domain("No real values on this side") }; return 1
        }
        XCTAssertEqual(missing.classification, .undetermined)
        XCTAssertTrue(missing.left?.samples.allSatisfy { $0.value == nil } ?? false)
        XCTAssertEqual(missing.right?.classification, .finite)
        XCTAssertNoThrow(try JSONEncoder().encode(missing))
    }

    func testGrowthIsUnprovedAndBudgetCountsActualCallbacks() throws {
        let growth = try NumericalLimits.analyze(approaching: .positiveInfinity) { $0 * $0 }
        XCTAssertEqual(growth.classification, .positiveInfinity); XCTAssertFalse(growth.isProven)
        XCTAssertNil(growth.value)
        var calls = 0
        let limited = try NumericalLimits.analyze(approaching: .finite(0), options: .init(maximumEvaluations: 17)) { x in calls += 1; return sin(1 / x) }
        XCTAssertEqual(calls, 17); XCTAssertEqual(limited.evaluations, calls)
        XCTAssertEqual(limited.classification, .undetermined)
        XCTAssertEqual(limited.left?.stopReason, "evaluationBudgetExhausted")
        XCTAssertNoThrow(try JSONEncoder().encode(growth))
    }
}

@MainActor final class NumericalLimitCancellationTests: XCTestCase {
    func testCancellationDuringApproachSamplingPropagates() async throws {
        let task = Task.detached { () throws -> Int in
            var count = 0
            do {
                _ = try NumericalLimits.analyze(approaching: .finite(0)) { x in
                    count += 1
                    if count == 10 { withUnsafeCurrentTask { $0?.cancel() } }
                    return sin(1 / x)
                }
                return -1
            } catch is CancellationError { return count }
        }
        let count = try await task.value
        XCTAssertEqual(count, 10)
    }
}
