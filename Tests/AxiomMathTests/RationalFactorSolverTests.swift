import XCTest
@testable import AxiomMath

final class RationalFactorSolverTests: XCTestCase {
    func testRepeatedRationalFactorProducesOneExactCompleteRoot() throws {
        for exponent in [3, 6] {
            let result = try MathEngine().solve("(3*x+1)^\(exponent)=0")
            XCTAssertEqual(result.status, .finite)
            XCTAssertTrue(result.isComplete)
            XCTAssertEqual(result.exactRoots, ["-1/3"])
            XCTAssertEqual(result.roots, [-1.0 / 3.0])
        }
    }

    func testRationalDeflationRetainsTheExistingExactQuadraticRemainder() throws {
        let engine = MathEngine()
        let result = try engine.solve("(3*x+1)^3*(x^2-2)=0", interval: -2...2)
        XCTAssertEqual(result.status, .finite)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.roots.count, 3)
        XCTAssertEqual(result.exactRoots.count, 3)
        XCTAssertTrue(result.exactRoots.contains("-1/3"))
        XCTAssertEqual(result.roots[0], -sqrt(2), accuracy: 1e-12)
        XCTAssertEqual(result.roots[1], -1.0 / 3.0, accuracy: 1e-15)
        XCTAssertEqual(result.roots[2], sqrt(2), accuracy: 1e-12)
        let radicals = result.exactRoots.filter { $0.contains("builtin(sqrt,") }
        XCTAssertEqual(radicals.count, 2)
        for source in radicals {
            let value = try engine.evaluateReal(source)
            XCTAssertEqual(value * value, 2, accuracy: 1e-12)
        }
    }

    func testAnUnresolvedCubicRemainderDoesNotAcquireACompletenessClaim() throws {
        // x^3-x-1 has no rational root (the only candidates ±1 fail).
        // Its single real root is the plastic constant; extracting -1/3
        // does not prove completeness of the remaining numerical isolation.
        let result = try MathEngine().solve("(3*x+1)*(x^3-x-1)=0", interval: -2...2)
        XCTAssertEqual(result.status, .finite)
        XCTAssertFalse(result.isComplete)
        XCTAssertEqual(result.exactRoots, ["-1/3"])
        XCTAssertEqual(result.roots.count, 2)
        XCTAssertEqual(result.roots[0], -1.0 / 3.0, accuracy: 1e-15)
        XCTAssertEqual(result.roots[1], 1.324717957244746, accuracy: 1e-8)
    }

    func testOriginalDenominatorAndZeroPowerHolesExcludeEveryMultiplicity() throws {
        let engine = MathEngine()
        for expression in ["(3*x+1)^3/(3*x+1)=0", "(3*x+1)^3*(x+1/3)^0=0"] {
            let result = try engine.solve(expression, interval: -2...2)
            XCTAssertEqual(result.status, .none, expression)
            XCTAssertTrue(result.isComplete, expression)
            XCTAssertTrue(result.roots.isEmpty, expression)
            XCTAssertTrue(result.exactRoots.isEmpty, expression)
            XCTAssertEqual(result.excludedPoints.count, 1, expression)
            XCTAssertEqual(try XCTUnwrap(result.excludedPoints.first), -1.0 / 3.0, accuracy: 1e-12, expression)
        }
        let remaining = try engine.solve("(3*x+1)^3*(x-2)/(3*x+1)=0", interval: -2...3)
        XCTAssertEqual(remaining.status, .finite)
        XCTAssertTrue(remaining.isComplete)
        XCTAssertEqual(remaining.roots, [2])
        XCTAssertEqual(remaining.exactRoots, ["2"])
        XCTAssertEqual(try XCTUnwrap(remaining.excludedPoints.first), -1.0 / 3.0, accuracy: 1e-12)
    }

    func testExactIntervalMembershipPrecedesDisplayRounding() throws {
        let engine = MathEngine(), projectedThird = 1.0 / 3.0
        // This binary64 endpoint lies strictly below the exact root 1/3,
        // although it is the same number used for that root's display.
        let below = try engine.solve("(3*x-1)^3=0", interval: 0...projectedThird)
        XCTAssertEqual(below.status, .none)
        XCTAssertTrue(below.isComplete)
        XCTAssertTrue(below.roots.isEmpty)
        let included = try engine.solve("(3*x-1)^3=0", interval: projectedThird...1)
        XCTAssertTrue(included.isComplete)
        XCTAssertEqual(included.exactRoots, ["1/3"])
        let above = try engine.solve("(3*x-1)^3=0", interval: projectedThird.nextUp...1)
        XCTAssertEqual(above.status, .none)
        XCTAssertTrue(above.isComplete)
        let endpoints = try engine.solve("(x-1)*(x-2)*(x-3)=0", interval: 1...2)
        XCTAssertTrue(endpoints.isComplete)
        XCTAssertEqual(endpoints.exactRoots, ["1", "2"])
    }

    func testDistinctRationalRootsSurviveACommonDisplayCoordinateAfterDeflation() throws {
        let result = try MathEngine().solve("x*(x-1)*(x-1.00000000000000000001)=0", interval: -1...2)
        let nearby = try Rational(decimal: "1.00000000000000000001")
        XCTAssertEqual(result.status, .finite)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.roots, [0, 1, 1])
        XCTAssertEqual(result.exactRoots.count, 3)
        XCTAssertEqual(Set(result.exactRoots), ["0", "1", nearby.description])
    }

    func testIrrationalQuadraticMembershipUsesExactPositiveAndNegativeEndpoints() throws {
        let engine = MathEngine()
        // These adjacent binary64 values straddle sqrt(2), as can be
        // established by squaring their exact rational representations.
        let below = 1.414213562373095, above = below.nextUp
        let intervals: [(ClosedRange<Double>, Int)] = [
            (0...below, 0), (above...2, 0), (below...above, 1),
            (-2 ... -above, 0), (-below ... -1, 0), (-above ... -below, 1)
        ]
        for polynomial in ["x^2-2", "2-x^2"] {
            for equation in ["\(polynomial)=0", "(3*x+1)*(\(polynomial))=0"] {
                for (interval, count) in intervals {
                    let result = try engine.solve(equation, interval: interval)
                    let context = "\(equation), \(interval)"
                    XCTAssertEqual(result.status, count == 0 ? .none : .finite, context)
                    XCTAssertTrue(result.isComplete, context)
                    XCTAssertEqual(result.roots.count, count, context)
                    XCTAssertEqual(result.exactRoots.count, count, context)
                }
            }
        }
    }

    func testShiftedQuadraticMembershipHandlesEitherLinearCoefficientSign() throws {
        let engine = MathEngine(), below = 2.414213562373095
        for factor in ["1", "-1"] {
            for prefix in ["", "(3*x+1)*"] {
                let positive = "\(prefix)(\(factor))*(x^2-2*x-1)=0"
                let negative = "\(prefix)(\(factor))*(x^2+2*x-1)=0"
                let cases: [(String, ClosedRange<Double>, Int)] = [
                    (positive, 2...below, 0), (positive, below.nextUp...3, 0),
                    (positive, below...below.nextUp, 1),
                    (negative, -3 ... -below.nextUp, 0), (negative, -below ... -2, 0),
                    (negative, -below.nextUp ... -below, 1)
                ]
                for (equation, interval, count) in cases {
                    let result = try engine.solve(equation, interval: interval)
                    let context = "\(equation), \(interval)"
                    XCTAssertEqual(result.status, count == 0 ? .none : .finite, context)
                    XCTAssertTrue(result.isComplete, context)
                    XCTAssertEqual(result.roots.count, count, context)
                    XCTAssertEqual(result.exactRoots.count, count, context)
                }
            }
        }
    }

    func testIrrationalRootsSharingOneDisplayCoordinateStayOnTheirExactSideOfTheEndpoint() throws {
        let engine = MathEngine()
        for equation in ["(x-1)^2-2e-40=0", "x*((x-1)^2-2e-40)=0"] {
            let left = try engine.solve(equation, interval: 0.5...1)
            let right = try engine.solve(equation, interval: 1...1.5)
            let both = try engine.solve(equation, interval: 0.5...1.5)
            for result in [left, right, both] {
                XCTAssertEqual(result.status, .finite, equation)
                XCTAssertTrue(result.isComplete, equation)
            }
            XCTAssertEqual(left.roots, [1], equation)
            XCTAssertEqual(right.roots, [1], equation)
            XCTAssertEqual(both.roots, [1, 1], equation)
            XCTAssertEqual(left.exactRoots.count, 1, equation)
            XCTAssertEqual(right.exactRoots.count, 1, equation)
            XCTAssertEqual(both.exactRoots.count, 2, equation)
            XCTAssertNotEqual(left.exactRoots, right.exactRoots, equation)
            XCTAssertEqual(Set(left.exactRoots + right.exactRoots), Set(both.exactRoots), equation)
        }
    }

    func testIrrationalIntervalComparisonDoesNotOverflowOrUnderflowWithCoefficientScale() throws {
        let engine = MathEngine(), below = 1.414213562373095
        for exponent in [-300, 300] {
            for prefix in ["", "x*"] {
                let equation = "\(prefix)(1e\(exponent)*x^2-2e\(exponent))=0"
                let outside = try engine.solve(equation, interval: 0.5...below)
                XCTAssertEqual(outside.status, .none, equation)
                XCTAssertTrue(outside.isComplete, equation)
                XCTAssertTrue(outside.roots.isEmpty, equation)
                let inside = try engine.solve(equation, interval: below...below.nextUp)
                XCTAssertEqual(inside.status, .finite, equation)
                XCTAssertTrue(inside.isComplete, equation)
                XCTAssertEqual(inside.roots.count, 1, equation)
                XCTAssertEqual(inside.exactRoots.count, 1, equation)
            }
        }
    }

    func testUnverifiedQuadraticRootsNearPolesRemainIncompleteAfterDeflation() throws {
        for equation in [
            "(3*x+1)*(x^2-2)/(x^2-2+1e-30)=0",
            "((3*x+1)*(x^2-2))*(x^2-2+1e-30)^(-1)=0",
            "(x^2-2+1e-30)^(-1)*((3*x+1)*(x^2-2))=0",
            "(3*x+1)*((x^2-2)/(x^2-2+1e-30))=0"
        ] {
            let result = try MathEngine().solve(equation, interval: -2...2)
            XCTAssertEqual(result.status, .finite, equation)
            XCTAssertFalse(result.isComplete, equation)
            XCTAssertEqual(result.exactRoots, ["-1/3"], equation)
            XCTAssertEqual(result.roots, [-1.0 / 3.0], equation)
        }
    }

    func testPolynomialSubtreeNormDoesNotMaskANearPoleElsewhereInTheEquation() throws {
        let cancellation = "1e30*(x-1)*(x+1)-1e30*(x-1)*(x+1)"
        let fraction = "(x^2-1-2e-40)/(x^2-1-2e-40+1e-60)"
        for equation in ["\(cancellation)+\(fraction)=0", "\(cancellation)=-(\(fraction))"] {
            // Both candidate display coordinates are ±1. The two large
            // polynomial terms are exactly zero there, while the rational
            // term is approximately one. A polynomial subtree's norm cannot
            // certify the unresolved original-equation residual near a pole.
            let result = try MathEngine().solve(equation, interval: -2...2)
            XCTAssertEqual(result.status, .undetermined, equation)
            XCTAssertFalse(result.isComplete, equation)
            XCTAssertTrue(result.roots.isEmpty, equation)
            XCTAssertTrue(result.exactRoots.isEmpty, equation)
        }
    }

    func testExcludedDenominatorAndZeroPowerPointsUseExactIntervalMembership() throws {
        let third = 1.0 / 3.0, radicalBelow = 1.414213562373095
        let cases: [(String, ClosedRange<Double>, ClosedRange<Double>, Double)] = [
            ("3*x-1", 0...third, third...third.nextUp, third),
            ("(3*x-1)^2", 0...third, third...third.nextUp, third),
            ("9*x^2-1", 0...third, third...third.nextUp, third),
            ("3*x+1", -third...0, -third.nextUp ... -third, -third),
            ("x^2-2", 0...radicalBelow, radicalBelow...radicalBelow.nextUp, radicalBelow),
            ("2-x^2", 0...radicalBelow, radicalBelow...radicalBelow.nextUp, radicalBelow),
            ("x^2-2", -2 ... -radicalBelow.nextUp, -radicalBelow.nextUp ... -radicalBelow, -radicalBelow)
        ]
        for (denominator, outside, inside, coordinate) in cases {
            let equations: [(String, EquationSolution.Status)] = [
                ("1/(\(denominator))=0", .none), ("(\(denominator))^0=1", .identity)
            ]
            for (equation, status) in equations {
                let excluded = try MathEngine().solve(equation, interval: outside)
                XCTAssertEqual(excluded.status, status, equation)
                XCTAssertTrue(excluded.isComplete, equation)
                XCTAssertTrue(excluded.excludedPoints.isEmpty, "The true domain hole lies outside \(outside): \(equation)")
                let included = try MathEngine().solve(equation, interval: inside)
                XCTAssertEqual(included.status, status, equation)
                XCTAssertTrue(included.isComplete, equation)
                XCTAssertEqual(included.excludedPoints.count, 1, equation)
                XCTAssertEqual(try XCTUnwrap(included.excludedPoints.first), coordinate, accuracy: 1e-14, equation)
            }
        }
    }

    func testBoundedSearchMissUsesVerifiedNativeFactors() throws {
        // This cubic is square-free: its real linear factor has no zero in
        // common with x²+1. Its leading coefficient remains beyond the existing
        // search bound, so repeated-factor reduction cannot bypass that bound.
        // The separate mature backend now supplies the actual exact factors;
        // absence from the bounded search itself still proves nothing.
        let engine = MathEngine()
        let polynomial = try XCTUnwrap(engine.polynomial(engine.parse("(1000001*x+333333)*(x^2+1)"), variable: "x"))
        XCTAssertNil(try engine.rationalRoot(polynomial))
        let result = try engine.solve("(1000001*x+333333)*(x^2+1)=0", interval: -1...1, tolerance: 1e-12)
        XCTAssertEqual(result.status, .finite)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.exactRoots, ["-333333/1000001"])
        XCTAssertEqual(result.roots.count, 1)
        XCTAssertEqual(result.roots[0], -333333.0 / 1000001.0, accuracy: 1e-12)
    }

    func testRepeatedLinearRootOutsideSearchBoundUsesExistingExactGCDReduction() throws {
        // The old bounded-search example now has a legitimate exact path:
        // remove repeated factors and solve the remaining linear equation.
        let result = try MathEngine().solve("(1001*x+1)^3=0", interval: -1...1)
        XCTAssertEqual(result.status, .finite)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.exactRoots, ["-1/1001"])
        XCTAssertEqual(result.roots.count, 1)
        XCTAssertEqual(result.roots[0], -1.0 / 1001.0, accuracy: 1e-12)
    }

    func testExactCandidateSubstitutionKeepsTheEvaluationBudgetError() throws {
        let engine = MathEngine(options: .init(maximumSteps: 1))
        XCTAssertThrowsError(try engine.solve("(3*x+1)^3=0")) { error in
            guard case MathError.resourceLimit = error else {
                return XCTFail("A resource failure must not become a rejected root: \(error)")
            }
        }
    }
}

@MainActor
final class RationalFactorSolverCancellationTests: XCTestCase {
    func testCancelledFactoredSolveDoesNotReturnAPartialCompleteResult() async throws {
        let task = Task.detached { () throws -> EquationSolution in
            withUnsafeCurrentTask { $0?.cancel() }
            return try MathEngine().solve("(3*x+1)^6=0")
        }
        do {
            _ = try await task.value
            XCTFail("A cancelled solve must not return a complete root list")
        } catch is CancellationError {
            // The original cancellation must propagate through the solver.
        } catch {
            XCTFail("Expected CancellationError, received \(error)")
        }
    }
}
