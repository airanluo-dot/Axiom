import XCTest
@testable import AxiomMath

final class LearningPolynomialSolveTests: XCTestCase {
    func testCubicDerivationRecordsExactIdentitiesAndKeepsOneRepeatedRoot() throws {
        let engine = MathEngine(), source = "(3*x+1)^3=0"
        let derivation = try engine.explainSolve(source)
        XCTAssertEqual(derivation.solution, try engine.solve(source))
        XCTAssertTrue(derivation.solution.isComplete)
        XCTAssertEqual(derivation.solution.exactRoots, ["-1/3"])
        let factors = derivation.steps.filter { $0.rule == "factor-theorem-and-synthetic-division" }
        XCTAssertEqual(factors.count, 3)
        XCTAssertFalse(derivation.steps.contains { $0.rule == "square-free-distinct-roots" }, "The existing rational factor trace must run before repeated-factor reduction")
        for step in factors {
            for point in [Rational(-2), try Rational(-1, 3), Rational(0), try Rational(1, 7), Rational(2)] {
                XCTAssertEqual(try engine.evaluate(step.expression, bindings: ["x": .exact(point)]),
                               try engine.evaluate(step.result, bindings: ["x": .exact(point)]), step.result)
            }
        }
        let branches = derivation.steps.filter { $0.rule == "zero-product-branches" }
        XCTAssertEqual(branches.count, 3)
        XCTAssertTrue(branches.allSatisfy { $0.result.contains("x = -1/3") })
        let discarded = try XCTUnwrap(derivation.steps.first { $0.rule == "discard-nonzero-remainder" })
        XCTAssertEqual(discarded.result, "x = -1/3")
        XCTAssertTrue(derivation.steps.allSatisfy { !$0.explanationEnglish.isEmpty && !$0.explanationChinese.isEmpty })
    }

    func testQuadraticRemainderDoesNotEraseAnEarlierRationalBranch() throws {
        let engine = MathEngine()
        let negative = try engine.explainSolve("(3*x+1)*(x^2+1)=0")
        XCTAssertEqual(negative.solution.exactRoots, ["-1/3"])
        XCTAssertTrue(negative.solution.isComplete)
        let noQuadraticRoots = try XCTUnwrap(negative.steps.first { $0.rule == "negative-discriminant" })
        XCTAssertEqual(noQuadraticRoots.result, "x = -1/3")

        let source = "(3*x+1)*(x^2-2)=0"
        let positive = try engine.explainSolve(source, interval: -2...2)
        XCTAssertEqual(positive.solution, try engine.solve(source, interval: -2...2))
        XCTAssertEqual(positive.solution.roots.count, 3)
        XCTAssertTrue(positive.solution.isComplete)
        let candidates = try XCTUnwrap(positive.steps.first { $0.rule == "both-square-root-signs" })
        XCTAssertTrue(candidates.result.contains("x = -1/3"))
        XCTAssertTrue(candidates.result.contains("builtin(sqrt,"))
    }

    func testDomainExclusionsAndEmptyDomainsRemainPartOfTheActualTrace() throws {
        let engine = MathEngine()
        let sources = [
            "(3*x+1)^3/(3*x+1)=0",
            "(3*x+1)^3*(x-2)/(3*x+1)=0",
            "(3*x+1)^3*(x+1/3)^0=0"
        ]
        for source in sources {
            let derivation = try engine.explainSolve(source, interval: -3...3)
            XCTAssertEqual(derivation.solution, try engine.solve(source, interval: -3...3))
            XCTAssertFalse(derivation.solution.exactRoots.contains("-1/3"), source)
            XCTAssertTrue(derivation.solution.isComplete, source)
            let domainSteps = derivation.steps.filter { $0.rule == "divide-domain-excluded-factor" }
            XCTAssertFalse(domainSteps.isEmpty, source)
            for step in domainSteps {
                // All sample points are in the original domain, including the
                // other legitimate root 2 where that source has one.
                for point in [Rational(-2), Rational(0), Rational(2)] {
                    XCTAssertEqual(try engine.evaluate(step.expression, bindings: ["x": .exact(point)]),
                                   try engine.evaluate(step.result, bindings: ["x": .exact(point)]), source)
                }
            }
        }
        let undefined = try engine.explainSolve("1/(1/0)=0")
        XCTAssertEqual(undefined.solution.status, .none)
        XCTAssertTrue(undefined.solution.isComplete)
        XCTAssertTrue(undefined.steps.contains { $0.rule == "empty-original-domain" })
        XCTAssertFalse(undefined.steps.contains { $0.rule == "identity" })
    }

    func testExactIntervalAndCoincidentDisplayResultsAreNotReinterpretedByLearning() throws {
        let engine = MathEngine(), belowRadical = 1.414213562373095
        let outside = try engine.explainSolve("(3*x+1)*(x^2-2)=0", interval: 0...belowRadical)
        XCTAssertEqual(outside.solution.status, .none)
        XCTAssertTrue(outside.solution.isComplete)
        XCTAssertTrue(outside.solution.roots.isEmpty)

        let source = "x*(x-1)*(x-1.00000000000000000001)=0"
        let derivation = try engine.explainSolve(source, interval: 0.5...1.5)
        XCTAssertEqual(derivation.solution, try engine.solve(source, interval: 0.5...1.5))
        XCTAssertEqual(derivation.solution.roots, [1, 1])
        XCTAssertEqual(derivation.solution.exactRoots.count, 2)
        let final = try XCTUnwrap(derivation.steps.last).result
        for exact in derivation.solution.exactRoots { XCTAssertTrue(final.contains(exact)) }
        XCTAssertTrue(final.contains("display coordinates for all accepted values: [1.0, 1.0]"))
    }

    func testUnresolvedRemainderRetainsTheExactSubsetAndEveryNumericalCoordinate() throws {
        let engine = MathEngine(), source = "(3*x+1)*(x^3-x-1)=0"
        let derivation = try engine.explainSolve(source, interval: -2...2)
        XCTAssertEqual(derivation.solution, try engine.solve(source, interval: -2...2))
        XCTAssertEqual(derivation.solution.exactRoots, ["-1/3"])
        XCTAssertEqual(derivation.solution.roots.count, 2)
        XCTAssertFalse(derivation.solution.isComplete)
        let unresolved = try XCTUnwrap(derivation.steps.first { $0.rule == "unresolved-polynomial-remainder" })
        XCTAssertTrue(unresolved.result.contains("x = -1/3"))
        let final = try XCTUnwrap(derivation.steps.last)
        XCTAssertTrue(final.result.contains("-1/3"))
        for coordinate in derivation.solution.roots {
            XCTAssertTrue(final.result.contains(String(coordinate)), "A mixed result must not omit its numerical coordinate")
        }
        XCTAssertTrue(final.result.contains("completeness not established"))
    }

    func testMissingDerivationAndExhaustedBudgetRemainDistinctErrors() throws {
        XCTAssertThrowsError(try MathEngine().explainSolve("sin(x)=0")) { error in
            guard case MathError.unsupported = error else {
                return XCTFail("A missing verified algebraic trace must stay unsupported: \(error)")
            }
        }
        let limited = MathEngine(options: .init(maximumSteps: 1))
        XCTAssertThrowsError(try limited.explainSolve("(3*x+1)^3=0")) { error in
            guard case MathError.resourceLimit = error else {
                return XCTFail("An exhausted shared solver must not return an incomplete or invented derivation: \(error)")
            }
        }
    }
}

@MainActor
final class LearningPolynomialCancellationTests: XCTestCase {
    func testCancellationDoesNotReturnASuccessfulPartialDerivation() async throws {
        let task = Task.detached { () throws -> EquationDerivation in
            withUnsafeCurrentTask { $0?.cancel() }
            return try MathEngine().explainSolve("(3*x+1)^6=0")
        }
        do {
            _ = try await task.value
            XCTFail("A cancelled derivation must not return a successful partial trace")
        } catch is CancellationError {
            // Preserve the cancellation from the shared solver.
        } catch {
            XCTFail("Expected cancellation, received \(error)")
        }
    }
}
