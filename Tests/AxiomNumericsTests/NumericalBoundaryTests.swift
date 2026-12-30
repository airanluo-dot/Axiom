import XCTest
@testable import AxiomNumerics

final class NumericalBoundaryTests: XCTestCase {
    func testPoissonAndGeometricQuantilesRejectUnrepresentableIntegerRanges() throws {
        // Regression: floating-point lo = mid + 1 stopped advancing beyond 2^53.
        XCTAssertThrowsError(try Distribution.poisson(rate: 1e20).quantile(0.5))
        XCTAssertThrowsError(try Distribution.poisson(rate: Double.greatestFiniteMagnitude).quantile(0.5))
        XCTAssertThrowsError(try Distribution.geometric(probability: 1e-100).quantile(0.5))
        XCTAssertEqual(try Distribution.poisson(rate: 3).quantile(0.5), 3)
        XCTAssertEqual(try Distribution.poisson(rate: 0).quantile(1), 0)
    }

    func testCorrelationIsInvariantUnderExtremeUnitChanges() throws {
        let x = [1e100, 2e100, 3e100], y = [3e100, 2e100, 1e100]
        XCTAssertEqual(try Statistics.correlation(x, y), -1, accuracy: 1e-14)
        XCTAssertEqual(try Statistics.correlation([1e200, 2e200, 3e200], [3e-200, 2e-200, 1e-200]), -1, accuracy: 1e-14)
        XCTAssertEqual(try Statistics.correlation([-1e308, 0, 1e308], [-1, 0, 1]), 1, accuracy: 1e-14)
        XCTAssertThrowsError(try Statistics.correlation([1,1,1], [1,2,3]))
    }

    func testTwoProportionCountsCannotOverflowIntegerAddition() throws {
        let count = Int.max - Int.max / 4
        let result = try Statistics.twoProportionZTest(firstSuccesses: count, firstTrials: Int.max, secondSuccesses: count, secondTrials: Int.max)
        XCTAssertEqual(result.statistic, 0)
        XCTAssertEqual(result.pValue, 1)
        XCTAssertGreaterThan(try XCTUnwrap(result.standardError), 0)
    }

    func testQuantilesRespectTinyDistributionScales() throws {
        let z = 1.959963984540054
        let normal = try Distribution.normal(mean: 0, standardDeviation: 1e-100).quantile(0.975)
        XCTAssertEqual(normal / 1e-100, z, accuracy: 2e-11)
        // Gamma(shape=1) is exponential: median = scale * ln(2).
        let gamma = try Distribution.gamma(shape: 1, scale: 1e-100).quantile(0.5)
        XCTAssertEqual(gamma / 1e-100, log(2), accuracy: 2e-12)
        XCTAssertEqual(try Distribution.normal(mean: 7, standardDeviation: 1e-100).quantile(0.5), 7)
        XCTAssertEqual(try Distribution.studentT(degreesOfFreedom: 4).quantile(0.5), 0)
    }

    func testNormalStandardizationAvoidsIntermediateOverflow() throws {
        // Exact standardized x is 2 even though x - mean overflows.
        let distribution = Distribution.normal(mean: -1e308, standardDeviation: 1e308)
        XCTAssertEqual(try distribution.cdf(1e308), 0.9772498680518208, accuracy: 3e-15)
        let centered = Distribution.normal(mean: 0, standardDeviation: 1e308)
        XCTAssertEqual(try centered.cdf(1e308), 0.8413447460685429, accuracy: 3e-15)
        XCTAssertEqual(try centered.pdf(0) * 1e308, 1 / sqrt(2 * Double.pi), accuracy: 3e-15)
        XCTAssertEqual(try Distribution.f(numeratorDF: 2, denominatorDF: 2).cdf(1e308), 1)
    }

    func testStudentCDFNearZeroAndHeavyTailRetainsProbability() throws {
        let x = 1e-8
        // For df=2 the exact CDF is 1/2 + x/(2*sqrt(x*x+2)).
        XCTAssertEqual(try Distribution.studentT(degreesOfFreedom: 2).cdf(x), 0.5 + x / (2 * sqrt(x * x + 2)), accuracy: 2e-15)
        let tail = try Distribution.studentT(degreesOfFreedom: 1).cdf(-1e200)
        XCTAssertEqual(tail * 1e200, 1 / Double.pi, accuracy: 2e-15)
    }

    func testConfidenceNearOneDoesNotRoundCriticalProbabilityToOne() throws {
        let result = try Statistics.zTest([1,2,3], populationMean: 2, populationStandardDeviation: 1, confidence: 1.0.nextDown)
        let interval = try XCTUnwrap(result.confidenceInterval)
        XCTAssertTrue(interval.lower.isFinite && interval.upper.isFinite)
        XCTAssertGreaterThan(interval.upper - interval.lower, 8)
        let proportion = try Statistics.proportionInterval(successes: 5, trials: 10, confidence: 1.0.nextDown)
        XCTAssertTrue(proportion.lower >= 0 && proportion.upper <= 1)
    }
}
