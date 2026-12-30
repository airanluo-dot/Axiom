import XCTest
@testable import AxiomMath

final class SolverDomainPrecisionTests: XCTestCase {
    func testEverywhereUndefinedArithmeticNeverBecomesAnIdentity() throws {
        let engine = MathEngine()
        for source in ["1/(1/0)", "(1/(x-x))^(-1)", "(x/(x-x))^(-1)", "1/((x-x)^0)", "0*(1/(1/0))"] {
            for equation in ["(\(source))=0", "(\(source))=(\(source))"] {
                let solution = try engine.solve(equation)
                XCTAssertEqual(solution.status, .none, equation)
                XCTAssertTrue(solution.isComplete, equation)
                XCTAssertTrue(solution.roots.isEmpty, equation)
                XCTAssertTrue(solution.exactRoots.isEmpty, equation)
            }
            let limit = try engine.analyzeLimit(source, approaching: .finite(0))
            XCTAssertEqual(limit.classification, .doesNotExist, source)
            XCTAssertTrue(limit.isProven, source)
        }
    }

    func testNegativeConstantExponentKeepsItsOriginalZeroExclusion() throws {
        let engine = MathEngine()
        for equation in ["x^(-1)*x=1", "x^(-2+1)*x=1", "(1/x)^(-1)=x"] {
            let result = try engine.solve(equation, interval: -2...2)
            XCTAssertEqual(result.status, .identity, equation)
            XCTAssertTrue(result.isComplete, equation)
            XCTAssertEqual(result.excludedPoints, [0], equation)
        }
        XCTAssertEqual(try engine.solve("x^(-1)=0").status, .none)
    }

    func testExactLinearRootSurvivesANearbyPoleAndAnUnusableRoundedCoordinate() throws {
        let engine = MathEngine()
        let source = "(3*x-1)/(3*x-1+0.00000000000000000001)"
        let result = try engine.solve(source + "=0", interval: 0...1)
        XCTAssertEqual(result.status, .finite)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.exactRoots, ["1/3"])
        XCTAssertEqual(result.roots.count, 1)
        let exact = try Rational(1, 3)
        XCTAssertEqual(try engine.evaluate(source, bindings: ["x": .exact(exact)]), .integer(0))
        let projected = try Rational(exactBinary64: XCTUnwrap(result.roots.first))
        let roundedResidual = try engine.evaluate(source, bindings: ["x": .exact(projected)]).requireReal()
        XCTAssertGreaterThan(abs(roundedResidual), 0.9, "The display coordinate is not a substitute for the exact root near this pole")
    }

    func testRationalQuadraticRootsAreVerifiedBeforeBinary64Projection() throws {
        let engine = MathEngine()
        let source = "(9*x^2-1)/(9*x^2-1+0.00000000000000000001)"
        let result = try engine.solve(source + "=0", interval: -1...1)
        XCTAssertEqual(result.status, .finite)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.exactRoots, ["-1/3", "1/3"])
        XCTAssertEqual(result.roots.count, 2)
        for exact in [try Rational(-1, 3), try Rational(1, 3)] {
            XCTAssertEqual(try engine.evaluate(source, bindings: ["x": .exact(exact)]), .integer(0))
        }
    }

    func testDistinctExactRootsCanShareOneDisplayCoordinate() throws {
        let result = try MathEngine().solve("(x-1)*(x-1.00000000000000000001)=0", interval: 0...2)
        XCTAssertEqual(result.status, .finite)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.roots, [1, 1])
        let second = try Rational(decimal: "1.00000000000000000001")
        XCTAssertEqual(Set(result.exactRoots), ["1", second.description])
        XCTAssertEqual(result.exactRoots.count, 2)
    }

    func testUnverifiedIrrationalApproximationIsNotACompleteNoSolutionClaim() throws {
        // The true zeros ±sqrt(2) are separated from poles by much less than a
        // binary64 ulp. An unresolved substitution must not become "no roots".
        let result = try MathEngine().solve("(x^2-2)/(x^2-2+1e-30)=0", interval: -2...2)
        XCTAssertEqual(result.status, .undetermined)
        XCTAssertFalse(result.isComplete)
        XCTAssertFalse(result.notes.isEmpty)
    }

    func testExactRootTextCannotBeChangedByASqrtOverride() throws {
        var engine = MathEngine()
        engine.registerFunction(name: "sqrt") { _ in .integer(999) }
        let result = try engine.solve("x^2-2=0", interval: -2...2)
        XCTAssertEqual(result.exactRoots.count, 2)
        for root in result.exactRoots {
            XCTAssertTrue(root.contains("builtin(sqrt,"))
            let value = try engine.evaluateReal(root)
            XCTAssertEqual(value * value, 2, accuracy: 1e-12)
        }
    }

    func testEvaluationAndSymbolicBudgetsStayErrorsInsteadOfRejectedRoots() throws {
        let limited = MathEngine(options: .init(maximumSteps: 1))
        for source in ["x-3=0", "sin(x)=0"] {
            XCTAssertThrowsError(try limited.solve(source, interval: 2...4)) { error in
                guard case MathError.resourceLimit = error else { return XCTFail("Expected a resource error, received \(error)") }
            }
        }
        XCTAssertThrowsError(try MathEngine().analyzeLimit("(x*x)^64", approaching: .finite(0))) { error in
            guard case MathError.resourceLimit = error else { return XCTFail("The rational degree budget must propagate: \(error)") }
        }
        var native = MathEngine()
        native.registerFunction(name: "budgeted") { _ in throw MathError.resourceLimit("native evaluation fixture") }
        XCTAssertThrowsError(try native.solve("budgeted(x)=0", interval: 2...4)) { error in
            XCTAssertEqual(error as? MathError, .resourceLimit("native evaluation fixture"))
        }
    }

    func testOrdinaryRealDomainHolesRemainAbsentSamples() throws {
        var engine = MathEngine()
        engine.registerFunction(name: "restricted") { values in
            let value = try values[0].requireReal()
            guard value > 0 else { throw MathError.domain("Only positive inputs are defined") }
            return .real(value - 1)
        }
        let result = try engine.solve("restricted(x)=0", interval: -2...2)
        XCTAssertEqual(result.status, .finite)
        XCTAssertEqual(result.roots.count, 1)
        let root = try XCTUnwrap(result.roots.first)
        XCTAssertEqual(root, 1, accuracy: 1e-9)
        XCTAssertGreaterThan(root, 0)
        XCTAssertEqual(try engine.evaluateReal("restricted(x)", variables: ["x": root]), 0, accuracy: 1e-9)
        XCTAssertFalse(result.isComplete)
    }
}

@MainActor
final class SolverCancellationPropagationTests: XCTestCase {
    func testCancelledNativeWorkIsNotReportedAsAMathematicalDomainHole() async throws {
        let stopped = await Task.detached {
            var engine = MathEngine()
            engine.registerFunction(name: "stop") { _ in
                // A cancelled delegated calculation can throw independently
                // of the caller's Task flag. The solver must propagate that
                // error, rather than sampling another 2048 domain holes.
                throw CancellationError()
            }
            do { _ = try engine.solve("stop(x)=0", interval: 2...4); return false }
            catch is CancellationError { return true }
            catch { return false }
        }.value
        XCTAssertTrue(stopped)
    }
}
