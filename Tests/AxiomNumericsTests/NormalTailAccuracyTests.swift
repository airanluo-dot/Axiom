import XCTest
import AxiomMath
@testable import AxiomNumerics

final class NormalTailAccuracyTests: XCTestCase {
    private let normal = Distribution.normal(mean: 0, standardDeviation: 1)

    func testSubnormalCDFAndSurvivalAreRoundedAfterScaling() throws {
        let smallest = Double.leastNonzeroMagnitude
        // Independent mpmath 400-digit references, retained in the fixed JSON.
        for (x, expected) in [(38.4, 13 * smallest), (38.46, smallest),
                               (38.48, smallest), (38.49, 0.0), (39, 0.0)] {
            XCTAssertEqual(try normal.cdf(-x).bitPattern, expected.bitPattern)
            XCTAssertEqual(try normal.survival(x).bitPattern, expected.bitPattern)
        }
        XCTAssertEqual(try normal.cdf(-10) / 7.619853024160526e-24, 1, accuracy: 5e-14)
        XCTAssertEqual(try normal.survival(10) / 7.619853024160526e-24, 1, accuracy: 5e-14)
        XCTAssertEqual(try normal.cdf(10), 1)
        XCTAssertEqual(try normal.cdf(-.infinity), 0)
        XCTAssertEqual(try normal.survival(.infinity), 0)
    }

    func testTwoSidedInferenceDoesNotDoubleAnAlreadyRoundedZero() throws {
        let smallest = Double.leastNonzeroMagnitude
        for x in [38.48, 38.49, 38.5] {
            let positive = try Statistics.zTest(count: 1, mean: x, populationMean: 0, populationStandardDeviation: 1)
            let negative = try Statistics.zTest(count: 1, mean: -x, populationMean: 0, populationStandardDeviation: 1)
            XCTAssertEqual(positive.pValue.bitPattern, smallest.bitPattern)
            XCTAssertEqual(negative.pValue.bitPattern, smallest.bitPattern)
        }
        XCTAssertEqual(try Statistics.pValue(38.46, distribution: normal, alternative: .twoSided), 3 * smallest)
        XCTAssertEqual(try Statistics.pValue(38.48, distribution: normal, alternative: .greater), smallest)
        XCTAssertEqual(try Statistics.pValue(-38.48, distribution: normal, alternative: .less), smallest)
        XCTAssertEqual(try Statistics.pValue(38.49, distribution: normal, alternative: .greater), 0)
        XCTAssertEqual(try Statistics.pValue(39, distribution: normal, alternative: .twoSided), 0)
        // Keep the existing statistical endpoint semantics. The finite-only
        // native fallback must not turn an infinite score into a domain error.
        for x in [-Double.infinity, Double.infinity] {
            XCTAssertEqual(try Statistics.pValue(x, distribution: normal, alternative: .twoSided), 0)
        }
    }

    func testQuantileUsesTheProbabilityBeforeCDFRounding() throws {
        let cases: [(Double, Double)] = [
            (.leastNonzeroMagnitude, -0x1.33bd3f27fcd03p+5),
            (1e-320, -0x1.32272b3016ccdp+5), (1e-300, -0x1.286074064c26ep+5),
            (1e-30, -0x1.6ed94a4dacdc8p+3),
            (Double(0.5).nextDown, -0x1.40d931ff62706p-53),
            (Double(0.5).nextUp, 0x1.40d931ff62706p-52),
            (0.025, -0x1.f5c0331eeff85p+0), (0.975, 0x1.f5c0331eeff83p+0),
            (Double(1).nextDown, 0x1.06b48528cea52p+3)
        ]
        for (probability, expected) in cases {
            XCTAssertEqual(try normal.quantile(probability).bitPattern, expected.bitPattern, "p=\(probability)")
        }
    }

    func testQuantileAffineMapRetainsCancellationAndFiniteRange() throws {
        let cases: [(Double, Double, Double, Double)] = [
            (0.025, 1e308, 1e308, -0x1.1168253ca4faap+1023),
            (0.975, -1e308, 1e308, 0x1.1168253ca4fa9p+1023),
            (0.15865525393145707, 1, 1, 0x1.b2b54c3162cd1p-54),
            (0.02275013194817921, 1e308, 5e307, 0x1.073954ef6e7c4p+967),
            (0.975, 0, 1e-300, 0x1.5004d83f5608dp-996)
        ]
        for (probability, mean, deviation, expected) in cases {
            let result = try Distribution.normal(mean: mean, standardDeviation: deviation).quantile(probability)
            XCTAssertEqual(result.bitPattern, expected.bitPattern)
        }
        let oversized = Distribution.normal(mean: 0, standardDeviation: 1e308)
        XCTAssertThrowsError(try oversized.quantile(0.025))
        XCTAssertThrowsError(try oversized.quantile(0.975))
    }

    func testQuantileSignedZerosAndSymmetrySurviveFinalProjection() throws {
        let smallest = Double.leastNonzeroMagnitude
        let tiny = Distribution.normal(mean: 0, standardDeviation: smallest)
        XCTAssertEqual(try tiny.quantile(0.025), -2 * smallest)
        XCTAssertEqual(try tiny.quantile(Double(0.5).nextDown).bitPattern, (-Double.zero).bitPattern)
        XCTAssertEqual(try tiny.quantile(Double(0.5).nextUp).bitPattern, Double.zero.bitPattern)
        XCTAssertEqual(try Distribution.normal(mean: -0.0, standardDeviation: 2).quantile(0.5).bitPattern,
                       (-Double.zero).bitPattern)
        let lower = try normal.quantile(0.375), upper = try normal.quantile(0.625)
        XCTAssertEqual(lower, -upper)
        XCTAssertEqual(try normal.cdf(-0.0), 0.5)
        XCTAssertEqual(try normal.survival(-0.0), 0.5)
    }

    func testEndpointsAndInvalidParametersKeepExplicitErrors() throws {
        for probability in [0.0, 1, -0.1, 1.1, Double.nan, .infinity] {
            XCTAssertThrowsError(try normal.quantile(probability))
        }
        for deviation in [0.0, -1, Double.nan, .infinity] {
            let distribution = Distribution.normal(mean: 0, standardDeviation: deviation)
            XCTAssertThrowsError(try distribution.cdf(0))
            XCTAssertThrowsError(try distribution.quantile(0.5))
        }
        XCTAssertThrowsError(try normal.cdf(.nan))
        XCTAssertThrowsError(try NativeNormal.quantile(.nan, mean: 0, standardDeviation: 1))
        XCTAssertThrowsError(try NativeNormal.probability(.infinity, mean: 0, standardDeviation: 1))
        XCTAssertThrowsError(try NativeNormal.probability(0, mean: 0, standardDeviation: 1, multiplier: 3))
    }
}
