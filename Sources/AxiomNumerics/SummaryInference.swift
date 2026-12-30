import Foundation

/// Inference from sufficient summaries, with no invented observations.
/// Sample SD means the corrected (n-1 denominator) sample standard deviation.
/// Independent-sample formulas and Welch–Satterthwaite degrees of freedom:
/// https://www.itl.nist.gov/div898/handbook/eda/section3/eda353.htm
/// https://docs.scipy.org/doc/scipy/reference/generated/scipy.stats.ttest_ind_from_stats.html
public extension Statistics {
    /// A one-sample z test needs a known positive population SD and n >= 1.
    /// The reported confidence interval is two-sided, independently of the
    /// alternative used for the test's p-value.
    static func zTest(count: Int, mean: Double, populationMean: Double, populationStandardDeviation: Double,
                      alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try validateMeanSummary(count: count, mean: mean, deviation: populationStandardDeviation, minimumCount: 1, allowZeroDeviation: false)
        try validateConfidence(confidence)
        guard populationMean.isFinite else { throw NumericsError.invalidArgument("The null mean must be finite.") }
        let standardError = try checkedStandardError(populationStandardDeviation / sqrt(Double(count)))
        return try meanTestResult(estimate: mean, nullValue: populationMean, standardError: standardError, degrees: nil,
                                  alternative: alternative, confidence: confidence,
                                  method: "One-sample z test; known population standard deviation", intervalMethod: "Known-sigma normal interval")
    }

    /// A one-sample t test is undefined for n < 2 or zero sample SD. This API
    /// rejects that boundary rather than returning an infinite/NaN statistic.
    static func tTest(count: Int, mean: Double, sampleStandardDeviation: Double, populationMean: Double,
                      alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try validateMeanSummary(count: count, mean: mean, deviation: sampleStandardDeviation, minimumCount: 2, allowZeroDeviation: false)
        try validateConfidence(confidence)
        guard populationMean.isFinite else { throw NumericsError.invalidArgument("The null mean must be finite.") }
        let standardError = try checkedStandardError(sampleStandardDeviation / sqrt(Double(count)))
        return try meanTestResult(estimate: mean, nullValue: populationMean, standardError: standardError, degrees: Double(count - 1),
                                  alternative: alternative, confidence: confidence, method: "One-sample Student t test", intervalMethod: "Student t mean interval")
    }

    static func twoSampleZTest(firstCount: Int, firstMean: Double, firstPopulationSD: Double,
                               secondCount: Int, secondMean: Double, secondPopulationSD: Double,
                               nullDifference: Double = 0, alternative: TestAlternative = .twoSided,
                               confidence: Double = 0.95) throws -> HypothesisTestResult {
        try validateMeanSummary(count: firstCount, mean: firstMean, deviation: firstPopulationSD, minimumCount: 1, allowZeroDeviation: false)
        try validateMeanSummary(count: secondCount, mean: secondMean, deviation: secondPopulationSD, minimumCount: 1, allowZeroDeviation: false)
        try validateConfidence(confidence)
        guard nullDifference.isFinite else { throw NumericsError.invalidArgument("The null mean difference must be finite.") }
        let firstSE = firstPopulationSD / sqrt(Double(firstCount)), secondSE = secondPopulationSD / sqrt(Double(secondCount))
        let standardError = try checkedStandardError(hypot(firstSE, secondSE))
        let difference = try meanDifference(firstMean, secondMean)
        return try meanTestResult(estimate: difference, nullValue: nullDifference, standardError: standardError, degrees: nil,
                                  alternative: alternative, confidence: confidence,
                                  method: "Two-sample z test; independent samples and known population standard deviations", intervalMethod: "Known-sigma normal difference interval")
    }

    /// One group may have zero sample SD; both cannot. Welch is the default;
    /// pooling is an explicit equal-population-variances assumption.
    static func twoSampleTTest(firstCount: Int, firstMean: Double, firstSampleSD: Double,
                               secondCount: Int, secondMean: Double, secondSampleSD: Double,
                               nullDifference: Double = 0, equalVariances: Bool = false,
                               alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try validateMeanSummary(count: firstCount, mean: firstMean, deviation: firstSampleSD, minimumCount: 2, allowZeroDeviation: true)
        try validateMeanSummary(count: secondCount, mean: secondMean, deviation: secondSampleSD, minimumCount: 2, allowZeroDeviation: true)
        try validateConfidence(confidence)
        guard nullDifference.isFinite, firstSampleSD > 0 || secondSampleSD > 0 else {
            throw NumericsError.invalidArgument("Two-sample t tests require a finite null difference and at least one positive sample SD.")
        }
        let n1 = Double(firstCount), n2 = Double(secondCount)
        let df1 = Double(firstCount - 1), df2 = Double(secondCount - 1)
        let standardError: Double, degrees: Double
        if equalVariances {
            degrees = df1 + df2 // Convert before adding; two Int counts may overflow.
            let scale = max(firstSampleSD, secondSampleSD)
            let first = firstSampleSD / scale * sqrt(df1 / degrees)
            let second = secondSampleSD / scale * sqrt(df2 / degrees)
            // A pooled SD is bounded by the larger input SD. Limit only the
            // roundoff of that mathematical bound, before rescaling.
            let pooledSD = scale * min(1, hypot(first, second))
            standardError = try checkedStandardError(pooledSD * hypot(1 / sqrt(n1), 1 / sqrt(n2)))
        } else {
            let firstSE = firstSampleSD / sqrt(n1), secondSE = secondSampleSD / sqrt(n2)
            standardError = try checkedStandardError(hypot(firstSE, secondSE))
            let firstRatio = firstSE / standardError, secondRatio = secondSE / standardError
            let firstWeight = firstRatio * firstRatio, secondWeight = secondRatio * secondRatio
            degrees = 1 / (firstWeight * firstWeight / df1 + secondWeight * secondWeight / df2)
        }
        guard degrees.isFinite, degrees > 0 else { throw NumericsError.nonFiniteResult }
        let difference = try meanDifference(firstMean, secondMean)
        return try meanTestResult(estimate: difference, nullValue: nullDifference, standardError: standardError, degrees: degrees,
                                  alternative: alternative, confidence: confidence,
                                  method: equalVariances ? "Pooled two-sample t test" : "Welch two-sample t test",
                                  intervalMethod: equalVariances ? "Pooled Student t difference interval" : "Welch t difference interval")
    }
}

extension Statistics {
    /// Stable raw-sample summaries used by the same public inference overloads.
    /// It intentionally does not compute a sum or variance: either can overflow
    /// while the mean and SD required by a test are representable.
    public static func inferenceMoments(_ sample: [Double], standardDeviation: Bool) throws -> (count: Int, mean: Double, standardDeviation: Double?) {
        guard let origin = sample.first else { throw NumericsError.invalidArgument("An inference sample must be nonempty.") }
        var scale = 0.0, minimum = origin, maximum = origin
        for (index, value) in sample.enumerated() {
            if index % 1024 == 0 { try Task.checkCancellation() }
            guard value.isFinite else { throw NumericsError.invalidArgument("Inference observations must be finite.") }
            scale = max(scale, abs(value)); minimum = min(minimum, value); maximum = max(maximum, value)
        }
        if scale == 0 { return (sample.count, 0, standardDeviation && sample.count > 1 ? 0 : nil) }
        var normalizedMean = 0.0, normalizedSquared = 0.0
        for (index, value) in sample.enumerated() {
            if index % 1024 == 0 { try Task.checkCancellation() }
            let offset = value - origin
            let normalized = offset.isFinite ? offset / scale : value / scale - origin / scale
            let delta = normalized - normalizedMean
            normalizedMean += delta / Double(index + 1)
            if standardDeviation { normalizedSquared += delta * (normalized - normalizedMean) }
        }
        let offset = scale * normalizedMean
        let directMean = origin + offset
        let mean = directMean.isFinite ? directMean : scale * (origin / scale + normalizedMean)
        guard mean.isFinite else { throw NumericsError.nonFiniteResult }
        var deviation: Double?
        if standardDeviation && sample.count > 1 {
            let value = scale * sqrt(max(0, normalizedSquared) / Double(sample.count - 1))
            guard value.isFinite else { throw NumericsError.unsupported("The sample standard deviation is outside binary64 range.") }
            deviation = value
        }
        return (sample.count, min(maximum, max(minimum, mean)), deviation)
    }

    private static func validateMeanSummary(count: Int, mean: Double, deviation: Double, minimumCount: Int, allowZeroDeviation: Bool) throws {
        let validDeviation = allowZeroDeviation ? deviation >= 0 : deviation > 0
        guard count >= minimumCount, mean.isFinite, deviation.isFinite,
              validDeviation else {
            let boundary = allowZeroDeviation ? "nonnegative" : "positive"
            throw NumericsError.invalidArgument("Require count >= \(minimumCount), a finite mean and a finite \(boundary) standard deviation.")
        }
    }
    private static func checkedStandardError(_ error: Double) throws -> Double {
        guard error.isFinite, error > 0 else { throw NumericsError.unsupported("The positive standard error cannot be represented in binary64 at these sample sizes and scales.") }
        return error
    }
    private static func meanDifference(_ first: Double, _ second: Double) throws -> Double {
        let difference = first - second
        guard difference.isFinite else { throw NumericsError.unsupported("The mean difference is outside binary64 range.") }
        return difference
    }
    private static func meanTestResult(estimate: Double, nullValue: Double, standardError: Double, degrees: Double?,
                                       alternative: TestAlternative, confidence: Double, method: String, intervalMethod: String) throws -> HypothesisTestResult {
        let difference = estimate - nullValue
        let statistic = difference.isFinite ? difference / standardError : estimate / standardError - nullValue / standardError
        guard statistic.isFinite else { throw NumericsError.unsupported("The test statistic is outside binary64 range.") }
        let distribution = degrees.map { Distribution.studentT(degreesOfFreedom: $0) } ?? .normal(mean: 0, standardDeviation: 1)
        return HypothesisTestResult(statistic: statistic, pValue: try pValue(statistic, distribution: distribution, alternative: alternative),
                                    degreesOfFreedom: degrees, standardError: standardError, alternative: alternative,
                                    estimate: estimate, nullValue: nullValue,
                                    confidenceInterval: try symmetricInterval(estimate: estimate, standardError: standardError, distribution: distribution, confidence: confidence, method: intervalMethod),
                                    method: method)
    }
}
