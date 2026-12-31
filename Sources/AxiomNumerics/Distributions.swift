import Foundation
import AxiomMath

/// Deterministic simulation generator; deliberately not a security primitive.
public struct SimulationRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    /// Open interval (0, 1), avoiding inverse-CDF endpoints.
    public mutating func uniform() -> Double { (Double(next() >> 12) + 0.5) / 4503599627370496.0 }
}

public enum Distribution: Codable, Sendable, Equatable {
    case normal(mean: Double, standardDeviation: Double)
    case studentT(degreesOfFreedom: Double)
    case studentTLocationScale(degreesOfFreedom: Double, location: Double, scale: Double)
    case chiSquared(degreesOfFreedom: Double)
    case uniform(minimum: Double, maximum: Double)
    case binomial(trials: Int, probability: Double)
    case poisson(rate: Double)
    /// Number of failures before the first success; support starts at zero.
    case geometric(probability: Double)
    case exponential(rate: Double)
    case gamma(shape: Double, scale: Double)
    case beta(alpha: Double, beta: Double)
    case f(numeratorDF: Double, denominatorDF: Double)
    case discrete(values: [Double], weights: [Double])

    public func validate() throws {
        func positive(_ x: Double) -> Bool { x.isFinite && x > 0 }
        func probability(_ x: Double) -> Bool { x.isFinite && x >= 0 && x <= 1 }
        let valid: Bool
        switch self {
        case .normal(let mean, let deviation): valid = mean.isFinite && positive(deviation)
        case .studentT(let degrees), .chiSquared(let degrees): valid = positive(degrees)
        case .studentTLocationScale(let degrees, let location, let scale): valid = positive(degrees) && location.isFinite && positive(scale)
        case .uniform(let a, let b): valid = a.isFinite && b.isFinite && a < b && (b - a).isFinite
        case .binomial(let trials, let p): valid = trials >= 0 && trials <= 10_000_000 && probability(p)
        case .poisson(let rate): valid = rate.isFinite && rate >= 0
        case .geometric(let p): valid = probability(p)
        case .exponential(let rate): valid = positive(rate)
        case .gamma(let shape, let scale): valid = positive(shape) && positive(scale)
        case .beta(let a, let b), .f(let a, let b): valid = positive(a) && positive(b)
        case .discrete(let values, let weights):
            valid = !values.isEmpty && values.count == weights.count && values.allSatisfy(\.isFinite) && weights.allSatisfy({ $0.isFinite && $0 >= 0 }) && weights.reduce(0, +) > 0 && weights.reduce(0, +).isFinite
        }
        guard valid else { throw NumericsError.invalidArgument("Invalid probability distribution parameters.") }
    }

    public func pdf(_ x: Double) throws -> Double {
        try validate()
        guard !x.isNaN else { throw NumericsError.invalidArgument("The argument cannot be NaN.") }
        if !x.isFinite { return 0 }
        let value = try density(x)
        guard value.isFinite, value >= 0 else { throw NumericsError.nonFiniteResult }
        return value
    }

    private func density(_ x: Double) throws -> Double {
        switch self {
        case .normal(let mean, let sd):
            let z = standardized(x, location: mean, scale: sd)
            let ordinary = exp(-0.5 * z * z) / sqrt(2 * .pi)
            // Keep the more accurate established single-division path when
            // its intermediate is normal. Only a lost/subnormal intermediate
            // needs the combined logarithmic scale.
            if ordinary.isNormal { return ordinary / sd }
            return exp(-0.5 * z * z - 0.5 * log(2 * .pi) - log(sd))
        case .studentT(let nu):
            return exp(studentLogDensity(logMagnitude: x == 0 ? -.infinity : log(abs(x)), degrees: nu))
        case .studentTLocationScale(let degrees, let location, let scale):
            let logScale = log(scale)
            let logMagnitude = absoluteDifferenceLog(x, location) - logScale
            return exp(studentLogDensity(logMagnitude: logMagnitude, degrees: degrees) - logScale)
        case .chiSquared(let nu): return try Distribution.gamma(shape: nu / 2, scale: 2).pdf(x)
        case .uniform(let a, let b): return x >= a && x <= b ? 1 / (b - a) : 0
        case .binomial(let n, let p):
            guard x >= 0, x <= Double(n), x.rounded(.down) == x else { return 0 }
            // These exact degree-zero/one forms avoid logGamma cancellation
            // and the log/exp round trip at a Bernoulli endpoint.
            if n == 0 { return 1 }
            if n == 1 { return x == 0 ? 1 - p : p }
            if p == 0 { return x == 0 ? 1 : 0 }; if p == 1 { return x == Double(n) ? 1 : 0 }
            return exp(SpecialFunctions.logGamma(Double(n) + 1) - SpecialFunctions.logGamma(x + 1) - SpecialFunctions.logGamma(Double(n) - x + 1) + x * log(p) + (Double(n) - x) * log1p(-p))
        case .poisson(let lambda):
            guard x >= 0, x.rounded(.down) == x else { return 0 }
            if lambda == 0 { return x == 0 ? 1 : 0 }
            return exp(x * log(lambda) - lambda - SpecialFunctions.logGamma(x + 1))
        case .geometric(let p):
            guard x >= 0, x.rounded(.down) == x else { return 0 }
            if p == 0 { return 0 }
            return p == 1 ? (x == 0 ? 1 : 0) : exp(log(p) + x * log1p(-p))
        case .exponential(let rate):
            if x < 0 { return 0 }
            if x == 0 { return rate }
            return exp(log(rate) - rate * x)
        case .gamma(let shape, let scale):
            if x < 0 { return 0 }
            if x == 0 {
                if shape < 1 { throw NumericsError.invalidArgument("This gamma density is unbounded at zero.") }
                return shape == 1 ? 1 / scale : 0
            }
            let scaled = x / scale
            if scaled == .infinity { return 0 }
            return exp((shape - 1) * (log(x) - log(scale)) - scaled - SpecialFunctions.logGamma(shape) - log(scale))
        case .beta(let a, let b):
            if x < 0 || x > 1 { return 0 }
            if x == 0 {
                if a < 1 { throw NumericsError.invalidArgument("This beta density is unbounded at zero.") }
                return a == 1 ? b : 0
            }
            if x == 1 {
                if b < 1 { throw NumericsError.invalidArgument("This beta density is unbounded at one.") }
                return b == 1 ? a : 0
            }
            return exp((a - 1) * log(x) + (b - 1) * log1p(-x) - SpecialFunctions.logBeta(a, b))
        case .f(let d1, let d2):
            if x < 0 { return 0 }
            if x == 0 {
                if d1 < 2 { throw NumericsError.invalidArgument("This F density is unbounded at zero.") }
                return d1 == 2 ? 1 : 0
            }
            let logRatio = log(d1) + log(x) - log(d2)
            // Rewrite the beta-density ratio before multiplying large shapes;
            // neither d1*x/d2 nor cancellation of a*logRatio is required.
            return exp(-weightedLogOnePlusExp(d1 / 2, -logRatio)
                       - weightedLogOnePlusExp(d2 / 2, logRatio)
                       - log(x) - SpecialFunctions.logBeta(d1 / 2, d2 / 2))
        case .discrete(let values, let weights):
            let total = weights.reduce(0, +)
            return zip(values, weights).filter { $0.0 == x }.reduce(0) { $0 + $1.1 } / total
        }
    }

    /// Log(abs(x-y)) without losing a finite logarithm when the subtraction
    /// overflows. Inputs are validated finite before density evaluation.
    private func absoluteDifferenceLog(_ x: Double, _ y: Double) -> Double {
        let difference = x - y
        if difference.isFinite { return difference == 0 ? -.infinity : log(abs(difference)) }
        let scale = max(abs(x), abs(y))
        return log(scale) + log(abs(x / scale - y / scale))
    }

    /// Compute weight*log(1+exp(t)) before any intermediate underflow. Below
    /// the normal exponent range, replacing log1p(exp(t)) by exp(t) has a
    /// relative correction smaller than the least normal binary64 value.
    private func weightedLogOnePlusExp(_ weight: Double, _ t: Double) -> Double {
        if t < log(Double.leastNormalMagnitude) { return exp(log(weight) + t) }
        let power = t > 0 ? t + log1p(exp(-t)) : log1p(exp(t))
        return weight * power
    }

    private func studentLogDensity(logMagnitude: Double, degrees: Double) -> Double {
        let logarithm = 2 * logMagnitude - log(degrees)
        return SpecialFunctions.studentTLogNormalizer(degrees)
            - weightedLogOnePlusExp(degrees / 2 + 0.5, logarithm)
    }

    public func cdf(_ x: Double) throws -> Double {
        try validate()
        guard !x.isNaN else { throw NumericsError.invalidArgument("The argument cannot be NaN.") }
        if x == -.infinity { return 0 }; if x == .infinity { return 1 }
        let result: Double
        switch self {
        case .normal(let mean, let sd):
            let ordinary = 0.5 * erfc(-standardized(x, location: mean, scale: sd) / sqrt(2))
            // Keep the established platform path in its normal range. Near
            // underflow, rounding erfc and then halving can lose a nonzero tail.
            result = ordinary.isNormal ? ordinary
                : try NativeNormal.probability(x, mean: mean, standardDeviation: sd)
        case .studentT(let nu):
            let tail = try studentTail(abs(x), degrees: nu)
            result = x > 0 ? 1 - tail : tail
        case .studentTLocationScale(let degrees, let location, let scale): result = try Distribution.studentT(degreesOfFreedom: degrees).cdf(standardized(x, location: location, scale: scale))
        case .chiSquared(let nu): result = x <= 0 ? 0 : try SpecialFunctions.regularizedGammaP(nu / 2, x / 2)
        case .uniform(let a, let b): result = x <= a ? 0 : x >= b ? 1 : (x - a) / (b - a)
        case .binomial(let n, let p):
            if x < 0 { return 0 }; if x >= Double(n) { return 1 }
            if p == 0 { return 1 }; if p == 1 { return 0 }
            let k = floor(x)
            result = try SpecialFunctions.regularizedBeta(1 - p, a: Double(n) - k, b: k + 1)
        case .poisson(let lambda):
            if x < 0 { return 0 }; if lambda == 0 { return 1 }
            result = try SpecialFunctions.regularizedGammaQ(floor(x) + 1, lambda)
        case .geometric(let p): result = x < 0 || p == 0 ? 0 : (p == 1 ? 1 : -expm1((floor(x) + 1) * log1p(-p)))
        case .exponential(let rate): result = x <= 0 ? 0 : -expm1(-rate * x)
        case .gamma(let shape, let scale): result = x <= 0 ? 0 : x / scale == .infinity ? 1 : try SpecialFunctions.regularizedGammaP(shape, x / scale)
        case .beta(let a, let b): result = x <= 0 ? 0 : x >= 1 ? 1 : try SpecialFunctions.regularizedBeta(x, a: a, b: b)
        case .f(let d1, let d2):
            if x <= 0 { return 0 }
            // Logistic evaluation of d1*x/(d1*x+d2) avoids inf/inf in the tail.
            let logarithm = log(d1) + log(x) - log(d2)
            let ratio = logarithm >= 0 ? 1 / (1 + exp(-logarithm)) : exp(logarithm) / (1 + exp(logarithm))
            result = try SpecialFunctions.regularizedBeta(ratio, a: d1 / 2, b: d2 / 2)
        case .discrete(let values, let weights): result = zip(values, weights).filter { $0.0 <= x }.reduce(0) { $0 + $1.1 } / weights.reduce(0, +)
        }
        guard result.isFinite else { throw NumericsError.nonFiniteResult }
        return min(1, max(0, result))
    }

    /// P(X > x). Discrete equality is intentionally excluded; cdf(x) is P(X <= x).
    /// Complementary beta/gamma functions and erfc compute a small right tail
    /// directly, instead of subtracting a rounded CDF from one.
    public func survival(_ x: Double) throws -> Double {
        try validate()
        guard !x.isNaN else { throw NumericsError.invalidArgument("The argument cannot be NaN.") }
        if x == -.infinity { return 1 }; if x == .infinity { return 0 }
        let result: Double
        switch self {
        case .normal(let mean, let deviation):
            let ordinary = 0.5 * erfc(standardized(x, location: mean, scale: deviation) / sqrt(2))
            result = ordinary.isNormal ? ordinary
                : try NativeNormal.probability(x, mean: mean, standardDeviation: deviation, upperTail: true)
        case .studentT(let degrees):
            let tail = try studentTail(abs(x), degrees: degrees)
            result = x >= 0 ? tail : 1 - tail
        case .studentTLocationScale(let degrees, let location, let scale):
            result = try Distribution.studentT(degreesOfFreedom: degrees).survival(standardized(x, location: location, scale: scale))
        case .chiSquared(let degrees): result = x <= 0 ? 1 : try SpecialFunctions.regularizedGammaQ(degrees / 2, x / 2)
        case .uniform(let lower, let upper): result = x <= lower ? 1 : x >= upper ? 0 : (upper - x) / (upper - lower)
        case .binomial(let count, let probability):
            if x < 0 { return 1 }; if x >= Double(count) { return 0 }
            if probability == 0 { return 0 }; if probability == 1 { return 1 }
            let k = floor(x)
            result = try SpecialFunctions.regularizedBeta(probability, a: k + 1, b: Double(count) - k)
        case .poisson(let rate):
            if x < 0 { return 1 }; if rate == 0 { return 0 }
            result = try SpecialFunctions.regularizedGammaP(floor(x) + 1, rate)
        case .geometric(let probability):
            result = x < 0 || probability == 0 ? 1 : probability == 1 ? 0 : exp((floor(x) + 1) * log1p(-probability))
        case .exponential(let rate): result = x <= 0 ? 1 : exp(-rate * x)
        case .gamma(let shape, let scale):
            result = x <= 0 ? 1 : x / scale == .infinity ? 0 : try SpecialFunctions.regularizedGammaQ(shape, x / scale)
        case .beta(let a, let b): result = x <= 0 ? 1 : x >= 1 ? 0 : try SpecialFunctions.regularizedBetaComplement(x, a: a, b: b)
        case .f(let first, let second):
            if x <= 0 { return 1 }
            let logarithm = log(first) + log(x) - log(second)
            // Compute the reciprocal logistic argument, which remains small
            // and nonzero when the CDF's argument has rounded to one.
            let reciprocal = logarithm >= 0 ? exp(-logarithm) / (1 + exp(-logarithm)) : 1 / (1 + exp(logarithm))
            result = try SpecialFunctions.regularizedBeta(reciprocal, a: second / 2, b: first / 2)
        case .discrete(let values, let weights):
            result = zip(values, weights).filter { $0.0 > x }.reduce(0) { $0 + $1.1 } / weights.reduce(0, +)
        }
        guard result.isFinite else { throw NumericsError.nonFiniteResult }
        return min(1, max(0, result))
    }

    public func probability(from lower: Double, through upper: Double) throws -> Double {
        guard lower <= upper else { throw NumericsError.invalidArgument("The lower bound must not exceed the upper bound.") }
        try validate()
        if lower == upper && !lower.isFinite { return 0 }
        switch self {
        case .binomial(let count, _):
            return try integerInterval(first: ceil(max(0, lower)), last: floor(min(Double(count), upper)))
        case .poisson:
            return try integerInterval(first: ceil(max(0, lower)), last: floor(upper))
        case .geometric(let probability):
            let first = ceil(max(0, lower)), last = floor(upper)
            if first > last { return 0 }
            if probability == 0 { return last == .infinity ? 1 : 0 }
            if probability == 1 { return first == 0 ? 1 : 0 }
            let logarithm = log1p(-probability), tail = exp(first * logarithm)
            return last == .infinity ? tail : tail * -expm1((last - first + 1) * logarithm)
        case .discrete(let values, let weights):
            return zip(values, weights).filter { $0.0 >= lower && $0.0 <= upper }.reduce(0) { $0 + $1.1 } / weights.reduce(0, +)
        case .uniform(let a, let b): return max(0, min(b, upper) - max(a, lower)) / (b - a)
        case .exponential(let rate):
            if upper <= 0 { return 0 }
            let first = max(0, lower)
            if upper == .infinity { return exp(-rate * first) }
            return exp(-rate * first) * -expm1(-rate * (upper - first))
        case .normal(let mean, let deviation):
            if lower == upper { return 0 }
            let a = standardized(lower, location: mean, scale: deviation), b = standardized(upper, location: mean, scale: deviation)
            let midpoint = a / 2 + b / 2
            let rawWidth = upper - lower
            let width = rawWidth.isFinite ? rawWidth / deviation : b - a
            if midpoint.isFinite, width > 0, width <= 0.01 / max(1, abs(midpoint)) {
                return normalShortInterval(midpoint: midpoint, width: width)
            }
            return try intervalDifference(lower: lower, upper: upper)
        default:
            if lower == upper { return 0 }
            return try intervalDifference(lower: lower, upper: upper)
        }
    }

    private func integerInterval(first: Double, last: Double) throws -> Double {
        if first > last { return 0 }
        if first == last { return try pdf(first) }
        let excluded = first - 1
        guard excluded != first || !first.isFinite else { throw NumericsError.unsupported("The discrete interval's lower inclusive boundary exceeds binary64's unit-integer resolution.") }
        return try intervalDifference(lower: excluded, upper: last)
    }

    private func intervalDifference(lower: Double, upper: Double) throws -> Double {
        let lowerCDF = try cdf(lower)
        let result: Double
        if lowerCDF >= 0.5 { result = try survival(lower) - survival(upper) }
        else { result = try cdf(upper) - lowerCDF }
        guard result.isFinite, result >= 0 else { throw NumericsError.notConverged("The interval probability could not be resolved at binary64 precision.") }
        return min(1, result)
    }

    /// Eight-point Gaussian quadrature is used only on a short standardized
    /// interval: |midpoint|*width <= 0.01 and width <= 0.01. Scaling out the
    /// midpoint density prevents narrow central intervals from subtracting
    /// two indistinguishable CDFs, and preserves small representable masses.
    private func normalShortInterval(midpoint: Double, width: Double) -> Double {
        let nodes = [0.1834346424956498, 0.5255324099163290, 0.7966664774136267, 0.9602898564975363]
        let weights = [0.3626837833783620, 0.3137066458778873, 0.2223810344533745, 0.1012285362903763]
        var average = 0.0
        for index in nodes.indices {
            let offset = width / 2 * nodes[index]
            let first = exp(-midpoint * offset - 0.5 * offset * offset)
            let second = exp(midpoint * offset - 0.5 * offset * offset)
            average += weights[index] * (first + second) / 2
        }
        return exp(-0.5 * midpoint * midpoint - 0.5 * log(2 * .pi) + log(width)) * average
    }

    private func studentTail(_ magnitude: Double, degrees: Double) throws -> Double {
        if magnitude == 0 { return 0.5 }
        if degrees == 1 { return atan2(1, magnitude) / .pi }
        if degrees == 2 {
            let length = hypot(magnitude, sqrt(2))
            return (1 / length) / (length + magnitude)
        }
        if degrees >= 1e8 {
            if magnitude <= 40 { return studentLargeDegreeTail(magnitude, degrees: degrees) }
            // From the beta integral, I_z(a,1/2) <= z^a /
            // (a B(a,1/2) sqrt(1-z)). Return zero only if this upper
            // bound is below half the least representable positive value.
            let logarithm = 2 * log(magnitude) - log(degrees)
            let denominator = logarithm > 0 ? logarithm + log1p(exp(-logarithm)) : log1p(exp(logarithm))
            let a = degrees / 2
            let bound = -a * denominator - log(a) - SpecialFunctions.logBeta(a, 0.5) - 0.5 * (logarithm - denominator) - log(2)
            if bound < log(Double.leastNonzeroMagnitude) - log(2) { return 0 }
        }
        let logT = log(magnitude) - 0.5 * log(degrees)
        if logT <= 0 {
            let squared = exp(2 * logT)
            return 0.5 * (try SpecialFunctions.regularizedBetaComplement(squared / (1 + squared), a: 0.5, b: degrees / 2))
        }
        let reciprocalSquared = exp(-2 * logT)
        if reciprocalSquared < 1e-15 {
            // DLMF 8.17.7: for b=1/2 the relative omitted term is <= z/2.
            let a = degrees / 2, logZ = -2 * logT - log1p(reciprocalSquared)
            return exp(a * logZ - log(a) - SpecialFunctions.logBeta(a, 0.5) - log(2))
        }
        return 0.5 * (try SpecialFunctions.regularizedBeta(reciprocalSquared / (1 + reciprocalSquared), a: degrees / 2, b: 0.5))
    }

    /// Large-nu expansion obtained by expanding the Student density using
    /// DLMF 5.11.8 and integrating its even Gaussian moments. Six corrections
    /// are retained only for nu >= 1e8 and 0 <= x <= 40; x^4/(4 nu) <= 0.0064.
    /// This avoids forming 1 - x^2/nu when the latter rounds to one.
    private func studentLargeDegreeTail(_ x: Double, degrees: Double) -> Double {
        let polynomials: [[Double]] = [
            [1, 1], [-3, -5, -7, 3], [-15, -3, 6, 14, -11, 1],
            [945, 915, -213, -939, -2141, 2225, -375, 15],
            [17955, 5355, 180, 1140, 2490, 5994, -7516, 1764, -133, 3],
            [-2463615, -2329425, 129465, 263115, -384150, -876282, -2253390, 3237542, -946043, 101115, -4347, 63]
        ]
        let denominators = [4.0, 96, 384, 92160, 368640, 185794560]
        let squared = x * x, inverse = 1 / degrees
        var power = inverse, correction = 0.0
        for order in polynomials.indices {
            var polynomial = 0.0
            for coefficient in polynomials[order].reversed() { polynomial = polynomial * squared + coefficient }
            correction += x * polynomial / denominators[order] * power
            power *= inverse
        }
        return 0.5 * erfc(x / sqrt(2)) + exp(-0.5 * squared) / sqrt(2 * .pi) * correction
    }

    /// Generalized inverse CDF. Unbounded endpoint quantiles throw, rather than encode infinity in JSON.
    public func quantile(_ p: Double) throws -> Double {
        try validate()
        guard p.isFinite, p >= 0, p <= 1 else { throw NumericsError.invalidArgument("Probability must be between zero and one.") }
        switch self {
        case .uniform(let a, let b): return a * (1 - p) + b * p
        case .discrete(let values, let weights):
            let ordered = zip(values, weights).filter { $0.1 > 0 }.sorted { $0.0 < $1.0 }
            let target = p * weights.reduce(0, +)
            var cumulative = 0.0
            for item in ordered { cumulative += item.1; if cumulative >= target { return item.0 } }
            return ordered.last!.0
        case .binomial(let n, let probability):
            if probability == 0 { return 0 }; if probability == 1 { return Double(n) }
            if p == 0 { return 0 }; if p == 1 { return Double(n) }
            var low = 0, high = n
            while low < high { let mid = low + (high - low) / 2; if try cdf(Double(mid)) >= p { high = mid } else { low = mid + 1 } }
            return Double(low)
        case .geometric(let probability):
            if p == 0 || probability == 1 { return 0 }
            if probability == 0 { throw NumericsError.invalidArgument("With zero success probability, the first success never occurs and positive quantiles are unbounded.") }
            if p == 1 { throw NumericsError.invalidArgument("The quantile at probability one is unbounded.") }
            let value = max(0, ceil(log1p(-p) / log1p(-probability)) - 1)
            guard value.isFinite, value <= 9_007_199_254_740_991 else { throw NumericsError.unsupported("This geometric quantile exceeds binary64's exact integer range.") }
            return value
        case .exponential(let rate):
            if p == 1 { throw NumericsError.invalidArgument("The quantile at probability one is unbounded.") }
            return try finiteQuantile(-log1p(-p) / rate)
        case .beta:
            if p == 0 { return 0 }; if p == 1 { return 1 }
        case .poisson(let rate):
            if rate == 0 || p == 0 { return 0 }
            if p == 1 { throw NumericsError.invalidArgument("The quantile at probability one is unbounded.") }
            let initial = max(1, ceil(rate + 10 * sqrt(rate) + 10)), largest = 9_007_199_254_740_991.0
            guard initial.isFinite, initial <= largest else { throw NumericsError.unsupported("This Poisson quantile cannot be bracketed within binary64's exact integer range.") }
            var lo = 0, hi = Int(initial)
            while try cdf(Double(hi)) < p {
                let next = Double(hi) * 2
                guard next <= largest else { throw NumericsError.notConverged("Could not bracket the discrete quantile within binary64's exact integer range.") }
                hi = Int(next)
            }
            while lo < hi { let mid = lo + (hi - lo) / 2; if try cdf(Double(mid)) >= p { hi = mid } else { lo = mid + 1 } }
            return Double(lo)
        case .chiSquared(let degrees): return try Distribution.gamma(shape: degrees / 2, scale: 2).quantile(p)
        case .gamma(let shape, let scale):
            if p == 0 { return 0 }
            if p == 1 { throw NumericsError.invalidArgument("The quantile at probability one is unbounded.") }
            if scale != 1 { return try finiteQuantile(scale * Distribution.gamma(shape: shape, scale: 1).quantile(p)) }
        case .f:
            if p == 0 { return 0 }
            if p == 1 { throw NumericsError.invalidArgument("The quantile at probability one is unbounded.") }
        case .studentTLocationScale(let degrees, let location, let scale):
            return try finiteQuantile(location + scale * Distribution.studentT(degreesOfFreedom: degrees).quantile(p))
        case .normal(let mean, let deviation):
            if p == 0 || p == 1 { throw NumericsError.invalidArgument("Endpoint quantiles for this distribution are unbounded.") }
            if p == 0.5 { return mean }
            // The mature inverse-complementary-error-function ball retains the
            // probability before a CDF can round to one or a subnormal plateau.
            // Apply location/scale to the enclosure, not an already rounded
            // standard quantile; the final finite-range policy is unchanged.
            return try finiteQuantile(NativeNormal.quantile(p, mean: mean, standardDeviation: deviation))
        case .studentT:
            if p == 0 || p == 1 { throw NumericsError.invalidArgument("Endpoint quantiles for this distribution are unbounded.") }
            if p == 0.5 { return 0 }
        }
        var lower = -1.0, upper = 1.0
        if case .beta = self { lower = 0; upper = 1 }
        else {
            for _ in 0..<1024 {
                if try cdf(lower) <= p { break }; lower *= 2
                guard lower.isFinite else { throw NumericsError.notConverged("Could not bracket the quantile.") }
            }
            for _ in 0..<1024 {
                if try cdf(upper) >= p { break }; upper *= 2
                guard upper.isFinite else { throw NumericsError.notConverged("Could not bracket the quantile.") }
            }
        }
        // Binary64 spans more than 1000 binary exponents. An absolute 1e-13
        // stopping rule gives completely wrong quantiles for tiny positive tails.
        for _ in 0..<1100 {
            let mid = lower / 2 + upper / 2
            if mid == lower || mid == upper { return mid }
            if try cdf(mid) < p { lower = mid } else { upper = mid }
            if upper - lower <= 2e-13 * max(Double.leastNonzeroMagnitude, abs(mid)) { break }
        }
        return lower / 2 + upper / 2
    }

    private func standardized(_ x: Double, location: Double, scale: Double) -> Double {
        let difference = x - location
        return difference.isFinite ? difference / scale : x / scale - location / scale
    }
    private func finiteQuantile(_ value: Double) throws -> Double {
        guard value.isFinite else { throw NumericsError.nonFiniteResult }
        return value
    }

    public func sample(count: Int, seed: UInt64) throws -> [Double] {
        guard count >= 0, count <= 1_000_000 else { throw NumericsError.invalidArgument("Sample count must be between 0 and 1,000,000.") }
        try validate()
        var generator = SimulationRandom(seed: seed)
        return try (0..<count).map { _ in try Task.checkCancellation(); return try quantile(generator.uniform()) }
    }

    /// Calculator-compatible PDF notation rounds discrete inputs to the nearest
    /// integer, with ties away from zero. `pdf` itself preserves exact support.
    public func pdfRounded(_ x: Double) throws -> Double {
        switch self {
        case .binomial, .poisson, .geometric, .discrete: return try pdf(x.rounded(.toNearestOrAwayFromZero))
        default: return try pdf(x)
        }
    }

    public func summary() throws -> DistributionSummary {
        try validate()
        try Task.checkCancellation()
        // These existing closed forms use the exact values of the supplied
        // binary64 parameters. GMP retains intermediate range; MPFR performs
        // the final rounding and takes sqrt before any variance is narrowed.
        let mean: Rational?, variance: Rational?
        var notes: [String] = []
        func exact(_ value: Double) throws -> Rational { try Rational(exactBinary64: value) }
        switch self {
        case .normal(let location, let sd):
            mean = try exact(location); let scale = try exact(sd); variance = scale * scale
        case .studentT(let degrees):
            let d = try exact(degrees)
            mean = degrees > 1 ? 0 : nil; variance = degrees > 2 ? try d.divided(by: d - 2) : nil
            if degrees <= 1 { notes.append("Mean is undefined for degrees of freedom <= 1.") }
            if degrees <= 2 { notes.append("Variance is not finite for degrees of freedom <= 2.") }
        case .studentTLocationScale(let degrees, let location, let scale):
            let d = try exact(degrees), s = try exact(scale)
            mean = degrees > 1 ? try exact(location) : nil
            variance = degrees > 2 ? try (d * s * s).divided(by: d - 2) : nil
            if degrees <= 1 { notes.append("Mean is undefined for degrees of freedom <= 1.") }
            if degrees <= 2 { notes.append("Variance is not finite for degrees of freedom <= 2.") }
        case .chiSquared(let degrees): let d = try exact(degrees); mean = d; variance = 2 * d
        case .uniform(let a, let b):
            let lower = try exact(a), upper = try exact(b), width = upper - lower
            mean = try (lower + upper).divided(by: 2); variance = try (width * width).divided(by: 12)
        case .binomial(let n, let p):
            let trials = Rational(Int64(n)), probability = try exact(p)
            mean = trials * probability; variance = trials * probability * (1 - probability)
        case .poisson(let rate): mean = try exact(rate); variance = mean
        case .geometric(let p):
            let probability = try exact(p)
            mean = p > 0 ? try (1 - probability).divided(by: probability) : nil
            variance = p > 0 ? try (1 - probability).divided(by: probability * probability) : nil
            if p == 0 { notes.append("Zero success probability places all mass at infinity; no finite mean, median or variance.") }
        case .exponential(let rate):
            let r = try exact(rate); mean = try Rational(1).divided(by: r)
            variance = try Rational(1).divided(by: r * r)
        case .gamma(let shape, let scale):
            let k = try exact(shape), theta = try exact(scale)
            mean = k * theta; variance = k * theta * theta
        case .beta(let a, let b):
            let alpha = try exact(a), beta = try exact(b), sum = alpha + beta
            mean = try alpha.divided(by: sum)
            variance = try (alpha * beta).divided(by: sum * sum * (sum + 1))
        case .f(let d1, let d2):
            let numeratorDF = try exact(d1), denominatorDF = try exact(d2), shifted = denominatorDF - 2
            mean = d2 > 2 ? try denominatorDF.divided(by: shifted) : nil
            variance = d2 > 4 ? try (2 * denominatorDF * denominatorDF * (numeratorDF + denominatorDF - 2))
                .divided(by: numeratorDF * shifted * shifted * (denominatorDF - 4)) : nil
            if d2 <= 2 { notes.append("Mean is not finite for denominator degrees of freedom <= 2.") }
            if d2 <= 4 { notes.append("Variance is not finite for denominator degrees of freedom <= 4.") }
        case .discrete(let values, let weights):
            // Arbitrary weighted data retain the existing accumulation path;
            // this change is limited to bounded closed-form distribution moments.
            let total = weights.reduce(0,+), center = zip(values, weights).reduce(0) { $0 + $1.0 * ($1.1 / total) }
            let spread = zip(values, weights).reduce(0) { $0 + pow($1.0 - center, 2) * ($1.1 / total) }
            let finiteMean = center.isFinite ? center : nil, finiteVariance = spread.isFinite ? spread : nil
            if finiteMean == nil || finiteVariance == nil { notes.append("A moment overflowed binary64 and is omitted.") }
            return DistributionSummary(mean: finiteMean, median: try summaryMedian(), variance: finiteVariance,
                                       standardDeviation: finiteVariance.map(sqrt), notes: notes)
        }
        let roundedMean = try roundedSummaryMoment(mean, name: "mean", notes: &notes)
        let roundedVariance = try roundedSummaryMoment(variance, name: "variance", notes: &notes)
        let deviation = try roundedSummaryMoment(variance, name: "standard deviation", squareRoot: true, notes: &notes)
        return DistributionSummary(mean: roundedMean, median: try summaryMedian(), variance: roundedVariance,
                                   standardDeviation: deviation, notes: notes)
    }

    private func summaryMedian() throws -> Double? {
        do { return try quantile(0.5) }
        catch is CancellationError { throw CancellationError() }
        catch { return nil }
    }
}

private func roundedSummaryMoment(_ exact: Rational?, name: String, squareRoot: Bool = false,
                                  notes: inout [String]) throws -> Double? {
    if squareRoot, let exact, exact < 0 { throw NumericsError.nonFiniteResult }
    return try StatisticalRounding.optional(exact, name: name, squareRoot: squareRoot, notes: &notes)
}

public struct DistributionSummary: Codable, Sendable {
    public let mean: Double?
    public let median: Double?
    public let variance: Double?
    public let standardDeviation: Double?
    public let notes: [String]
}

/// Original implementations of standard Lanczos, continued-fraction and series formulas.
public enum SpecialFunctions {
    public static func logGamma(_ z: Double) -> Double {
        let coefficients: [Double] = [676.5203681218851, -1259.1392167224028, 771.32342877765313, -176.61502916214059, 12.507343278686905, -0.13857109526572012, 9.984369578019572e-6, 1.5056327351493116e-7]
        if z < 0.5 { return log(.pi) - log(sin(.pi * z)) - logGamma(1 - z) }
        let shifted = z - 1
        var sum = 0.99999999999980993
        for (i, coefficient) in coefficients.enumerated() { sum += coefficient / (shifted + Double(i) + 1) }
        let t = shifted + 7.5
        return 0.5 * log(2 * .pi) + (shifted + 0.5) * log(t) - t + log(sum)
    }
    public static func logBeta(_ a: Double, _ b: Double) -> Double {
        if a == 1 { return -log(b) }; if b == 1 { return -log(a) }
        let smaller = min(a, b), larger = max(a, b)
        if smaller == 0.5 && larger >= 64 {
            // Bernoulli-polynomial gamma-ratio expansion, DLMF 5.11.8.
            // Through 1/a^7; the next term at a=64 is below 1e-19.
            return 0.5 * (log(.pi) - log(larger)) + halfBetaCorrection(larger)
        }
        return logGamma(a) + logGamma(b) - logGamma(a + b)
    }

    private static func halfBetaCorrection(_ a: Double) -> Double {
        let inverse = 1 / a, squared = inverse * inverse
        return inverse * (1.0 / 8 + squared * (-1.0 / 192 + squared * (1.0 / 640 - squared * 17.0 / 14336)))
    }
    static func studentTLogNormalizer(_ degrees: Double) -> Double {
        if degrees >= 128 { return -0.5 * log(2 * .pi) - halfBetaCorrection(degrees / 2) }
        if degrees < 1 {
            // Gamma(z)=Gamma(1+z)/z keeps degrees/2 out of the denominator
            // when the positive degree itself is a representable subnormal.
            return logGamma(0.5 + degrees / 2) - logGamma(1 + degrees / 2)
                + 0.5 * log(degrees) - log(2) - 0.5 * log(.pi)
        }
        return -logBeta(degrees / 2, 0.5) - 0.5 * log(degrees)
    }

    public static func regularizedBeta(_ x: Double, a: Double, b: Double) throws -> Double {
        guard a > 0, b > 0, a.isFinite, b.isFinite, x >= 0, x <= 1 else { throw NumericsError.invalidArgument("Incomplete beta requires positive parameters and 0 <= x <= 1.") }
        if x == 0 { return 0 }; if x == 1 { return 1 }
        if b == 1 { return exp(a * log(x)) }
        if a == 1 { return -expm1(b * log1p(-x)) }
        let factor = exp(a * log(x) + b * log1p(-x) - logBeta(a, b))
        if x < (a + 1) / (a + b + 2) { return try checkedProbability(factor * betaFraction(x, a: a, b: b) / a) }
        return try checkedProbability(1 - factor * betaFraction(1 - x, a: b, b: a) / b)
    }

    /// 1 - I_x(a,b), evaluated on the complementary branch directly.
    /// The symmetry relation is DLMF 8.17.4; binomial tails use 8.17.5.
    public static func regularizedBetaComplement(_ x: Double, a: Double, b: Double) throws -> Double {
        guard a > 0, b > 0, a.isFinite, b.isFinite, x >= 0, x <= 1 else { throw NumericsError.invalidArgument("Incomplete beta requires positive parameters and 0 <= x <= 1.") }
        if x == 0 { return 1 }; if x == 1 { return 0 }
        if b == 1 { return -expm1(a * log(x)) }
        if a == 1 { return exp(b * log1p(-x)) }
        let logarithm = a * log(x) + b * log1p(-x) - logBeta(a, b)
        if x >= (a + 1) / (a + b + 2) {
            let fraction = try betaFraction(1 - x, a: b, b: a)
            return try checkedProbability(exp(logarithm + log(fraction) - log(b)))
        }
        let fraction = try betaFraction(x, a: a, b: b)
        return try checkedProbability(-expm1(logarithm + log(fraction) - log(a)))
    }

    private static func betaFraction(_ x: Double, a: Double, b: Double) throws -> Double {
        let tiny = 1e-300
        func nonzero(_ value: Double) -> Double { abs(value) < tiny ? (value < 0 ? -tiny : tiny) : value }
        var c = 1.0, d = 1 / nonzero(1 - (a + b) * x / (a + 1)), result = 0.0
        result = d
        for m in 1...10000 {
            if m % 64 == 0 { try Task.checkCancellation() }
            let k = Double(m), twice = 2 * k
            let first = k * (b - k) * x / ((a + twice - 1) * (a + twice))
            d = 1 / nonzero(1 + first * d); c = nonzero(1 + first / c); result *= d * c
            let second = -(a + k) * (a + b + k) * x / ((a + twice) * (a + twice + 1))
            d = 1 / nonzero(1 + second * d); c = nonzero(1 + second / c)
            let delta = d * c; result *= delta
            if abs(delta - 1) < 3e-14 { return result }
        }
        throw NumericsError.notConverged("Incomplete beta continued fraction did not converge.")
    }

    public static func regularizedGammaP(_ a: Double, _ x: Double) throws -> Double {
        guard a > 0, a.isFinite, x >= 0, x.isFinite else { throw NumericsError.invalidArgument("Incomplete gamma requires finite a > 0 and x >= 0.") }
        if x == 0 { return 0 }
        if x >= a + 1 { return try 1 - gammaQFraction(a, x) }
        return try gammaPSeries(a, x)
    }
    public static func regularizedGammaQ(_ a: Double, _ x: Double) throws -> Double {
        guard a > 0, a.isFinite, x >= 0, x.isFinite else { throw NumericsError.invalidArgument("Incomplete gamma requires finite a > 0 and x >= 0.") }
        if x == 0 { return 1 }
        if x < a + 1 {
            let lower = try gammaPSeries(a, x)
            if lower <= 0.9 { return 1 - lower }
            return x <= 1 ? try gammaUpperSmallArgument(a, x) : try gammaQFraction(a, x)
        }
        return try gammaQFraction(a, x)
    }
    private static func gammaPSeries(_ a: Double, _ x: Double) throws -> Double {
        var term = 1.0, sum = term
        for n in 1...100000 {
            if n % 64 == 0 { try Task.checkCancellation() }
            term *= x / (a + Double(n)); sum += term
            if abs(term) <= abs(sum) * 3e-14 { return try checkedProbability(exp(log(sum) - x + a * log(x) - logGammaOnePlus(a))) }
        }
        throw NumericsError.notConverged("Incomplete gamma series did not converge.")
    }

    /// Q(a,x) at small x when P is nearly one: isolate the k=0 term in
    /// the alternating incomplete-gamma series (DLMF 8.7.3) using expm1.
    private static func gammaUpperSmallArgument(_ a: Double, _ x: Double) throws -> Double {
        let leadingLog = a * log(x) - logGammaOnePlus(a)
        var power = 1.0, sum = 0.0
        for k in 1...10000 {
            if k % 64 == 0 { try Task.checkCancellation() }
            power *= -x / Double(k)
            let term = power / (a + Double(k)); sum += term
            if abs(term) <= max(Double.leastNonzeroMagnitude, abs(sum)) * 3e-15 {
                return try checkedProbability(-expm1(leadingLog) - exp(leadingLog + log(a)) * sum)
            }
        }
        throw NumericsError.notConverged("Complementary gamma series did not converge.")
    }

    private static func logGammaOnePlus(_ a: Double) -> Double {
        if a >= 0.01 { return logGamma(a + 1) }
        // Taylor coefficients zeta(n)/n, n=2...10; the neglected term
        // is below 1e-23 at |a|<0.01 (DLMF 5.7.3).
        let coefficients = [-0.5772156649015328606, 0.8224670334241132182, -0.4006856343865314285,
                            0.2705808084277845479, -0.2073855510286739853, 0.1695571769974081899,
                            -0.1440498967688461181, 0.1255096695247430424, -0.1113342658695646905, 0.1000994575127818085]
        var polynomial = 0.0
        for coefficient in coefficients.reversed() { polynomial = polynomial * a + coefficient }
        return a * polynomial
    }
    private static func gammaQFraction(_ a: Double, _ x: Double) throws -> Double {
        let tiny = 1e-300
        func nonzero(_ value: Double) -> Double { abs(value) < tiny ? (value < 0 ? -tiny : tiny) : value }
        var b = x + 1 - a, c = 1 / tiny, d = 1 / nonzero(b), result = 0.0
        result = d
        for i in 1...100000 {
            if i % 64 == 0 { try Task.checkCancellation() }
            let index = Double(i), numerator = -index * (index - a)
            b += 2; d = 1 / nonzero(numerator * d + b); c = nonzero(b + numerator / c)
            let delta = d * c; result *= delta
            if abs(delta - 1) <= 3e-14 { return try checkedProbability(exp(-x + a * log(x) - logGamma(a)) * result) }
        }
        throw NumericsError.notConverged("Incomplete gamma continued fraction did not converge.")
    }

    private static func checkedProbability(_ value: Double) throws -> Double {
        guard value.isFinite else { throw NumericsError.nonFiniteResult }
        return min(1, max(0, value))
    }
}
