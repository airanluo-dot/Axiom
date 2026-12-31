import Foundation
import AxiomMath

public struct StatisticalSummary: Codable, Sendable {
    public let count: Int
    public let sum: Double
    public let mean: Double
    public let minimum: Double
    public let maximum: Double
    public let median: Double
    public let firstQuartile: Double
    public let thirdQuartile: Double
    public let populationVariance: Double?
    public let sampleVariance: Double?
    public let populationStandardDeviation: Double?
    public let sampleStandardDeviation: Double?
    public let notes: [String]
    public var standardDeviation: Double? { sampleStandardDeviation }

    init(count: Int, sum: Double, mean: Double, minimum: Double, maximum: Double,
         median: Double, firstQuartile: Double, thirdQuartile: Double,
         populationVariance: Double?, sampleVariance: Double?,
         populationStandardDeviation: Double?, sampleStandardDeviation: Double?, notes: [String]) {
        self.count = count; self.sum = sum; self.mean = mean
        self.minimum = minimum; self.maximum = maximum; self.median = median
        self.firstQuartile = firstQuartile; self.thirdQuartile = thirdQuartile
        self.populationVariance = populationVariance; self.sampleVariance = sampleVariance
        self.populationStandardDeviation = populationStandardDeviation; self.sampleStandardDeviation = sampleStandardDeviation
        self.notes = notes
    }

    private enum CodingKeys: String, CodingKey {
        case count, sum, mean, minimum, maximum, median, firstQuartile, thirdQuartile
        case populationVariance, sampleVariance, populationStandardDeviation, sampleStandardDeviation, notes
    }
    /// Older summaries encoded variance only. Recover their previously exposed
    /// computed deviations without making claims about unavailable source data.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let populationVariance = try c.decodeIfPresent(Double.self, forKey: .populationVariance)
        let sampleVariance = try c.decodeIfPresent(Double.self, forKey: .sampleVariance)
        let legacy = !c.contains(.notes) && !c.contains(.populationStandardDeviation) && !c.contains(.sampleStandardDeviation)
        let populationSD = try c.decodeIfPresent(Double.self, forKey: .populationStandardDeviation)
        let sampleSD = try c.decodeIfPresent(Double.self, forKey: .sampleStandardDeviation)
        try self.init(count: c.decode(Int.self, forKey: .count), sum: c.decode(Double.self, forKey: .sum),
                      mean: c.decode(Double.self, forKey: .mean), minimum: c.decode(Double.self, forKey: .minimum),
                      maximum: c.decode(Double.self, forKey: .maximum), median: c.decode(Double.self, forKey: .median),
                      firstQuartile: c.decode(Double.self, forKey: .firstQuartile), thirdQuartile: c.decode(Double.self, forKey: .thirdQuartile),
                      populationVariance: populationVariance, sampleVariance: sampleVariance,
                      populationStandardDeviation: legacy ? populationVariance.map(sqrt) : populationSD,
                      sampleStandardDeviation: legacy ? sampleVariance.map(sqrt) : sampleSD,
                      notes: c.decodeIfPresent([String].self, forKey: .notes) ?? [])
    }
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
    /// Optional for serialized results from earlier builds. Every freshly
    /// calculated test carries both tails independently of its alternative.
    public let leftPValue: Double?
    public let rightPValue: Double?
    public let degreesOfFreedom: Double?
    public let standardError: Double?
    public let alternative: TestAlternative
    public let estimate: Double?
    public let nullValue: Double?
    public let confidenceInterval: ConfidenceInterval?
    public let method: String

    init(statistic: Double, distribution: Distribution, degreesOfFreedom: Double?, standardError: Double?,
         alternative: TestAlternative, estimate: Double?, nullValue: Double?,
         confidenceInterval: ConfidenceInterval?, method: String) throws {
        let left = try Statistics.pValue(statistic, distribution: distribution, alternative: .less)
        let right = try Statistics.pValue(statistic, distribution: distribution, alternative: .greater)
        switch alternative {
        case .less: pValue = left
        case .greater: pValue = right
        case .twoSided: pValue = try Statistics.pValue(statistic, distribution: distribution, alternative: .twoSided)
        }
        self.statistic = statistic
        leftPValue = left
        rightPValue = right
        self.degreesOfFreedom = degreesOfFreedom
        self.standardError = standardError
        self.alternative = alternative
        self.estimate = estimate
        self.nullValue = nullValue
        self.confidenceInterval = confidenceInterval
        self.method = method
    }
}

public enum Statistics {
    public static func summary(_ data: [Double]) throws -> StatisticalSummary {
        try validate(data)
        let exact = try ListStatistics.exactValues(data), moments = try ListStatistics.moments(exact)
        let quantiles = try ListStatistics.quantiles(exact, probabilities: [Rational(1).divided(by: 4), Rational(1).divided(by: 2), Rational(3).divided(by: 4)])
        var notes: [String] = []
        let populationVariance = try StatisticalRounding.optional(moments.populationVariance, name: "population variance", notes: &notes)
        let sampleVariance = try StatisticalRounding.optional(moments.sampleVariance, name: "sample variance", notes: &notes)
        let populationSD = try StatisticalRounding.optional(moments.populationVariance, name: "population standard deviation", squareRoot: true, notes: &notes)
        let sampleSD = try StatisticalRounding.optional(moments.sampleVariance, name: "sample standard deviation", squareRoot: true, notes: &notes)
        if data.count < 2 { notes.append("Sample variance and standard deviation require at least two observations.") }
        return try StatisticalSummary(count: data.count,
                                      sum: StatisticalRounding.required(moments.sum, name: "sum"),
                                      mean: StatisticalRounding.required(moments.mean, name: "mean"),
                                      minimum: data.min()!, maximum: data.max()!,
                                      median: StatisticalRounding.required(quantiles[1], name: "median"),
                                      firstQuartile: StatisticalRounding.required(quantiles[0], name: "first quartile"),
                                      thirdQuartile: StatisticalRounding.required(quantiles[2], name: "third quartile"),
                                      populationVariance: populationVariance, sampleVariance: sampleVariance,
                                      populationStandardDeviation: populationSD, sampleStandardDeviation: sampleSD, notes: notes)
    }

    /// Linear interpolation of the order statistics, h = (n - 1) p (Hyndman–Fan type 7).
    public static func quantile(_ data: [Double], probability: Double) throws -> Double {
        try validate(data)
        guard probability.isFinite, probability >= 0, probability <= 1 else { throw NumericsError.invalidArgument("Quantile probability must be between zero and one.") }
        let result = try ListStatistics.quantile(ListStatistics.exactValues(data), probability: Rational(exactBinary64: probability))
        return try StatisticalRounding.required(result, name: "quantile")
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
        try linearRegressionAnalysis(x: x, y: y).fit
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
            try Task.checkCancellation()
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
            let candidatePrediction: [Double]
            do { candidatePrediction = try prediction(candidate) }
            catch is CancellationError { throw CancellationError() }
            catch { damping *= 10; continue }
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
        try meanTest(MeanTestSample(observations: sample, populationStandardDeviation: populationStandardDeviation),
                     nullValue: populationMean, alternative: alternative, confidence: confidence)
    }

    public static func tTest(_ sample: [Double], populationMean: Double, alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try meanTest(MeanTestSample(observations: sample),
                     nullValue: populationMean, alternative: alternative, confidence: confidence)
    }

    public static func twoSampleTTest(_ first: [Double], _ second: [Double], nullDifference: Double = 0, equalVariances: Bool = false, alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try meanTest(MeanTestSample(observations: first), MeanTestSample(observations: second),
                     nullValue: nullDifference, equalVariances: equalVariances, alternative: alternative, confidence: confidence)
    }

    public static func pairedTTest(_ first: [Double], _ second: [Double], nullDifference: Double = 0, alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try validatePair(first, second)
        let differences = try zip(first, second).map { a, b -> Rational in
            try Task.checkCancellation()
            return try Rational(exactBinary64: a) - Rational(exactBinary64: b)
        }
        return try meanTest(MeanTestSample(values: differences),
                            nullValue: nullDifference, alternative: alternative, confidence: confidence)
    }

    public static func twoSampleZTest(_ first: [Double], _ second: [Double], firstPopulationSD: Double, secondPopulationSD: Double, nullDifference: Double = 0, alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try meanTest(MeanTestSample(observations: first, populationStandardDeviation: firstPopulationSD),
                     MeanTestSample(observations: second, populationStandardDeviation: secondPopulationSD),
                     nullValue: nullDifference, alternative: alternative, confidence: confidence)
    }

    public static func proportionZTest(successes: Int, trials: Int, nullProportion: Double, alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try validateProportion(successes: successes, trials: trials); try validateConfidence(confidence)
        guard nullProportion > 0, nullProportion < 1 else { throw NumericsError.invalidArgument("The null proportion must be strictly between zero and one.") }
        let n = Rational(Int64(trials)), p = try Rational(exactBinary64: nullProportion)
        let estimate = try Rational(Int64(successes)).divided(by: n)
        let variance = try (p * (1 - p)).divided(by: n)
        let (se, statistic) = try standardize(estimate: estimate, nullValue: nullProportion, variance: variance)
        return try HypothesisTestResult(statistic: statistic, distribution: .normal(mean: 0, standardDeviation: 1),
            degreesOfFreedom: nil, standardError: se, alternative: alternative,
            estimate: estimate.binary64(), nullValue: nullProportion,
            confidenceInterval: proportionInterval(successes: successes, trials: trials, confidence: confidence),
            method: "One-proportion normal approximation z test; Wilson confidence interval")
    }

    public static func twoProportionZTest(firstSuccesses: Int, firstTrials: Int, secondSuccesses: Int, secondTrials: Int, alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try twoProportionScoreTest(firstSuccesses: firstSuccesses, firstTrials: firstTrials, secondSuccesses: secondSuccesses, secondTrials: secondTrials, alternative: alternative, confidence: confidence)
    }

    public static func proportionInterval(successes: Int, trials: Int, confidence: Double = 0.95) throws -> ConfidenceInterval {
        try validateProportion(successes: successes, trials: trials); try validateConfidence(confidence)
        let n = Double(trials), k = Double(successes)
        let z = try -Distribution.normal(mean: 0, standardDeviation: 1).quantile((1 - confidence) / 2)
        guard z > 0 else { throw NumericsError.unsupported("The Wilson confidence level is unresolved at binary64 precision.") }
        // Wilson roots have product k^2 / (n * (n + z^2)). This form avoids
        // cancellation in the smaller root and preserves exact endpoints.
        let squared = z * z, divisor = n + squared
        let far = k + squared / 2 + z * sqrt(k * (Double(trials - successes) / n) + squared / 4)
        let lower = successes == 0 ? 0 : (k / n) * (k / far)
        let upper = successes == trials ? 1 : min(1, far / divisor)
        guard lower < upper, successes == 0 || lower < k / n, successes == trials || upper > k / n else {
            throw NumericsError.unsupported("The Wilson interval cannot be resolved at binary64 precision.")
        }
        return ConfidenceInterval(lower: lower, upper: upper, confidence: confidence, method: "Wilson score interval")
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
    static func validateConfidence(_ confidence: Double) throws {
        guard confidence > 0, confidence < 1 else { throw NumericsError.invalidArgument("Confidence must be strictly between zero and one.") }
    }
    private static func validateProportion(successes: Int, trials: Int) throws {
        guard trials > 0, successes >= 0, successes <= trials else { throw NumericsError.invalidArgument("Require 0 <= successes <= trials and trials > 0.") }
    }
    /// Recompute the selected tail from an actual score, including for
    /// diagrams. Two individually rounded subnormal tails can have a different
    /// sum from the two-sided probability rounded just once.
    public static func pValue(_ statistic: Double, distribution: Distribution, alternative: TestAlternative) throws -> Double {
        try Task.checkCancellation()
        let side: NativeInferenceTails.Side
        switch alternative { case .less: side = .left; case .greater: side = .right; case .twoSided: side = .twoSided }
        if statistic.isFinite {
            switch distribution {
            case .studentT(let degrees) where degrees >= 1 && degrees <= 0x1p64:
                return try NativeInferenceTails.probability(.studentT, score: statistic, degrees: degrees, side: side)
            case .chiSquared(let degrees) where degrees >= 1 && degrees <= 1024 && statistic >= 0:
                return try NativeInferenceTails.probability(.chiSquare, score: statistic, degrees: degrees, side: side)
            default: break
            }
        }
        switch alternative {
        case .less: return try distribution.cdf(statistic)
        case .greater: return try distribution.survival(statistic)
        case .twoSided:
            switch distribution {
            case .normal(let mean, _) where mean == 0: break
            case .studentT: break
            default: throw NumericsError.invalidArgument("Two-sided inference requires a symmetric null centered at zero.")
            }
            let tail = try distribution.cdf(-abs(statistic))
            if case .normal(let mean, let deviation) = distribution, statistic.isFinite, !tail.isNormal {
                return min(1, try NativeNormal.probability(-abs(statistic), mean: mean,
                    standardDeviation: deviation, multiplier: 2))
            }
            return min(1, 2 * tail)
        }
    }

    static func symmetricInterval(estimate: Double, standardError: Double, distribution: Distribution,
                                  confidence: Double, method: String,
                                  exactCenter: Rational? = nil, exactVariance: Rational? = nil) throws -> ConfidenceInterval {
        let tail = (1 - confidence) / 2
        let critical: Double
        if case .studentT(let df) = distribution, tail < 0.5, df == 1 {
            critical = confidence > 0.5 ? 1 / tan(tail * .pi) : tan(confidence * (.pi / 2))
        } else if case .studentT(let df) = distribution, tail < 0.5, df == 2 {
            critical = confidence * sqrt(2 / ((1 - confidence) * (1 + confidence)))
        } else { critical = try -distribution.quantile(tail) }
        let lower: Double, upper: Double, radius: Double
        if let exactCenter, let exactVariance {
            let z = try Rational(exactBinary64: critical)
            let radiusSquared = z * z * exactVariance
            radius = try projectInference(radiusSquared, name: "confidence radius", squareRoot: true)
            (lower, upper) = try confidenceBounds(center: exactCenter, radiusSquared: radiusSquared)
        } else {
            radius = critical * standardError
            lower = estimate - radius
            upper = estimate + radius
        }
        guard lower.isFinite, upper.isFinite else { throw NumericsError.nonFiniteResult }
        if standardError > 0 && (critical <= 0 || radius == 0 || lower >= estimate || upper <= estimate) {
            throw NumericsError.unsupported("This nonzero confidence interval cannot be resolved at the estimate's binary64 scale; change units or use higher precision.")
        }
        return ConfidenceInterval(lower: lower, upper: upper, confidence: confidence, method: method + "; two-sided")
    }
    private static func regressionResult(coefficients: [Double], predicted: [Double], observed: [Double], iterations: Int, converged: Bool, method: String) throws -> RegressionResult {
        let residuals = zip(observed, predicted).map { $0.0 - $0.1 }, squared = residuals.reduce(0) { $0 + $1 * $1 }
        let mean = try summary(observed).mean, total = observed.reduce(0) { $0 + pow($1 - mean, 2) }, df = observed.count - coefficients.count
        guard squared.isFinite else { throw NumericsError.nonFiniteResult }
        return RegressionResult(coefficients: coefficients, predicted: predicted, residuals: residuals, sumSquaredErrors: squared, rSquared: total > 0 ? 1 - squared / total : nil, residualStandardError: df > 0 ? sqrt(squared / Double(df)) : nil, iterations: iterations, converged: converged, method: method)
    }
}
