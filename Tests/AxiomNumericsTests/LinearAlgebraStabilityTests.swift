import XCTest
@testable import AxiomNumerics

final class LinearAlgebraStabilityTests: XCTestCase {
    func testLeastSquaresAvoidsIntermediateOverflowForWellConditionedSystems() throws {
        XCTAssertEqual(try Matrix([[1e308]]).leastSquares([1e308])[0], 1, accuracy: 2e-15)
        XCTAssertEqual(try Matrix([[1e308], [1e308]]).leastSquares([1e308, 1e308])[0], 1, accuracy: 2e-15)
        XCTAssertEqual(try Matrix([[1], [1]]).leastSquares([1e308, 1e308])[0] / 1e308, 1, accuracy: 2e-15)
        // The unscaled norm of either column is greater than binary64's
        // largest finite number, although the solution and input are finite.
        let factor = try Matrix([[1.7e308, 1.7e308], [1.7e308, -1.7e308]])
            .leastSquaresFactorization([1.7e308, 1.7e308])
        XCTAssertEqual(factor.solution[0], 1, accuracy: 2e-15)
        XCTAssertEqual(factor.solution[1], 0, accuracy: 2e-15)
        XCTAssertTrue(factor.upper.joined().allSatisfy(\.isFinite))
        XCTAssertEqual(factor.upperScale, 1.7e308)
    }

    func testLeastSquaresRescalingKeepsSubnormalInputAndIndependentResponseUnits() throws {
        let tiny = Double.leastNonzeroMagnitude
        XCTAssertEqual(try Matrix([[tiny]]).leastSquares([tiny])[0], 1)
        for scale in [1e-300, 1.0, 1e300] {
            let design = try Matrix([[1 * scale, 0], [1 * scale, 1 * scale], [1 * scale, 2 * scale]])
            let solution = try design.leastSquares([1, 3, 5])
            XCTAssertEqual(solution[0] * scale, 1, accuracy: 2e-14)
            XCTAssertEqual(solution[1] * scale, 2, accuracy: 2e-14)
        }
    }

    func testQRStillRejectsRankDeficiencyAndNearDependenceAtTolerance() throws {
        for scale in [1e-300, 1.0, 1e300] {
            XCTAssertThrowsError(try Matrix([[scale, 2 * scale], [2 * scale, 4 * scale], [3 * scale, 6 * scale]]).leastSquares([1, 2, 3])) { error in
                XCTAssertEqual(error as? NumericsError, .singularMatrix)
            }
        }
        XCTAssertThrowsError(try Matrix([[1, 1], [1, 1 + 1e-14], [1, 1 - 1e-14]]).leastSquares([1, 2, 3])) { error in
            XCTAssertEqual(error as? NumericsError, .singularMatrix)
        }
        XCTAssertThrowsError(try Matrix([[1, 2]]).leastSquares([3]))
        XCTAssertThrowsError(try Matrix([[0], [0]]).leastSquares([0, 0]))
    }

    func testMixedDynamicRangePreservesDiagonalPathsAndReportsUnresolvedGeneralWork() throws {
        for response in [[1e100, 1e-300], [1e308, 1e-308], [1e308, 1e-12]] {
            XCTAssertEqual(try Matrix.identity(2).leastSquares(response), response)
        }
        XCTAssertEqual(try Matrix([[1e-308], [0]]).leastSquares([1e-308, 1e308]), [1])
        XCTAssertEqual(try Matrix([[0.5], [0]]).leastSquares([1, 1e308]), [2])
        let diagonal = try Matrix([[1e308, 0], [0, 1e-308]]).eigendecompositionSymmetric()
        XCTAssertEqual(diagonal.eigenvalues, [1e-308, 1e308])
        XCTAssertEqual(diagonal.maximumResidual, 0)
        XCTAssertEqual(diagonal.iterations, 0)
        XCTAssertThrowsError(try Matrix([[1, 1], [0, 1]]).leastSquares([1e308, 1e-308])) { error in
            guard let numerical = error as? NumericsError, case .unsupported = numerical else {
                return XCTFail("Expected an explicit working-precision limitation rather than an erased input or a singularity: \(error)")
            }
        }
    }

    func testSymmetricEigenpairsAtHugeAndSubnormalScales() throws {
        for budget in [Optional<Int>.none, .some(10)] {
            let result = try Matrix([[1e308, 1e307], [1e307, -1e308]])
                .eigendecompositionSymmetric(maxIterations: budget)
            XCTAssertEqual(result.eigenvalues[0] / 1e308, -sqrt(1.01), accuracy: 2e-14)
            XCTAssertEqual(result.eigenvalues[1] / 1e308, sqrt(1.01), accuracy: 2e-14)
            XCTAssertLessThan(result.maximumRelativeResidual, 2e-14)
            XCTAssertLessThan(result.maximumResidual / 1e308, 2e-14)
            let gram = try result.eigenvectors.transposed().multiplied(by: result.eigenvectors)
            XCTAssertEqual(gram[0, 0], 1, accuracy: 2e-14)
            XCTAssertEqual(gram[0, 1], 0, accuracy: 2e-14)
            XCTAssertEqual(gram[1, 1], 1, accuracy: 2e-14)
            let tiny = 1e-322
            let small = try Matrix([[0, tiny], [tiny, 0]]).eigendecompositionSymmetric(maxIterations: budget)
            XCTAssertEqual(small.eigenvalues, [-tiny, tiny])
            XCTAssertLessThan(small.maximumRelativeResidual, 2e-14)
        }
    }

    func testExplicitJacobiBudgetChecksConvergenceAfterLastRotation() throws {
        let diagonalized = try Matrix([[2, 1], [1, 2]]).eigendecompositionSymmetric(maxIterations: 1)
        XCTAssertEqual(diagonalized.eigenvalues, [1, 3])
        XCTAssertEqual(diagonalized.iterations, 1)
        XCTAssertThrowsError(try Matrix([[2, 1, 1], [1, 3, 1], [1, 1, 4]]).eigendecompositionSymmetric(maxIterations: 1)) { error in
            guard let numerical = error as? NumericsError, case .notConverged = numerical else { return XCTFail("Expected the explicit iteration budget to be enforced: \(error)") }
        }
        XCTAssertThrowsError(try Matrix([[1]]).eigendecompositionSymmetric(maxIterations: 0))
        XCTAssertThrowsError(try Matrix([[0, 1e-322], [0, 0]]).eigendecompositionSymmetric())
    }

    func testLinearModelUncertaintyRetainsOriginalUnitsAfterScaledQR() throws {
        // Four orthogonal Hadamard columns give beta=(10,2,-3), residual
        // (1,-1,-1,1), SSE=4, df=1, and covariance(beta)=I exactly.
        let x = [1.0, 1, -1, -1], z = [1.0, -1, 1, -1], y = [10.0, 14, 4, 12]
        for units in [(1.0, 1.0, 1.0), (1e200, 1e-200, 1e100)] {
            let design = x.indices.map { [1.0, x[$0] * units.0, z[$0] * units.1] }
            let result = try Statistics.linearModelAnalysis(design: design, observed: y.map { $0 * units.2 })
            XCTAssertEqual(result.rank, 3)
            XCTAssertEqual(result.degreesOfFreedom, 1)
            XCTAssertEqual(result.fit.coefficients[0] / units.2, 10, accuracy: 2e-12)
            XCTAssertEqual(result.fit.coefficients[1] * units.0 / units.2, 2, accuracy: 2e-12)
            XCTAssertEqual(result.fit.coefficients[2] * units.1 / units.2, -3, accuracy: 2e-12)
            XCTAssertEqual(try XCTUnwrap(result.standardErrors[0]) / units.2, 1, accuracy: 2e-12)
            XCTAssertEqual(try XCTUnwrap(result.standardErrors[1]) * units.0 / units.2, 1, accuracy: 2e-12)
            XCTAssertEqual(try XCTUnwrap(result.standardErrors[2]) * units.1 / units.2, 1, accuracy: 2e-12)
            XCTAssertEqual(result.fit.sumSquaredErrors / units.2 / units.2, 4, accuracy: 2e-11)
            for (actual, expected) in zip(result.fit.residuals, [1.0, -1, -1, 1]) {
                XCTAssertEqual(actual / units.2, expected, accuracy: 2e-12)
            }
        }
    }

    #if canImport(Accelerate)
    func testNativeBackendAndUnavailableIterationCountAreExplicit() throws {
        let result = try Matrix([[2, 1], [1, 2]]).eigendecompositionSymmetric()
        XCTAssertTrue(result.method.contains("DSYEV"))
        XCTAssertNil(result.iterations)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(result)) as? [String: Any])
        XCTAssertNil(json["iterations"])
        XCTAssertNotNil(json["method"])
        XCTAssertNotNil(json["maximumRelativeResidual"])
        let qr = try Matrix([[1, 0], [1, 1], [1, 2]]).leastSquaresFactorization([1, 3, 5])
        XCTAssertTrue(qr.method.contains("DGEQRF/DORMQR/DTRTRS"))
        XCTAssertEqual(qr.solution[0], 1, accuracy: 2e-14)
        XCTAssertEqual(qr.solution[1], 2, accuracy: 2e-14)
    }
    #endif
}
