import XCTest
@testable import AxiomNumerics

final class NumericsTests: XCTestCase {
    func testPivotingAndInverseResidual() throws {
        let matrix = try Matrix([[0, 2, 1], [1, 1, 0], [2, 0, 1]])
        XCTAssertEqual(try matrix.determinant(), -4, accuracy: 1e-12)
        let product = try matrix.multiplied(by: matrix.inverse())
        for i in 0..<3 { for j in 0..<3 { XCTAssertEqual(product[i,j], i == j ? 1 : 0, accuracy: 1e-12) } }
    }
    func testLinearSystemDistinguishesInfiniteAndNone() throws {
        let matrix = try Matrix([[1, 2, 3], [2, 4, 6]])
        let infinite = try matrix.solve([1, 2])
        XCTAssertEqual(infinite.kind, .infinite)
        XCTAssertEqual(infinite.rank, 1)
        XCTAssertEqual(infinite.nullspaceBasis.count, 2)
        for vector in infinite.nullspaceBasis { for value in try matrix.multiplied(by: vector) { XCTAssertEqual(value, 0, accuracy: 1e-12) } }
        XCTAssertEqual(try matrix.solve([1, 3]).kind, .none)
        XCTAssertThrowsError(try Matrix([[1,2],[2,4]]).inverse())
    }
    func testSmallScaleIsNotAutomaticallySingular() throws {
        let matrix = try Matrix([[1e-20, 0], [0, 2e-20]])
        XCTAssertEqual(try matrix.determinant(), 2e-40, accuracy: 1e-50)
        let solution = try XCTUnwrap(matrix.solve([1e-20, 4e-20]).particular)
        XCTAssertEqual(solution[0], 1, accuracy: 1e-12)
        XCTAssertEqual(solution[1], 2, accuracy: 1e-12)
    }
    func testSymmetricEigenpairsAndUnsupportedDomain() throws {
        let result = try Matrix([[2, 1], [1, 2]]).eigendecompositionSymmetric()
        XCTAssertEqual(result.eigenvalues[0], 1, accuracy: 1e-12)
        XCTAssertEqual(result.eigenvalues[1], 3, accuracy: 1e-12)
        XCTAssertLessThan(result.maximumResidual, 1e-12)
        let orthogonal = try result.eigenvectors.transposed().multiplied(by: result.eigenvectors)
        XCTAssertEqual(orthogonal[0,0], 1, accuracy: 1e-12)
        XCTAssertEqual(orthogonal[0,1], 0, accuracy: 1e-12)
        XCTAssertThrowsError(try Matrix([[0,-1],[1,0]]).eigendecompositionSymmetric())
    }
    func testLeastSquaresAndRankDeficiency() throws {
        let design = try Matrix([[1,0],[1,1],[1,2],[1,3]])
        let solution = try design.leastSquares([1,3,5,7])
        XCTAssertEqual(solution[0], 1, accuracy: 1e-12)
        XCTAssertEqual(solution[1], 2, accuracy: 1e-12)
        XCTAssertThrowsError(try Matrix([[1,2],[2,4],[3,6]]).leastSquares([1,2,3]))
    }
    func testGeneralComplexEigenpairs() throws {
        let result = try Matrix([[0,-1],[1,0]]).eigendecomposition()
        XCTAssertEqual(result.eigenvalues.map(\.real), [0,0])
        XCTAssertEqual(Set(result.eigenvalues.map(\.imaginary)), Set([1.0,-1.0]))
        XCTAssertLessThan(result.maximumResidual, 1e-12)
        let defective = try Matrix([[1,1],[0,1]]).eigendecomposition()
        XCTAssertEqual(defective.eigenvalues.map(\.real), [1,1])
        XCTAssertLessThan(defective.maximumResidual, 1e-10)
    }
    #if canImport(Accelerate)
    func testNativeSVDAndPseudoinverse() throws {
        let matrix = try Matrix([[1,2],[2,4],[3,6]])
        let decomposition = try matrix.singularValueDecomposition()
        XCTAssertLessThan(decomposition.maximumResidual, 1e-12)
        XCTAssertEqual(decomposition.singularValues[0], sqrt(70), accuracy: 1e-12)
        XCTAssertLessThan(decomposition.singularValues[1], 1e-12)
        let pseudo = try matrix.pseudoinverse()
        let reconstructed = try matrix.multiplied(by: pseudo).multiplied(by: matrix)
        for i in 0..<3 { for j in 0..<2 { XCTAssertEqual(reconstructed[i,j],matrix[i,j],accuracy:1e-11) } }
    }
    func testNativeGeneralEigenResidual() throws {
        let result = try Matrix([[1,2,3],[0,4,5],[0,0,6]]).eigendecomposition()
        XCTAssertEqual(result.eigenvalues.map(\.real).sorted(), [1,4,6])
        XCTAssertLessThan(result.maximumResidual, 1e-10)
    }
    #endif
    func testMatrixRejectsRaggedNonfiniteAndWrongDimensions() throws {
        XCTAssertThrowsError(try Matrix([[1],[2,3]]))
        XCTAssertThrowsError(try Matrix([[Double.nan]]))
        XCTAssertThrowsError(try Matrix([[1,2]]).determinant())
        XCTAssertThrowsError(try Matrix([[1,2]]).multiplied(by: Matrix([[1,2]])))
    }
    func testAnalyticDistributionIdentities() throws {
        let normal = Distribution.normal(mean: 0, standardDeviation: 1)
        XCTAssertEqual(try normal.cdf(0), 0.5, accuracy: 1e-15)
        XCTAssertEqual(try normal.cdf(1.959963984540054), 0.975, accuracy: 2e-12)
        XCTAssertEqual(try normal.pdf(0), 1 / sqrt(2 * Double.pi), accuracy: 1e-15)
        for x in [-3.0, -1, 0, 1, 4] {
            XCTAssertEqual(try Distribution.studentT(degreesOfFreedom: 1).cdf(x), 0.5 + atan(x) / .pi, accuracy: 2e-13)
        }
        XCTAssertEqual(try Distribution.chiSquared(degreesOfFreedom: 2).cdf(4), 1 - exp(-2), accuracy: 2e-13)
        XCTAssertEqual(try Distribution.beta(alpha: 2, beta: 3).cdf(0.5), 0.6875, accuracy: 2e-13)
        XCTAssertEqual(try Distribution.f(numeratorDF: 2, denominatorDF: 2).cdf(3), 0.75, accuracy: 2e-13)
    }
    func testDiscreteMassCDFAndEndpointSemantics() throws {
        let binomial = Distribution.binomial(trials: 10, probability: 0.5)
        XCTAssertEqual(try binomial.pdf(5), 252.0 / 1024, accuracy: 2e-13)
        XCTAssertEqual(try binomial.cdf(5.9), 638.0 / 1024, accuracy: 2e-13)
        XCTAssertEqual(try binomial.pdf(5.5), 0)
        XCTAssertEqual(try binomial.probability(from: 5, through: 5), try binomial.pdf(5), accuracy: 2e-13)
        XCTAssertEqual(try Distribution.poisson(rate: 3).cdf(2), 8.5 * exp(-3), accuracy: 2e-13)
        XCTAssertEqual(try Distribution.geometric(probability: 0.25).cdf(2), 1 - pow(0.75, 3), accuracy: 2e-13)
        XCTAssertEqual(try Distribution.binomial(trials: 0, probability: 0.5).quantile(0.9), 0)
        XCTAssertEqual(try Distribution.poisson(rate: 0).pdf(0), 1)
    }
    func testQuantileRoundTripsAndSeededSimulation() throws {
        let continuous: [Distribution] = [.normal(mean: 10, standardDeviation: 2), .studentT(degreesOfFreedom: 7), .chiSquared(degreesOfFreedom: 4), .gamma(shape: 2.5, scale: 3), .beta(alpha: 2, beta: 5)]
        for distribution in continuous { for p in [0.001,0.1,0.5,0.9,0.999] {
            XCTAssertEqual(try distribution.cdf(distribution.quantile(p)), p, accuracy: 2e-10)
        } }
        let discrete = Distribution.discrete(values: [3,1,3,7], weights: [1,2,3,0])
        XCTAssertEqual(try discrete.pdf(3), 4.0 / 6, accuracy: 1e-15)
        XCTAssertEqual(try discrete.quantile(0), 1)
        XCTAssertEqual(try discrete.quantile(1), 3)
        XCTAssertEqual(try discrete.sample(count: 100, seed: 7), try discrete.sample(count: 100, seed: 7))
        XCTAssertNotEqual(try discrete.sample(count: 100, seed: 7), try discrete.sample(count: 100, seed: 8))
    }
    func testInvalidDistributionsAndUnboundedQuantileAreErrors() {
        XCTAssertThrowsError(try Distribution.normal(mean: 0, standardDeviation: 0).cdf(0))
        XCTAssertThrowsError(try Distribution.binomial(trials: 10, probability: 2).pdf(1))
        XCTAssertThrowsError(try Distribution.discrete(values: [1], weights: [0]).cdf(1))
        XCTAssertThrowsError(try Distribution.normal(mean: 0, standardDeviation: 1).quantile(1))
    }
    func testSummaryIsStableUnderLargeTranslation() throws {
        let summary = try Statistics.summary([1e12 + 1, 1e12 + 2, 1e12 + 3])
        XCTAssertEqual(summary.mean, 1e12 + 2)
        XCTAssertEqual(try XCTUnwrap(summary.sampleVariance), 1, accuracy: 1e-12)
        XCTAssertNil(try Statistics.summary([2]).sampleVariance)
        XCTAssertEqual(try Statistics.quantile([1,2,3,4,5], probability: 0.25), 2)
        XCTAssertThrowsError(try Statistics.correlation([1,1,1], [1,2,3]))
        XCTAssertEqual(try Statistics.spearmanCorrelation([1,2,2,3], [4,2,2,1]), -1, accuracy: 1e-12)
    }
    func testRegressionResidualAndCustomModel() throws {
        let polynomial = try Statistics.polynomialRegression(x: [-2,-1,0,1,2], y: [9,4,1,0,1], degree: 2)
        XCTAssertEqual(polynomial.coefficients[0], 1, accuracy: 1e-12)
        XCTAssertEqual(polynomial.coefficients[1], -2, accuracy: 1e-12)
        XCTAssertEqual(polynomial.coefficients[2], 1, accuracy: 1e-12)
        XCTAssertLessThan(polynomial.sumSquaredErrors, 1e-20)
        let x = [0.0,1,2,3,4,5], y = x.map { 3 * exp(0.4 * $0) }
        let fit = try Statistics.nonlinearRegression(x: x, y: y, initialParameters: [2,0.2]) { x, p in p[0] * exp(p[1] * x) }
        XCTAssertTrue(fit.converged)
        XCTAssertEqual(fit.coefficients[0], 3, accuracy: 2e-5)
        XCTAssertEqual(fit.coefficients[1], 0.4, accuracy: 2e-5)
    }
    func testHypothesisTestsAgainstIndependentFixtures() throws {
        // SciPy ttest_1samp / chi2.sf fixtures, also reproducible from the analytic t and chi² CDFs.
        let t = try Statistics.tTest([2,4,6,8,10], populationMean: 5)
        XCTAssertEqual(t.statistic, 1 / sqrt(2), accuracy: 1e-12)
        XCTAssertEqual(t.pValue, 0.5185185185185183, accuracy: 2e-12)
        XCTAssertEqual(t.degreesOfFreedom, 4)
        let left = try Statistics.tTest([2,4,6,8,10], populationMean: 5, alternative: .less)
        let right = try Statistics.tTest([2,4,6,8,10], populationMean: 5, alternative: .greater)
        XCTAssertEqual(left.pValue + right.pValue, 1, accuracy: 1e-12)
        let chi = try Statistics.chiSquareIndependence([[10,20],[20,10]])
        XCTAssertEqual(chi.statistic, 20.0 / 3, accuracy: 1e-12)
        XCTAssertEqual(chi.pValue, 0.009823274507519235, accuracy: 2e-12)
        XCTAssertThrowsError(try Statistics.chiSquareGoodnessOfFit(observed: [5,5], expected: [4,4]))
    }
    func testProportionIntervalAndHistogramBoundaries() throws {
        let interval = try Statistics.proportionInterval(successes: 0, trials: 10)
        XCTAssertEqual(interval.lower, 0, accuracy: 1e-14)
        XCTAssertEqual(interval.upper, 0.2775327998628892, accuracy: 2e-10)
        let bins = try StatisticalPlots.histogram([0,1,2,3,4], binCount: 2)
        XCTAssertEqual(bins.map(\.count), [2,3])
        XCTAssertEqual(bins.reduce(0) { $0 + $1.density * ($1.upper - $1.lower) }, 1, accuracy: 1e-14)
        XCTAssertEqual(try StatisticalPlots.boxplot([1,2,3,4,5,6,100]).outliers, [100])
    }
}
