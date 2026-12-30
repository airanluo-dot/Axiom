import Foundation
import XCTest
@testable import AxiomNumerics

final class DistributionTailTests: XCTestCase {
    private func relative(_ actual: Double, _ expected: Double, tolerance: Double = 3e-12,
                          file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThan(actual, 0, file: file, line: line)
        XCTAssertEqual(actual / expected, 1, accuracy: tolerance, file: file, line: line)
    }

    func testNormalRightTailAndEightToNineIntervalRemainNonzero() throws {
        // Independent scipy.stats.norm.sf fixtures (SciPy 1.17.0).
        let distribution = Distribution.normal(mean: 0, standardDeviation: 1)
        relative(try distribution.survival(8), 6.22096057427174e-16, tolerance: 5e-14)
        relative(try distribution.probability(from: 8, through: 9), 6.219831985865787e-16, tolerance: 5e-14)
        relative(try distribution.probability(from: -9, through: -8), 6.219831985865787e-16, tolerance: 5e-14)
        XCTAssertEqual(try distribution.cdf(10), 1)
        XCTAssertGreaterThan(try distribution.survival(10), 0)
        let shifted = Distribution.normal(mean: 100, standardDeviation: 2)
        relative(try shifted.probability(from: 116, through: 118), 6.219831985865787e-16, tolerance: 5e-14)
    }

    func testNarrowNormalIntervalUsesDensityInsteadOfCancellingCentralCDFs() throws {
        let distribution = Distribution.normal(mean: 0, standardDeviation: 1)
        let width = 1e-20
        relative(try distribution.probability(from: 0, through: width), width / sqrt(2 * Double.pi), tolerance: 1e-14)
        let lower = 8.0, upper = lower.nextUp, intervalWidth = upper - lower
        let expected = exp(-32) / sqrt(2 * Double.pi) * intervalWidth
        relative(try distribution.probability(from: lower, through: upper), expected, tolerance: 3e-14)
        XCTAssertEqual(try distribution.probability(from: 2, through: 2), 0)
    }

    func testStudentDirectComplementFixesThePublishedPooledTRegression() throws {
        let distribution = Distribution.studentT(degreesOfFreedom: 326)
        let statistic = 12.620585000444759
        relative(try distribution.survival(statistic), 2.6366091580236955e-30, tolerance: 2e-10)
        relative(try distribution.cdf(-statistic), 2.6366091580236955e-30, tolerance: 2e-10)
        relative(try distribution.probability(from: statistic, through: 13), 2.5346019210770002e-30, tolerance: 2e-10)
        let heavy = Distribution.studentT(degreesOfFreedom: 5)
        relative(try heavy.survival(100), 9.48000711231182e-10)
        relative(try heavy.probability(from: 100, through: 101), 4.5991529337847147e-11, tolerance: 2e-11)
        let cauchy = Distribution.studentT(degreesOfFreedom: 1)
        relative(try cauchy.probability(from: 1e200, through: 2e200), 1 / Double.pi * 0.5e-200, tolerance: 5e-15)
    }

    func testGammaAndChiSquareDirectUpperTailsAndTinyShape() throws {
        let gamma = Distribution.gamma(shape: 2, scale: 1)
        // Shape 2 has exact survival e^-x(1+x), independently of incomplete gamma.
        let at40: Double = Foundation.exp(-40.0) * 41
        let interval = at40 - Foundation.exp(-41.0) * 42
        relative(try gamma.survival(40), at40, tolerance: 5e-14)
        relative(try gamma.probability(from: 40, through: 41), interval, tolerance: 5e-14)
        relative(try Distribution.chiSquared(degreesOfFreedom: 4).survival(80), at40, tolerance: 5e-14)
        // 80-digit mpmath gammainc/gamma fixtures; subtraction from one is zero.
        let tiny = Distribution.gamma(shape: 1e-20, scale: 1)
        relative(try tiny.survival(0.5), 5.59773594776160781048e-21, tolerance: 1e-13)
        relative(try tiny.survival(1e-20), 4.54744861949793783702e-19, tolerance: 1e-13)
    }

    func testBetaComplementsUseUpperTailRatherThanRoundedCDF() throws {
        let x = 1 - 1e-8, q = 1 - x
        let distribution = Distribution.beta(alpha: 2, beta: 3)
        let expected = q * q * q * (1 + 3 * x)
        relative(try distribution.survival(x), expected, tolerance: 3e-13)
        XCTAssertEqual(try distribution.cdf(x), 1)
        let skewed = Distribution.beta(alpha: 1e-20, beta: 1)
        relative(try skewed.survival(0.5), 1e-20 * log(2), tolerance: 3e-14)
        let other = Distribution.beta(alpha: 2, beta: 5)
        relative(try other.probability(from: 0.9998, through: 0.9999), 1.859684999998976e-18, tolerance: 2e-12)
        for value in [0.01, 0.25, 0.5, 0.9] {
            let lower = try SpecialFunctions.regularizedBeta(value, a: 2.3, b: 4.5)
            let upper = try SpecialFunctions.regularizedBetaComplement(value, a: 2.3, b: 4.5)
            XCTAssertEqual(lower + upper, 1, accuracy: 2e-13)
        }
    }

    func testPoissonAndBinomialIntervalsKeepBothIntegerEndpoints() throws {
        let poisson = Distribution.poisson(rate: 3)
        relative(try poisson.survival(40), 5.84499880109629e-32)
        relative(try poisson.probability(from: 40, through: 42), 8.000192398054491e-31, tolerance: 1e-11)
        relative(try poisson.probability(from: 40, through: 40), try poisson.pdf(40), tolerance: 2e-14)
        let binomial = Distribution.binomial(trials: 100, probability: 0.2)
        relative(try binomial.survival(80), 4.893807856857721e-39, tolerance: 3e-11)
        relative(try binomial.probability(from: 80, through: 82), 7.958373492797541e-38, tolerance: 3e-11)
        let twoMasses = try binomial.pdf(81) + binomial.pdf(82)
        relative(try binomial.probability(from: 80.2, through: 82.9), twoMasses, tolerance: 3e-11)
        XCTAssertEqual(try binomial.probability(from: 80.2, through: 80.9), 0)
        XCTAssertEqual(try binomial.survival(100), 0)
        XCTAssertEqual(try Distribution.binomial(trials: 10, probability: 1).probability(from: 10, through: 10), 1)
        XCTAssertEqual(try Distribution.poisson(rate: 0).probability(from: 0, through: 0), 1)
    }

    func testGeometricExponentialDiscreteAndFTailsRetainSmallMass() throws {
        let geometric = Distribution.geometric(probability: 0.1)
        let expected = exp(300 * log1p(-0.1)) * -expm1(3 * log1p(-0.1))
        relative(try geometric.probability(from: 300, through: 302), expected, tolerance: 2e-14)
        relative(try geometric.survival(300), exp(301 * log1p(-0.1)), tolerance: 2e-14)
        let exponential = Distribution.exponential(rate: 1)
        relative(try exponential.probability(from: 40, through: 41), exp(-40) * -expm1(-1), tolerance: 2e-14)
        let weighted = Distribution.discrete(values: [0, 10], weights: [1, 1e-20])
        XCTAssertEqual(try weighted.cdf(0), 1)
        XCTAssertEqual(try weighted.survival(0), 1e-20)
        XCTAssertEqual(try weighted.survival(10), 0)
        XCTAssertEqual(try weighted.probability(from: 10, through: 10), 1e-20)
        relative(try Distribution.f(numeratorDF: 2, denominatorDF: 2).survival(1e308), 1e-308, tolerance: 1e-13)
    }

    func testLargeDegreeBetaRatioAndStudentNormalLimit() throws {
        // Independent 80-digit log(beta(a, 1/2)) reference values.
        XCTAssertEqual(SpecialFunctions.logBeta(64, 0.5), -1.50512349362189584432, accuracy: 8e-16)
        XCTAssertEqual(SpecialFunctions.logBeta(1e8, 0.5), -8.63797542780148264900, accuracy: 4e-15)
        XCTAssertEqual(SpecialFunctions.logBeta(1e16, 0.5), -17.84831580102766537257, accuracy: 5e-15)
        let first = Distribution.studentT(degreesOfFreedom: 1e8)
        relative(try first.survival(8), 6.221026254114739e-16, tolerance: 1e-12)
        relative(try first.survival(20), 2.7547312883288845e-89, tolerance: 1e-12)
        let large = Distribution.studentT(degreesOfFreedom: 1e16)
        relative(try large.survival(8), 6.220960574271819e-16, tolerance: 1e-12)
        XCTAssertEqual(try large.pdf(0), 1 / sqrt(2 * Double.pi), accuracy: 2e-15)
        XCTAssertEqual(try large.cdf(1), 0.8413447460685429, accuracy: 2e-15)
        XCTAssertEqual(try large.survival(100), 0)
    }

    func testCDFAndStrictSurvivalPartitionProbabilityAtFiniteAndInfiniteBounds() throws {
        let distributions: [Distribution] = [.normal(mean: 2, standardDeviation: 3), .studentT(degreesOfFreedom: 7),
            .studentTLocationScale(degreesOfFreedom: 7, location: 2, scale: 3), .chiSquared(degreesOfFreedom: 4),
            .gamma(shape: 0.1, scale: 2), .beta(alpha: 2, beta: 5), .binomial(trials: 12, probability: 0.3),
            .poisson(rate: 4), .geometric(probability: 0.2), .exponential(rate: 2), .uniform(minimum: -1, maximum: 3)]
        for distribution in distributions {
            for x in [-1.0, 0, 0.5, 2, 10] {
                XCTAssertEqual(try distribution.cdf(x) + distribution.survival(x), 1, accuracy: 5e-13)
            }
            XCTAssertEqual(try distribution.survival(-.infinity), 1)
            XCTAssertEqual(try distribution.survival(.infinity), 0)
            XCTAssertEqual(try distribution.probability(from: -.infinity, through: .infinity), 1, accuracy: 1e-14)
            XCTAssertThrowsError(try distribution.survival(.nan))
            XCTAssertThrowsError(try distribution.probability(from: 2, through: 1))
        }
        let shifted = Distribution.uniform(minimum: 1e308, maximum: 1.1e308)
        XCTAssertEqual(try shifted.cdf(-1e308), 0)
        XCTAssertEqual(try shifted.survival(-1e308), 1)
    }
}
