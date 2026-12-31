import Foundation
import AxiomMath

/// The sufficient statistics of one group, kept as exact rationals until the
/// estimate, standard error and score can be projected independently. Known
/// population SD and corrected sample SD have different inference contracts.
public struct MeanTestSample: Sendable {
    public let count: Int
    let mean: Rational
    let variance: Rational
    let knownPopulationDeviation: Bool

    public init(count: Int, mean: Double, standardDeviation: Double, knownPopulationDeviation: Bool) throws {
        let minimum = knownPopulationDeviation ? 1 : 2
        guard count >= minimum, mean.isFinite, standardDeviation.isFinite,
              knownPopulationDeviation ? standardDeviation > 0 : standardDeviation >= 0 else {
            let boundary = knownPopulationDeviation ? "positive" : "nonnegative"
            throw NumericsError.invalidArgument("Require count >= \(minimum), a finite mean and a finite \(boundary) standard deviation.")
        }
        let sd = try Rational(exactBinary64: standardDeviation)
        self.count = count
        self.mean = try Rational(exactBinary64: mean)
        variance = sd * sd
        self.knownPopulationDeviation = knownPopulationDeviation
    }

    public init(observations: [Double], populationStandardDeviation: Double? = nil) throws {
        try self.init(values: ListStatistics.exactValues(observations),
                      populationStandardDeviation: populationStandardDeviation)
    }

    init(values: [Rational], populationStandardDeviation: Double? = nil) throws {
        guard !values.isEmpty else { throw NumericsError.invalidArgument("An inference sample must be nonempty.") }
        count = values.count
        knownPopulationDeviation = populationStandardDeviation != nil
        if let sigma = populationStandardDeviation {
            guard sigma.isFinite, sigma > 0 else {
                throw NumericsError.invalidArgument("A z test needs a finite positive population standard deviation.")
            }
            let sd = try Rational(exactBinary64: sigma)
            mean = try ListStatistics.mean(values)
            variance = sd * sd
        } else {
            guard count >= 2 else { throw NumericsError.invalidArgument("A t test needs at least two observations.") }
            let moments = try ListStatistics.moments(values)
            guard let corrected = moments.sampleVariance else { throw NumericsError.nonFiniteResult }
            mean = moments.mean
            variance = corrected
        }
    }

    var size: Rational { Rational(Int64(count)) }
    var degrees: Rational { Rational(Int64(count - 1)) }
}

public extension Statistics {
    static func zTest(count: Int, mean: Double, populationMean: Double, populationStandardDeviation: Double,
                      alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try meanTest(MeanTestSample(count: count, mean: mean, standardDeviation: populationStandardDeviation,
                                    knownPopulationDeviation: true),
                     nullValue: populationMean, alternative: alternative, confidence: confidence)
    }

    static func tTest(count: Int, mean: Double, sampleStandardDeviation: Double, populationMean: Double,
                      alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try meanTest(MeanTestSample(count: count, mean: mean, standardDeviation: sampleStandardDeviation,
                                    knownPopulationDeviation: false),
                     nullValue: populationMean, alternative: alternative, confidence: confidence)
    }

    static func twoSampleZTest(firstCount: Int, firstMean: Double, firstPopulationSD: Double,
                               secondCount: Int, secondMean: Double, secondPopulationSD: Double,
                               nullDifference: Double = 0, alternative: TestAlternative = .twoSided,
                               confidence: Double = 0.95) throws -> HypothesisTestResult {
        try meanTest(MeanTestSample(count: firstCount, mean: firstMean, standardDeviation: firstPopulationSD, knownPopulationDeviation: true),
                     MeanTestSample(count: secondCount, mean: secondMean, standardDeviation: secondPopulationSD, knownPopulationDeviation: true),
                     nullValue: nullDifference, alternative: alternative, confidence: confidence)
    }

    static func twoSampleTTest(firstCount: Int, firstMean: Double, firstSampleSD: Double,
                               secondCount: Int, secondMean: Double, secondSampleSD: Double,
                               nullDifference: Double = 0, equalVariances: Bool = false,
                               alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try meanTest(MeanTestSample(count: firstCount, mean: firstMean, standardDeviation: firstSampleSD, knownPopulationDeviation: false),
                     MeanTestSample(count: secondCount, mean: secondMean, standardDeviation: secondSampleSD, knownPopulationDeviation: false),
                     nullValue: nullDifference, equalVariances: equalVariances, alternative: alternative, confidence: confidence)
    }

    /// Raw observations and summaries share this path. In particular, a raw
    /// mean which rounds to the null is not proof of a zero statistic.
    /// Welch–Satterthwaite and pooled degrees of freedom follow
    /// https://www.itl.nist.gov/div898/handbook/eda/section3/eda353.htm
    static func meanTest(_ first: MeanTestSample, _ second: MeanTestSample? = nil,
                         nullValue: Double = 0, equalVariances: Bool = false,
                         alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try Task.checkCancellation()
        try validateConfidence(confidence)
        guard nullValue.isFinite else { throw NumericsError.invalidArgument("The null mean or difference must be finite.") }
        let known = first.knownPopulationDeviation
        guard !equalVariances || (!known && second != nil) else {
            throw NumericsError.invalidArgument("Pooling requires two samples with estimated standard deviations.")
        }
        let estimate: Rational, variance: Rational, degrees: Double?
        let method: String, intervalMethod: String
        if let second {
            guard known == second.knownPopulationDeviation else {
                throw NumericsError.invalidArgument("Both groups must use the same standard deviation convention.")
            }
            guard !first.variance.isZero || !second.variance.isZero else {
                throw NumericsError.invalidArgument("Two-sample t tests require at least one positive sample SD.")
            }
            estimate = first.mean - second.mean
            if equalVariances {
                let df = first.degrees + second.degrees
                let pooled = try (first.variance * first.degrees + second.variance * second.degrees).divided(by: df)
                variance = try pooled.divided(by: first.size) + pooled.divided(by: second.size)
                degrees = try df.binary64()
                method = "Pooled two-sample t test"
                intervalMethod = "Pooled Student t difference interval"
            } else {
                let a = try first.variance.divided(by: first.size), b = try second.variance.divided(by: second.size)
                variance = a + b
                if known {
                    degrees = nil
                    method = "Two-sample z test; independent samples and known population standard deviations"
                    intervalMethod = "Known-sigma normal difference interval"
                } else {
                    let denominator = try (a * a).divided(by: first.degrees) + (b * b).divided(by: second.degrees)
                    degrees = try (variance * variance).divided(by: denominator).binary64()
                    method = "Welch two-sample t test"
                    intervalMethod = "Welch t difference interval"
                }
            }
        } else {
            guard !first.variance.isZero else {
                throw NumericsError.invalidArgument("A one-sample t test requires a positive sample standard deviation.")
            }
            estimate = first.mean
            variance = try first.variance.divided(by: first.size)
            degrees = known ? nil : try first.degrees.binary64()
            method = known ? "One-sample z test; known population standard deviation" : "One-sample Student t test"
            intervalMethod = known ? "Known-sigma normal interval" : "Student t mean interval"
        }
        let value = try projectInference(estimate, name: "estimate")
        let (error, score) = try standardize(estimate: estimate, nullValue: nullValue, variance: variance)
        let distribution = degrees.map { Distribution.studentT(degreesOfFreedom: $0) } ?? .normal(mean: 0, standardDeviation: 1)
        let interval = try symmetricInterval(estimate: value, standardError: error, distribution: distribution,
                                             confidence: confidence, method: intervalMethod,
                                             exactCenter: estimate, exactVariance: variance)
        return try HypothesisTestResult(statistic: score, distribution: distribution,
                                    degreesOfFreedom: degrees, standardError: error, alternative: alternative,
                                    estimate: value, nullValue: nullValue, confidenceInterval: interval, method: method)
    }

    static func inferenceMoments(_ sample: [Double], standardDeviation: Bool) throws -> (count: Int, mean: Double, standardDeviation: Double?) {
        guard !sample.isEmpty else { throw NumericsError.invalidArgument("An inference sample must be nonempty.") }
        let exact = try ListStatistics.exactValues(sample)
        if standardDeviation && sample.count > 1 {
            let summary = try MeanTestSample(values: exact)
            return (sample.count, try projectInference(summary.mean, name: "mean"),
                    try projectInference(summary.variance, name: "sample standard deviation", squareRoot: true))
        }
        return (sample.count, try projectInference(ListStatistics.mean(exact), name: "mean"), nil)
    }
}

extension Statistics {
    static func projectInference(_ value: Rational, name: String, squareRoot: Bool = false) throws -> Double {
        let result = try value.binary64(squareRoot: squareRoot)
        guard result.isFinite, result != 0 || value.isZero else {
            throw NumericsError.unsupported("The \(name) is outside the finite nonzero binary64 range.")
        }
        return result
    }

    /// Project the signed score from its square so neither the variance nor
    /// the difference from the null needs an intermediate binary64 value.
    static func standardize(estimate: Rational, nullValue: Double, variance: Rational) throws -> (Double, Double) {
        guard variance > 0 else { throw NumericsError.invalidArgument("The test requires positive variance.") }
        let standardError = try projectInference(variance, name: "standard error", squareRoot: true)
        let difference = try estimate - Rational(exactBinary64: nullValue)
        let squared = try (difference * difference).divided(by: variance)
        let magnitude = try projectInference(squared, name: "test statistic", squareRoot: true)
        return (standardError, difference < 0 ? -magnitude : magnitude)
    }
}

extension Statistics {
    /// Round the two endpoints, not the center and radius separately. The
    /// integer square-root remainder gives a rigorous interval for the radius,
    /// including at subnormal scales and near cancellation with the estimate.
    static func confidenceBounds(center: Rational, radiusSquared: Rational) throws -> (Double, Double) {
        if center * center == radiusSquared {
            let far = try (center + center).binary64()
            return center < 0 ? (far, 0) : (0, far)
        }
        for bits in [128, 512, 1152, 2304, 4608] {
            try Task.checkCancellation()
            let scale = try BigInteger(2).power(bits)
            let quotient = try (radiusSquared.numerator * scale * scale)
                .quotientAndRemainder(dividingBy: radiusSquared.denominator)
            let root = try quotient.quotient.squareRoot()
            let low = try Rational(root.root, scale)
            let high = quotient.remainder.isZero && root.remainder.isZero
                ? low : try Rational(root.root + .one, scale)
            let lower = try (center - high).binary64()
            let upper = try (center + high).binary64()
            if try lower.bitPattern == (center - low).binary64().bitPattern &&
                upper.bitPattern == (center + low).binary64().bitPattern {
                return (lower, upper)
            }
        }
        throw NumericsError.notConverged("The confidence endpoints require a finer square-root enclosure.")
    }
}
