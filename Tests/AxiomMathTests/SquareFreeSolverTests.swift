import XCTest
@testable import AxiomMath

final class SquareFreeSolverTests: XCTestCase {
    func testRepeatedIrrationalQuadraticGetsExactRootsAndAZeroSetEquivalenceStep() throws {
        let engine = MathEngine(), source = "(x^2-2)^2=0"
        let derivation = try engine.explainSolve(source, interval: -3...3)
        let result = derivation.solution
        XCTAssertEqual(result, try engine.solve(source, interval: -3...3))
        XCTAssertEqual(result.status, .finite)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.roots.count, 2)
        XCTAssertEqual(result.exactRoots.count, 2)
        for root in result.exactRoots {
            XCTAssertTrue(root.contains("builtin(sqrt,"))
            let value = try engine.evaluateReal(root)
            XCTAssertEqual(value * value, 2, accuracy: 1e-12)
        }
        let reductions = derivation.steps.filter { $0.rule == "square-free-distinct-roots" }
        XCTAssertEqual(reductions.count, 1)
        let step = try XCTUnwrap(reductions.first)
        XCTAssertTrue(step.explanationEnglish.contains("zero sets"))
        XCTAssertTrue(step.explanationChinese.contains("不是多项式恒等式"))
        XCTAssertTrue(derivation.steps.contains { $0.rule == "complete-square" })
        XCTAssertFalse(derivation.steps.contains { $0.rule == "factor-theorem-and-synthetic-division" })
        let outside = try engine.solve(source, interval: 0...1.414213562373095)
        XCTAssertEqual(outside.status, .none)
        XCTAssertTrue(outside.isComplete)
        XCTAssertTrue(outside.roots.isEmpty)
    }

    func testOriginalDomainFactorsAreRemovedBeforeRepeatedFactorReduction() throws {
        let engine = MathEngine()
        let source = "(x^2-2)^2*(x^2-3)^2/(x^2-2)=0"
        let derivation = try engine.explainSolve(source, interval: -2...2)
        let result = derivation.solution
        XCTAssertEqual(result, try engine.solve(source, interval: -2...2))
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.roots.count, 2)
        XCTAssertEqual(result.exactRoots.count, 2)
        for coordinate in result.roots { XCTAssertEqual(coordinate * coordinate, 3, accuracy: 1e-12) }
        XCTAssertEqual(result.excludedPoints.count, 2)
        for coordinate in result.excludedPoints { XCTAssertEqual(coordinate * coordinate, 2, accuracy: 1e-12) }
        let exclusion = try XCTUnwrap(derivation.steps.firstIndex { $0.rule == "divide-domain-excluded-factor" })
        let reduction = try XCTUnwrap(derivation.steps.firstIndex { $0.rule == "square-free-distinct-roots" })
        XCTAssertLessThan(exclusion, reduction)

        for excluded in ["(x^2-2)^2/(x^2-2)=0", "(x^2-2)^2*(x^2-2)^0=0"] {
            let absent = try engine.explainSolve(excluded, interval: -2...2)
            XCTAssertEqual(absent.solution.status, .none, excluded)
            XCTAssertTrue(absent.solution.isComplete, excluded)
            XCTAssertTrue(absent.solution.roots.isEmpty, excluded)
            XCTAssertFalse(absent.steps.contains { $0.rule == "square-free-distinct-roots" }, excluded)
        }
    }

    func testRepeatedCubicRetainsAnUnresolvedHigherDegreeRemainder() throws {
        let engine = MathEngine(), source = "(x^3-x-1)^2=0"
        let derivation = try engine.explainSolve(source, interval: -2...2)
        let result = derivation.solution
        XCTAssertEqual(result.status, .finite)
        XCTAssertFalse(result.isComplete)
        XCTAssertTrue(result.exactRoots.isEmpty)
        XCTAssertEqual(result.roots.count, 1)
        XCTAssertEqual(try XCTUnwrap(result.roots.first), 1.324717957244746, accuracy: 1e-8)
        XCTAssertTrue(derivation.steps.contains { $0.rule == "square-free-distinct-roots" })
        XCTAssertTrue(derivation.steps.contains { $0.rule == "unresolved-polynomial-remainder" })
        XCTAssertTrue(try XCTUnwrap(derivation.steps.last).result.contains("completeness not established"))
    }

    func testRepeatedIrrationalRootsSharingADisplayCoordinateRemainDistinct() throws {
        let engine = MathEngine(), source = "((x-1)^2-2e-40)^2=0"
        let both = try engine.solve(source, interval: 0.5...1.5)
        XCTAssertTrue(both.isComplete)
        XCTAssertEqual(both.roots, [1, 1])
        XCTAssertEqual(Set(both.exactRoots).count, 2)
        let left = try engine.solve(source, interval: 0.5...1)
        let right = try engine.solve(source, interval: 1...1.5)
        XCTAssertTrue(left.isComplete)
        XCTAssertTrue(right.isComplete)
        XCTAssertEqual(left.roots, [1])
        XCTAssertEqual(right.roots, [1])
        XCTAssertNotEqual(left.exactRoots, right.exactRoots)
        XCTAssertEqual(Set(left.exactRoots + right.exactRoots), Set(both.exactRoots))
    }

    func testRepeatedFactorReductionDoesNotSwallowEvaluationBudgets() throws {
        let limited = MathEngine(options: .init(maximumSteps: 1))
        XCTAssertThrowsError(try limited.solve("(x^2-2)^2=0")) { error in
            guard case MathError.resourceLimit = error else { return XCTFail("Expected the original resource failure: \(error)") }
        }
        XCTAssertThrowsError(try limited.explainSolve("(x^2-2)^2=0")) { error in
            guard case MathError.resourceLimit = error else { return XCTFail("A partial trace must not replace a resource failure: \(error)") }
        }
    }
}

@MainActor
final class SquareFreeSolverCancellationTests: XCTestCase {
    func testCancellationAfterTheActualGCDReductionPropagates() async throws {
        let observed = await Task.detached { () -> (reachedReduction: Bool, cancelled: Bool) in
            var reachedReduction = false
            do {
                _ = try MathEngine().solveRecordingPolynomialSteps("(x^2-2)^2=0", variable: "x", interval: -3...3,
                    tolerance: 1e-9, polynomialOnly: true) { event in
                        if case .squareFreeReduction = event {
                            reachedReduction = true
                            withUnsafeCurrentTask { $0?.cancel() }
                        }
                    }
                return (reachedReduction, false)
            } catch is CancellationError {
                return (reachedReduction, true)
            } catch {
                return (reachedReduction, false)
            }
        }.value
        XCTAssertTrue(observed.reachedReduction, "The cancellation must exercise the actual new reduction path")
        XCTAssertTrue(observed.cancelled, "Cancellation must not become a complete or partial root result")
    }
}
