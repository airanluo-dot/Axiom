import XCTest
@testable import AxiomMath

final class NativePolynomialSolveTests: XCTestCase {
    private let largeLinear = "1000001*x^3+2*x^2+1000001*x+2=0"
    private let biquadratic = "x^4-5*x^2+6=0"

    func testReproducedNonmonicLinearAndQuadraticFactorGaps() throws {
        let engine = MathEngine()
        let linear = try engine.solve(largeLinear, interval: -2...2)
        XCTAssertEqual(linear.status, .finite)
        XCTAssertTrue(linear.isComplete)
        XCTAssertEqual(linear.exactRoots, ["-2/1000001"])
        XCTAssertEqual(linear.roots.count, 1)
        XCTAssertEqual(try XCTUnwrap(linear.roots.first), -2.0 / 1000001.0, accuracy: 1e-20)
        for (source, variable) in [(biquadratic, "x"), ("θ^4-5*θ^2+6=0", "θ")] {
            let result = try engine.solve(source, variable: variable, interval: -2...2)
            XCTAssertEqual(result.status, .finite)
            XCTAssertTrue(result.isComplete)
            XCTAssertEqual(result.roots.count, 4)
            XCTAssertEqual(result.exactRoots.count, 4)
            for (actual, expected) in zip(result.roots, [-sqrt(3), -sqrt(2), sqrt(2), sqrt(3)]) {
                XCTAssertEqual(actual, expected, accuracy: expected.ulp * 4)
            }
            for exact in result.exactRoots {
                let value = try engine.evaluateReal(exact)
                XCTAssertEqual(value * value * value * value - 5 * value * value + 6, 0, accuracy: 2e-14)
            }
        }
        // Native factors need not be monic or contain only even powers. Retain each factor's
        // leading and linear coefficients in the existing quadratic path.
        let shifted = try engine.solve("-7/11*(2*x^2+3*x-1)*(3*x^2-2*x-2)=0", interval: -2...2)
        XCTAssertTrue(shifted.isComplete)
        XCTAssertEqual(shifted.exactRoots.count, 4)
        let expectedShifted = [(-3 - sqrt(17)) / 4, (1 - sqrt(7)) / 3,
                               (-3 + sqrt(17)) / 4, (1 + sqrt(7)) / 3]
        XCTAssertEqual(shifted.roots.count, expectedShifted.count)
        for (actual, expected) in zip(shifted.roots, expectedShifted) {
            XCTAssertEqual(actual, expected, accuracy: expected.ulp * 8)
        }
    }

    func testNoRealFactorsAndRepeatedFactorsRemainDistinct() throws {
        let engine = MathEngine()
        for source in ["x^4+4=0", "x^4+5*x^2+4=0"] {
            let result = try engine.solve(source, interval: -3...3)
            XCTAssertEqual(result.status, .none)
            XCTAssertTrue(result.isComplete)
            XCTAssertTrue(result.roots.isEmpty)
            XCTAssertTrue(result.exactRoots.isEmpty)
        }
        let repeated = try engine.solve("((1000001*x+2)*(x^2-2)*(x^2-3))^2=0", interval: -2...2)
        XCTAssertTrue(repeated.isComplete)
        XCTAssertEqual(repeated.roots.count, 5)
        XCTAssertEqual(repeated.exactRoots.count, 5)
        XCTAssertTrue(repeated.exactRoots.contains("-2/1000001"))
        let existing = try engine.solve("(3*x+1)*(x^4-5*x^2+6)=0", interval: -2...2)
        XCTAssertTrue(existing.isComplete)
        XCTAssertEqual(existing.roots.count, 5)
        XCTAssertTrue(existing.exactRoots.contains("-1/3"))
    }

    func testEveryNewFactorUsesExactIntervalMembership() throws {
        let engine = MathEngine(), displayed = 2.0 / 1000001.0
        let exact = try Rational(2, 1000001), endpoint = try Rational(exactBinary64: displayed)
        let source = "(1000001*x-2)*(x^2+1)=0"
        let outside = endpoint < exact ? 0...displayed : displayed...1
        let inside = endpoint < exact ? displayed...displayed.nextUp : displayed.nextDown...displayed
        let excluded = try engine.solve(source, interval: outside)
        XCTAssertEqual(excluded.status, .none)
        XCTAssertTrue(excluded.isComplete)
        XCTAssertTrue(excluded.roots.isEmpty)
        let included = try engine.solve(source, interval: inside)
        XCTAssertTrue(included.isComplete)
        XCTAssertEqual(included.exactRoots, ["2/1000001"])
        let below = 1.414213562373095
        let noRadical = try engine.solve(biquadratic, interval: 0...below)
        XCTAssertEqual(noRadical.status, .none)
        XCTAssertTrue(noRadical.isComplete)
        for interval in [below...below.nextUp, -below.nextUp ... -below] {
            let root = try engine.solve(biquadratic, interval: interval)
            XCTAssertTrue(root.isComplete)
            XCTAssertEqual(root.roots.count, 1)
            XCTAssertEqual(root.exactRoots.count, 1)
        }
    }

    func testDistinctExactValuesAreNotMergedAtTheSameDisplayCoordinate() throws {
        let result = try MathEngine().solve("(x-1)*(x-1.00000000000000000001)*(x^2+1)=0", interval: 0.5...1.5)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.roots, [1, 1])
        let nearby = try Rational(decimal: "1.00000000000000000001")
        XCTAssertEqual(Set(result.exactRoots), ["1", nearby.description])
    }

    func testOriginalDenominatorsAndZeroPowersStillExcludeTheirFactors() throws {
        let engine = MathEngine()
        let cancelled = try engine.solve("(1000001*x+2)*(x^2-2)*(x^2-3)/(1000001*x+2)=0", interval: -2...2)
        XCTAssertTrue(cancelled.isComplete)
        XCTAssertEqual(cancelled.roots.count, 4)
        XCTAssertEqual(cancelled.exactRoots.count, 4)
        XCTAssertFalse(cancelled.exactRoots.contains("-2/1000001"))
        XCTAssertEqual(try XCTUnwrap(cancelled.excludedPoints.first), -2.0 / 1000001.0, accuracy: 1e-20)
        let zeroPower = try engine.solve("(x^2-2)*(x^2-3)*(x^2-5)*(x^2-2)^0=0", interval: -3...3)
        XCTAssertTrue(zeroPower.isComplete)
        XCTAssertEqual(zeroPower.roots.count, 4)
        XCTAssertEqual(zeroPower.excludedPoints.count, 2)
        for (actual, expected) in zip(zeroPower.roots, [-sqrt(5), -sqrt(3), sqrt(3), sqrt(5)]) {
            XCTAssertEqual(actual, expected, accuracy: expected.ulp * 4)
        }
        // The permitted root and the distinct nearby pole share one displayed
        // Double. Original-source validation must use the exact rational root.
        let nearPole = try engine.solve("(1000001*x+2)*(x^2+1)/(1000001*x+2+1e-60)=0", interval: -2...2)
        XCTAssertTrue(nearPole.isComplete)
        XCTAssertEqual(nearPole.exactRoots, ["-2/1000001"])
        XCTAssertEqual(nearPole.roots.count, 1)
    }

    func testAnUnverifiedOrHigherDegreeBranchKeepsTheWholeResultIncomplete() throws {
        let engine = MathEngine()
        let nearPole = try engine.solve("((x^2-1-2e-40)*(x^2-2))/(x^2-1-2e-40+1e-60)=0", interval: -2...2)
        XCTAssertEqual(nearPole.status, .finite)
        XCTAssertFalse(nearPole.isComplete)
        XCTAssertEqual(nearPole.roots.count, 2)
        XCTAssertEqual(nearPole.exactRoots.count, 2)
        let mixed = "(1000001*x+2)*(x^2-2)*(x^3-x-1)=0"
        let result = try engine.solve(mixed, interval: -2...2)
        XCTAssertEqual(result.status, .finite)
        XCTAssertFalse(result.isComplete)
        XCTAssertEqual(result.roots.count, 4)
        XCTAssertEqual(result.exactRoots.count, 3)
        XCTAssertTrue(result.exactRoots.contains("-2/1000001"))
        let outside = try engine.solve(mixed, interval: 2...3)
        XCTAssertEqual(outside.status, .undetermined)
        XCTAssertFalse(outside.isComplete)
        XCTAssertTrue(outside.roots.isEmpty)
    }

    func testLearningRecordsTheVerifiedIdentityAndKeepsEveryBranch() throws {
        let engine = MathEngine()
        let source = "(1000001*x+2)*(1000003*x-3)*(x^2+1)=0"
        let derivation = try engine.explainSolve(source, interval: -2...2)
        XCTAssertEqual(derivation.solution, try engine.solve(source, interval: -2...2))
        XCTAssertTrue(derivation.solution.isComplete)
        let identity = try XCTUnwrap(derivation.steps.first { $0.rule == "native-exact-polynomial-factorization" })
        for point in [Rational(-2), Rational(0), try Rational(3, 7)] {
            XCTAssertEqual(try engine.evaluate(identity.expression, bindings: ["x": .exact(point)]),
                           try engine.evaluate(identity.result, bindings: ["x": .exact(point)]))
        }
        let branchRules: Set<String> = ["zero-product-factor-branches", "isolate-linear-term", "divide-nonzero-coefficient", "complete-square", "negative-discriminant"]
        let branchSteps = derivation.steps.filter { branchRules.contains($0.rule) }
        XCTAssertTrue(branchSteps.contains { $0.rule == "zero-product-factor-branches" })
        for step in branchSteps {
            for candidate in [try Rational(-2, 1000001), try Rational(3, 1000003)] {
                XCTAssertEqual(try engine.evaluate(step.result, bindings: ["x": .exact(candidate)]), .boolean(true), step.result)
            }
        }
        let unresolved = try engine.explainSolve("(1000001*x+2)*(x^2-2)*(x^3-x-1)=0", interval: -2...2)
        XCTAssertFalse(unresolved.solution.isComplete)
        XCTAssertTrue(unresolved.steps.contains { $0.rule == "unresolved-polynomial-remainder" })
        let final = try XCTUnwrap(unresolved.steps.last).result
        for value in unresolved.solution.exactRoots { XCTAssertTrue(final.contains(value)) }
        XCTAssertTrue(final.contains("completeness not established"))
    }

    func testNativeBranchValidationKeepsResourceErrors() throws {
        let limited = MathEngine(options: .init(maximumSteps: 1))
        XCTAssertThrowsError(try limited.solve(largeLinear, interval: -2...2)) { error in
            guard case MathError.resourceLimit = error else { return XCTFail("Expected the shared evaluation budget: \(error)") }
        }
        let coefficient = try BigInteger(2).power(5000).description
        XCTAssertThrowsError(try MathEngine().solve("(\(coefficient)*x+1)*(x^2+1)=0")) { error in
            guard case MathError.resourceLimit = error else { return XCTFail("Expected the native coefficient budget: \(error)") }
        }
    }
}
