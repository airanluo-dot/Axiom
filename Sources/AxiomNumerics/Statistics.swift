import Foundation

public struct StatisticalSummary: Codable, Sendable {
    public let count: Int
    public let sum: Double
    public let mean: Double
    public let minimum: Double
    public let maximum: Double
    public let median: Double
    public let firstQuartile: Double
    public let thirdQuartile: Double
    public let populationVariance: Double
    public let sampleVariance: Double?
    public var populationStandardDeviation: Double { sqrt(populationVariance) }
    public var sampleStandardDeviation: Double? { sampleVariance.map(sqrt) }
    public var standardDeviation: Double? { sampleStandardDeviation }
}

public struct RegressionResult: Codable, Sendable {
    /// Polynomial coefficients are in increasing order: intercept, x, x², ...
    public let coefficients: [Double]
    public let predicted: [Double]
    public let residuals: [Double]
    public let sumSquaredErrors: Double
    public let rSquared: Double?
    public let residualStandardError: Double?
    public let iterations: Int
    public let converged: Bool
    public let method: String
}

public struct ConfidenceInterval: Codable, Sendable {
    public let lower: Double
    public let upper: Double
    public let confidence: Double
    public let method: String
}
public enum TestAlternative: String, Codable, Sendable { case twoSided, less, greater }
public struct HypothesisTestResult: Codable, Sendable {
    public let statistic: Double
    public let pValue: Double
    public let degreesOfFreedom: Double?
    public let standardError: Double?
    public let alternative: TestAlternative
    public let estimate: Double?
    public let nullValue: Double?
    public let confidenceInterval: ConfidenceInterval?
    public let method: String
}

public enum Statistics {
    public static func summary(_ data: [Double]) throws -> StatisticalSummary {
        try validate(data)
        var mean = 0.0, squared = 0.0, sum = 0.0, correction = 0.0
        for (index, value) in data.enumerated() {
            let delta = value - mean
            mean += delta / Double(index + 1)
            squared += delta * (value - mean)
            let adjusted = value - correction, next = sum + adjusted
            correction = (next - sum) - adjusted; sum = next
        }
        guard mean.isFinite, squared.isFinite, sum.isFinite else { throw NumericsError.nonFiniteResult }
        let sorted = data.sorted()
        return StatisticalSummary(count: data.count, sum: sum, mean: mean, minimum: sorted[0], maximum: sorted.last!, median: quantileSorted(sorted, 0.5), firstQuartile: quantileSorted(sorted, 0.25), thirdQuartile: quantileSorted(sorted, 0.75), populationVariance: max(0, squared / Double(data.count)), sampleVariance: data.count > 1 ? max(0, squared / Double(data.count - 1)) : nil)
    }

    /// Linear interpolation of the order statistics, h = (n - 1) p (Hyndman–Fan type 7).
    public static func quantile(_ data: [Double], probability: Double) throws -> Double {
        try validate(data)
        guard probability.isFinite, probability >= 0, probability <= 1 else { throw NumericsError.invalidArgument("Quantile probability must be between zero and one.") }
        return quantileSorted(data.sorted(), probability)
    }

    public static func covariance(_ x: [Double], _ y: [Double], sample: Bool = true) throws -> Double {
        try validatePair(x, y)
        if sample && x.count < 2 { throw NumericsError.invalidArgument("Sample covariance requires two observations.") }
        let xm = try summary(x).mean, ym = try summary(y).mean
        let total = zip(x, y).reduce(0.0) { $0 + ($1.0 - xm) * ($1.1 - ym) }
        let result = total / Double(x.count - (sample ? 1 : 0))
        guard result.isFinite else { throw NumericsError.nonFiniteResult }
        return result
    }
    public static func correlation(_ x: [Double], _ y: [Double]) throws -> Double {
        try validatePair(x, y)
        guard x.count >= 2 else { throw NumericsError.invalidArgument("Correlation requires at least two paired observations.") }
        func scaledOffsets(_ values: [Double]) -> [Double] {
            let scale = values.map(abs).max() ?? 0, origin = values[0]
            if scale == 0 { return Array(repeating: 0, count: values.count) }
            return values.map { value in
                let difference = value - origin
                return difference.isFinite ? difference / scale : value / scale - origin / scale
            }
        }
        let a = scaledOffsets(x), b = scaledOffsets(y)
        let am = a.reduce(0, +) / Double(a.count), bm = b.reduce(0, +) / Double(b.count)
        var aa = 0.0, bb = 0.0, ab = 0.0
        for (u, v) in zip(a, b) { let du = u - am, dv = v - bm; aa += du * du; bb += dv * dv; ab += du * dv }
        guard aa > 0, bb > 0 else { throw NumericsError.invalidArgument("Correlation requires two nonconstant samples.") }
        let result = ab / sqrt(aa) / sqrt(bb)
        guard result.isFinite else { throw NumericsError.nonFiniteResult }
        return min(1, max(-1, result))
    }
    public static func spearmanCorrelation(_ x: [Double], _ y: [Double]) throws -> Double {
        try validatePair(x, y)
        return try correlation(ranks(x), ranks(y))
    }

    public static func linearRegression(x: [Double], y: [Double]) throws -> RegressionResult {
        try polynomialRegression(x: x, y: y, degree: 1)
    }
    public static func polynomialRegression(x: [Double], y: [Double], degree: Int) throws -> RegressionResult {
        try validatePair(x, y)
        guard degree >= 0, degree < x.count, degree <= 32 else { throw NumericsError.invalidArgument("Polynomial degree must be 0...32 and less than the number of observations.") }
        let design = try Matrix(x.map { value in
            var row = [1.0]
            if degree > 0 { for _ in 1...degree { row.append(row.last! * value) } }
            return row
        })
        let coefficients = try design.leastSquares(y)
        let predicted = try design.multiplied(by: coefficients)
        return try regressionResult(coefficients: coefficients, predicted: predicted, observed: y, iterations: 1, converged: true, method: "Householder QR polynomial least squares")
    }

    /// Damped Gauss–Newton / Levenberg–Marquardt with central finite-difference derivatives.
    /// Reports convergence of this local fit, not global optimality or parameter identifiability.
    public static func nonlinearRegression(x: [Double], y: [Double], initialParameters: [Double], maxIterations: Int = 200, tolerance: Double = 1e-9, model: (Double, [Double]) throws -> Double) throws -> RegressionResult {
        try validatePair(x, y); try validate(initialParameters); try validateTolerance(tolerance)
        guard x.count >= initialParameters.count, maxIterations > 0 else { throw NumericsError.invalidArgument("Nonlinear regression needs at least as many observations as parameters and a positive iteration limit.") }
        func prediction(_ parameters: [Double]) throws -> [Double] {
            let values = try x.map { try model($0, parameters) }
            guard values.allSatisfy(\.isFinite) else { throw NumericsError.nonFiniteResult }
            return values
        }
        func squaredError(_ predicted: [Double]) -> Double { zip(y, predicted).reduce(0) { $0 + pow($1.0 - $1.1, 2) } }
        var parameters = initialParameters, predicted = try prediction(initialParameters)
        var error = squaredError(predicted), damping = 1e-3, converged = false, iterations = 0
        for iteration in 0..<maxIterations {
            iterations = iteration + 1
            var jacobian = Array(repeating: Array(repeating: 0.0, count: parameters.count), count: x.count)
            for j in parameters.indices {
                let h = 6e-6 * max(1, abs(parameters[j]))
                var plus = parameters, minus = parameters; plus[j] += h; minus[j] -= h
                let higher = try prediction(plus), lower = try prediction(minus)
                for i in x.indices { jacobian[i][j] = (higher[i] - lower[i]) / (2 * h) }
            }
            let jac = try Matrix(jacobian), transpose = try jac.transposed()
            let normal = try transpose.multiplied(by: jac)
            let residual = zip(y, predicted).map { $0.0 - $0.1 }
            let gradient = try transpose.multiplied(by: residual)
            if (gradient.map(abs).max() ?? 0) < tolerance { converged = true; break }
            var regularized = normal.values
            for j in parameters.indices { regularized[j][j] += damping * max(1, abs(normal.values[j][j])) }
            let solution = try Matrix(regularized).solve(gradient)
            guard let step = solution.particular, solution.kind == .unique else { damping *= 10; continue }
            let candidate = zip(parameters, step).map { $0.0 + $0.1 }
            guard let candidatePrediction = try? prediction(candidate) else { damping *= 10; continue }
            let nextError = squaredError(candidatePrediction)
            if nextError < error {
                let improvement = error - nextError
                parameters = candidate; predicted = candidatePrediction; error = nextError; damping = max(1e-15, damping / 3)
                let relativeStep = zip(parameters, step).map { abs($0.1) / max(1, abs($0.0)) }.max() ?? 0
                if relativeStep < tolerance || improvement < tolerance * max(1, error) { converged = true; break }
            } else { damping *= 10 }
            if !damping.isFinite { break }
        }
        return try regressionResult(coefficients: parameters, predicted: predicted, observed: y, iterations: iterations, converged: converged, method: "Levenberg–Marquardt, central differences, local least squares")
    }

    public static func zTest(_ sample: [Double], populationMean: Double, populationStandardDeviation: Double, alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        let s = try summary(sample); try validateConfidence(confidence)
        guard populationMean.isFinite, populationStandardDeviation > 0, populationStandardDeviation.isFinite else { throw NumericsError.invalidArgument("The null mean must be finite and the known standard deviation positive.") }
        let se = populationStandardDeviation / sqrt(Double(s.count)), statistic = (s.mean - populationMean) / se
        let distribution = Distribution.normal(mean: 0, standardDeviation: 1)
        return HypothesisTestResult(statistic: statistic, pValue: try pValue(statistic, distribution: distribution, alternative: alternative), degreesOfFreedom: nil, standardError: se, alternative: alternative, estimate: s.mean, nullValue: populationMean, confidenceInterval: try symmetricInterval(estimate: s.mean, standardError: se, distribution: distribution, confidence: confidence, method: "Known-sigma normal interval"), method: "One-sample z test; known population standard deviation")
    }

    public static func tTest(_ sample: [Double], populationMean: Double, alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        let s = try summary(sample); try validateConfidence(confidence)
        guard let variance = s.sampleVariance, variance > 0, populationMean.isFinite else { throw NumericsError.invalidArgument("A t test needs at least two observations, positive sample variance and a finite null mean.") }
        let se = sqrt(variance / Double(s.count)), df = Double(s.count - 1), statistic = (s.mean - populationMean) / se
        let distribution = Distribution.studentT(degreesOfFreedom: df)
        return HypothesisTestResult(statistic: statistic, pValue: try pValue(statistic, distribution: distribution, alternative: alternative), degreesOfFreedom: df, standardError: se, alternative: alternative, estimate: s.mean, nullValue: populationMean, confidenceInterval: try symmetricInterval(estimate: s.mean, standardError: se, distribution: distribution, confidence: confidence, method: "Student t mean interval"), method: "One-sample Student t test")
    }

    public static func twoSampleTTest(_ first: [Double], _ second: [Double], nullDifference: Double = 0, equalVariances: Bool = false, alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        let a = try summary(first), b = try summary(second); try validateConfidence(confidence)
        guard let va = a.sampleVariance, let vb = b.sampleVariance, va + vb > 0, nullDifference.isFinite else { throw NumericsError.invalidArgument("Two-sample t tests need at least two observations in each sample and positive combined variance.") }
        let na = Double(a.count), nb = Double(b.count), se: Double, df: Double
        if equalVariances {
            df = na + nb - 2
            let pooled = ((na - 1) * va + (nb - 1) * vb) / df
            se = sqrt(pooled * (1 / na + 1 / nb))
        } else {
            let xa = va / na, xb = vb / nb
            se = sqrt(xa + xb); df = pow(xa + xb, 2) / (xa * xa / (na - 1) + xb * xb / (nb - 1))
        }
        let estimate = a.mean - b.mean, statistic = (estimate - nullDifference) / se
        let distribution = Distribution.studentT(degreesOfFreedom: df)
        return HypothesisTestResult(statistic: statistic, pValue: try pValue(statistic, distribution: distribution, alternative: alternative), degreesOfFreedom: df, standardError: se, alternative: alternative, estimate: estimate, nullValue: nullDifference, confidenceInterval: try symmetricInterval(estimate: estimate, standardError: se, distribution: distribution, confidence: confidence, method: equalVariances ? "Pooled Student t difference interval" : "Welch t difference interval"), method: equalVariances ? "Pooled two-sample t test" : "Welch two-sample t test")
    }

    public static func pairedTTest(_ first: [Double], _ second: [Double], nullDifference: Double = 0, alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try validatePair(first, second)
        return try tTest(zip(first, second).map { $0.0 - $0.1 }, populationMean: nullDifference, alternative: alternative, confidence: confidence)
    }

    public static func twoSampleZTest(_ first: [Double], _ second: [Double], firstPopulationSD: Double, secondPopulationSD: Double, nullDifference: Double = 0, alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        let a = try summary(first), b = try summary(second); try validateConfidence(confidence)
        guard firstPopulationSD > 0, secondPopulationSD > 0, firstPopulationSD.isFinite, secondPopulationSD.isFinite, nullDifference.isFinite else { throw NumericsError.invalidArgument("Known population standard deviations must be finite and positive.") }
        let se = sqrt(firstPopulationSD * firstPopulationSD / Double(a.count) + secondPopulationSD * secondPopulationSD / Double(b.count))
        let estimate = a.mean - b.mean, statistic = (estimate - nullDifference) / se, distribution = Distribution.normal(mean: 0, standardDeviation: 1)
        return HypothesisTestResult(statistic: statistic, pValue: try pValue(statistic, distribution: distribution, alternative: alternative), degreesOfFreedom: nil, standardError: se, alternative: alternative, estimate: estimate, nullValue: nullDifference, confidenceInterval: try symmetricInterval(estimate: estimate, standardError: se, distribution: distribution, confidence: confidence, method: "Known-sigma normal difference interval"), method: "Two-sample z test; independent samples and known population standard deviations")
    }

    public static func proportionZTest(successes: Int, trials: Int, nullProportion: Double, alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try validateProportion(successes: successes, trials: trials); try validateConfidence(confidence)
        guard nullProportion > 0, nullProportion < 1 else { throw NumericsError.invalidArgument("The null proportion must be strictly between zero and one.") }
        let estimate = Double(successes) / Double(trials), se = sqrt(nullProportion * (1 - nullProportion) / Double(trials))
        let statistic = (estimate - nullProportion) / se
        return HypothesisTestResult(statistic: statistic, pValue: try pValue(statistic, distribution: .normal(mean: 0, standardDeviation: 1), alternative: alternative), degreesOfFreedom: nil, standardError: se, alternative: alternative, estimate: estimate, nullValue: nullProportion, confidenceInterval: try proportionInterval(successes: successes, trials: trials, confidence: confidence), method: "One-proportion normal approximation z test; Wilson confidence interval")
    }

    public static func twoProportionZTest(firstSuccesses: Int, firstTrials: Int, secondSuccesses: Int, secondTrials: Int, alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try validateProportion(successes: firstSuccesses, trials: firstTrials); try validateProportion(successes: secondSuccesses, trials: secondTrials); try validateConfidence(confidence)
        let n1 = Double(firstTrials), n2 = Double(secondTrials), p1 = Double(firstSuccesses) / n1, p2 = Double(secondSuccesses) / n2
        let pooled = (Double(firstSuccesses) + Double(secondSuccesses)) / (n1 + n2), se = sqrt(pooled * (1 - pooled) * (1 / n1 + 1 / n2))
        guard se > 0 else { throw NumericsError.invalidArgument("The pooled proportion must be between zero and one.") }
        let estimate = p1 - p2, statistic = estimate / se
        let intervalSE = sqrt(p1 * (1 - p1) / n1 + p2 * (1 - p2) / n2)
        let distribution = Distribution.normal(mean: 0, standardDeviation: 1)
        return HypothesisTestResult(statistic: statistic, pValue: try pValue(statistic, distribution: distribution, alternative: alternative), degreesOfFreedom: nil, standardError: se, alternative: alternative, estimate: estimate, nullValue: 0, confidenceInterval: try symmetricInterval(estimate: estimate, standardError: intervalSE, distribution: distribution, confidence: confidence, method: "Unpooled normal difference interval"), method: "Two-proportion pooled z test; H0: p1 = p2")
    }

    public static func proportionInterval(successes: Int, trials: Int, confidence: Double = 0.95) throws -> ConfidenceInterval {
        try validateProportion(successes: successes, trials: trials); try validateConfidence(confidence)
        let n = Double(trials), p = Double(successes) / n, z = try -Distribution.normal(mean: 0, standardDeviation: 1).quantile((1 - confidence) / 2)
        let denominator = 1 + z * z / n, center = (p + z * z / (2 * n)) / denominator
        let radius = z * sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / denominator
        return ConfidenceInterval(lower: max(0, center - radius), upper: min(1, center + radius), confidence: confidence, method: "Wilson score interval")
    }

    public static func chiSquareGoodnessOfFit(observed: [Double], expected: [Double], estimatedParameters: Int = 0) throws -> HypothesisTestResult {
        try validatePair(observed, expected)
        guard observed.allSatisfy({ $0 >= 0 }), expected.allSatisfy({ $0 > 0 }), estimatedParameters >= 0 else { throw NumericsError.invalidArgument("Observed counts must be nonnegative and expected counts positive.") }
        let observedTotal = observed.reduce(0, +), expectedTotal = expected.reduce(0, +)
        guard abs(observedTotal - expectedTotal) <= 1e-9 * max(1, expectedTotal) else { throw NumericsError.invalidArgument("Observed and expected counts must have equal totals.") }
        let df = Double(observed.count - 1 - estimatedParameters)
        guard df > 0 else { throw NumericsError.invalidArgument("The goodness-of-fit degrees of freedom must be positive.") }
        let statistic = zip(observed, expected).reduce(0.0) { $0 + pow($1.0 - $1.1, 2) / $1.1 }
        return HypothesisTestResult(statistic: statistic, pValue: try SpecialFunctions.regularizedGammaQ(df / 2, statistic / 2), degreesOfFreedom: df, standardError: nil, alternative: .greater, estimate: nil, nullValue: nil, confidenceInterval: nil, method: "Pearson chi-square goodness-of-fit test; asymptotic")
    }

    public static func chiSquareIndependence(_ counts: [[Double]]) throws -> HypothesisTestResult {
        let matrix = try Matrix(counts)
        guard matrix.rowCount >= 2, matrix.columnCount >= 2, counts.joined().allSatisfy({ $0 >= 0 }) else { throw NumericsError.invalidArgument("Independence testing requires a nonnegative contingency table with at least two rows and columns.") }
        let rowTotals = counts.map { $0.reduce(0, +) }, total = rowTotals.reduce(0, +)
        let columnTotals = (0..<matrix.columnCount).map { column in counts.reduce(0) { $0 + $1[column] } }
        guard total > 0, total.isFinite, rowTotals.allSatisfy({ $0 > 0 && $0.isFinite }), columnTotals.allSatisfy({ $0 > 0 && $0.isFinite }) else { throw NumericsError.invalidArgument("Contingency table row and column totals must be finite and positive.") }
        var statistic = 0.0
        for i in 0..<matrix.rowCount { for j in 0..<matrix.columnCount {
            let expected = rowTotals[i] * (columnTotals[j] / total)
            statistic += pow((counts[i][j] - expected) / sqrt(expected), 2)
        } }
        let df = Double((matrix.rowCount - 1) * (matrix.columnCount - 1))
        return HypothesisTestResult(statistic: statistic, pValue: try SpecialFunctions.regularizedGammaQ(df / 2, statistic / 2), degreesOfFreedom: df, standardError: nil, alternative: .greater, estimate: nil, nullValue: nil, confidenceInterval: nil, method: "Pearson chi-square independence test; no continuity correction; asymptotic")
    }

    private static func quantileSorted(_ sorted: [Double], _ p: Double) -> Double {
        let h = Double(sorted.count - 1) * p, index = Int(floor(h)), fraction = h - floor(h)
        return index + 1 < sorted.count ? sorted[index] * (1 - fraction) + sorted[index + 1] * fraction : sorted[index]
    }
    private static func ranks(_ data: [Double]) -> [Double] {
        let order = data.indices.sorted { data[$0] < data[$1] }
        var result = Array(repeating: 0.0, count: data.count), i = 0
        while i < order.count {
            var end = i + 1
            while end < order.count && data[order[end]] == data[order[i]] { end += 1 }
            let rank = (Double(i) + Double(end - 1)) / 2 + 1
            for j in i..<end { result[order[j]] = rank }; i = end
        }
        return result
    }
    private static func validate(_ data: [Double]) throws {
        guard !data.isEmpty, data.allSatisfy(\.isFinite) else { throw NumericsError.invalidArgument("A nonempty list of finite observations is required.") }
    }
    private static func validatePair(_ x: [Double], _ y: [Double]) throws {
        try validate(x); try validate(y)
        guard x.count == y.count else { throw NumericsError.dimensionMismatch("Paired lists must have the same length.") }
    }
    private static func validateConfidence(_ confidence: Double) throws {
        guard confidence > 0, confidence < 1 else { throw NumericsError.invalidArgument("Confidence must be strictly between zero and one.") }
    }
    private static func validateProportion(successes: Int, trials: Int) throws {
        guard trials > 0, successes >= 0, successes <= trials else { throw NumericsError.invalidArgument("Require 0 <= successes <= trials and trials > 0.") }
    }
    private static func pValue(_ statistic: Double, distribution: Distribution, alternative: TestAlternative) throws -> Double {
        let cdf = try distribution.cdf(statistic)
        switch alternative {
        case .less: return cdf
        case .greater: return try distribution.cdf(-statistic)
        case .twoSided: return min(1, 2 * (try distribution.cdf(-abs(statistic))))
        }
    }
    private static func symmetricInterval(estimate: Double, standardError: Double, distribution: Distribution, confidence: Double, method: String) throws -> ConfidenceInterval {
        let critical = try -distribution.quantile((1 - confidence) / 2)
        let lower = estimate - critical * standardError, upper = estimate + critical * standardError
        guard lower.isFinite, upper.isFinite else { throw NumericsError.nonFiniteResult }
        return ConfidenceInterval(lower: lower, upper: upper, confidence: confidence, method: method + "; two-sided")
    }
    private static func regressionResult(coefficients: [Double], predicted: [Double], observed: [Double], iterations: Int, converged: Bool, method: String) throws -> RegressionResult {
        let residuals = zip(observed, predicted).map { $0.0 - $0.1 }, squared = residuals.reduce(0) { $0 + $1 * $1 }
        let mean = try summary(observed).mean, total = observed.reduce(0) { $0 + pow($1 - mean, 2) }, df = observed.count - coefficients.count
        guard squared.isFinite else { throw NumericsError.nonFiniteResult }
        return RegressionResult(coefficients: coefficients, predicted: predicted, residuals: residuals, sumSquaredErrors: squared, rSquared: total > 0 ? 1 - squared / total : nil, residualStandardError: df > 0 ? sqrt(squared / Double(df)) : nil, iterations: iterations, converged: converged, method: method)
    }
}

public struct HistogramBin: Codable, Sendable { public let lower: Double; public let upper: Double; public let count: Int; public let density: Double }
public struct DotCount: Codable, Sendable { public let value: Double; public let count: Int }
public struct BoxPlot: Codable, Sendable {
    public let firstQuartile: Double
    public let median: Double
    public let thirdQuartile: Double
    public let lowerWhisker: Double
    public let upperWhisker: Double
    public let outliers: [Double]
}
public enum StatisticalPlots {
    public static func histogram(_ data: [Double], binCount: Int = 10) throws -> [HistogramBin] {
        let summary = try Statistics.summary(data)
        guard binCount > 0, binCount <= 100_000 else { throw NumericsError.invalidArgument("Histogram bin count must be 1...100000.") }
        let lower = summary.minimum == summary.maximum ? summary.minimum - 0.5 : summary.minimum
        let upper = summary.minimum == summary.maximum ? summary.maximum + 0.5 : summary.maximum
        let width = (upper - lower) / Double(binCount)
        guard width > 0, width.isFinite else { throw NumericsError.nonFiniteResult }
        var counts = Array(repeating: 0, count: binCount)
        for value in data { counts[min(binCount - 1, max(0, Int((value - lower) / width)))] += 1 }
        return (0..<binCount).map { i in HistogramBin(lower: lower + Double(i) * width, upper: lower + Double(i + 1) * width, count: counts[i], density: Double(counts[i]) / (Double(data.count) * width)) }
    }
    public static func dotplot(_ data: [Double]) throws -> [DotCount] {
        _ = try Statistics.summary(data)
        var counts: [Double: Int] = [:]
        for value in data { counts[value, default: 0] += 1 }
        return counts.keys.sorted().map { DotCount(value: $0, count: counts[$0]!) }
    }
    public static func boxplot(_ data: [Double]) throws -> BoxPlot {
        let summary = try Statistics.summary(data), iqr = summary.thirdQuartile - summary.firstQuartile
        let lower = summary.firstQuartile - 1.5 * iqr, upper = summary.thirdQuartile + 1.5 * iqr
        let inliers = data.filter { $0 >= lower && $0 <= upper }
        return BoxPlot(firstQuartile: summary.firstQuartile, median: summary.median, thirdQuartile: summary.thirdQuartile, lowerWhisker: inliers.min()!, upperWhisker: inliers.max()!, outliers: data.filter { $0 < lower || $0 > upper }.sorted())
    }
}
