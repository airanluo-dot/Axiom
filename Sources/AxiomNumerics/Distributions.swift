import Foundation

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
        switch self {
        case .normal(let mean, let sd):
            let z = (x - mean) / sd
            return exp(-0.5 * z * z) / (sd * sqrt(2 * .pi))
        case .studentT(let nu):
            return exp(SpecialFunctions.logGamma((nu + 1) / 2) - SpecialFunctions.logGamma(nu / 2) - 0.5 * log(nu * .pi) - (nu + 1) / 2 * log1p(x * x / nu))
        case .studentTLocationScale(let degrees, let location, let scale): return try Distribution.studentT(degreesOfFreedom: degrees).pdf((x - location) / scale) / scale
        case .chiSquared(let nu): return try Distribution.gamma(shape: nu / 2, scale: 2).pdf(x)
        case .uniform(let a, let b): return x >= a && x <= b ? 1 / (b - a) : 0
        case .binomial(let n, let p):
            guard x >= 0, x <= Double(n), x.rounded(.down) == x else { return 0 }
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
        case .exponential(let rate): return x < 0 ? 0 : rate * exp(-rate * x)
        case .gamma(let shape, let scale):
            if x < 0 { return 0 }
            if x == 0 {
                if shape < 1 { throw NumericsError.invalidArgument("This gamma density is unbounded at zero.") }
                return shape == 1 ? 1 / scale : 0
            }
            return exp((shape - 1) * log(x / scale) - x / scale - SpecialFunctions.logGamma(shape) - log(scale))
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
            return exp(d1 / 2 * log(d1 / d2) + (d1 / 2 - 1) * log(x) - (d1 + d2) / 2 * log1p(d1 * x / d2) - SpecialFunctions.logBeta(d1 / 2, d2 / 2))
        case .discrete(let values, let weights):
            let total = weights.reduce(0, +)
            return zip(values, weights).filter { $0.0 == x }.reduce(0) { $0 + $1.1 } / total
        }
    }

    public func cdf(_ x: Double) throws -> Double {
        try validate()
        guard !x.isNaN else { throw NumericsError.invalidArgument("The argument cannot be NaN.") }
        if x == -.infinity { return 0 }; if x == .infinity { return 1 }
        let result: Double
        switch self {
        case .normal(let mean, let sd): result = 0.5 * erfc(-(x - mean) / (sd * sqrt(2)))
        case .studentT(let nu):
            if x == 0 { return 0.5 }
            let halfTail = 0.5 * (try SpecialFunctions.regularizedBeta(nu / (nu + x * x), a: nu / 2, b: 0.5))
            result = x > 0 ? 1 - halfTail : halfTail
        case .studentTLocationScale(let degrees, let location, let scale): result = try Distribution.studentT(degreesOfFreedom: degrees).cdf((x - location) / scale)
        case .chiSquared(let nu): result = x <= 0 ? 0 : try SpecialFunctions.regularizedGammaP(nu / 2, x / 2)
        case .uniform(let a, let b): result = (x - a) / (b - a)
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
        case .gamma(let shape, let scale): result = x <= 0 ? 0 : try SpecialFunctions.regularizedGammaP(shape, x / scale)
        case .beta(let a, let b): result = x <= 0 ? 0 : x >= 1 ? 1 : try SpecialFunctions.regularizedBeta(x, a: a, b: b)
        case .f(let d1, let d2): result = x <= 0 ? 0 : try SpecialFunctions.regularizedBeta(d1 * x / (d1 * x + d2), a: d1 / 2, b: d2 / 2)
        case .discrete(let values, let weights): result = zip(values, weights).filter { $0.0 <= x }.reduce(0) { $0 + $1.1 } / weights.reduce(0, +)
        }
        guard result.isFinite else { throw NumericsError.nonFiniteResult }
        return min(1, max(0, result))
    }

    public func probability(from lower: Double, through upper: Double) throws -> Double {
        guard lower <= upper else { throw NumericsError.invalidArgument("The lower bound must not exceed the upper bound.") }
        switch self {
        case .binomial, .poisson, .geometric:
            return try cdf(upper) - cdf(ceil(lower) - 1)
        case .discrete(let values, let weights):
            try validate()
            return zip(values, weights).filter { $0.0 >= lower && $0.0 <= upper }.reduce(0) { $0 + $1.1 } / weights.reduce(0, +)
        default: return try cdf(upper) - cdf(lower)
        }
    }

    /// Generalized inverse CDF. Unbounded endpoint quantiles throw, rather than encode infinity in JSON.
    public func quantile(_ p: Double) throws -> Double {
        try validate()
        guard p.isFinite, p >= 0, p <= 1 else { throw NumericsError.invalidArgument("Probability must be between zero and one.") }
        switch self {
        case .uniform(let a, let b): return a + p * (b - a)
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
            return max(0, ceil(log1p(-p) / log1p(-probability)) - 1)
        case .exponential(let rate):
            if p == 1 { throw NumericsError.invalidArgument("The quantile at probability one is unbounded.") }
            return -log1p(-p) / rate
        case .beta:
            if p == 0 { return 0 }; if p == 1 { return 1 }
        case .poisson(let rate):
            if rate == 0 || p == 0 { return 0 }
            if p == 1 { throw NumericsError.invalidArgument("The quantile at probability one is unbounded.") }
            var lo = 0.0, hi = max(1, ceil(rate + 10 * sqrt(rate) + 10))
            while try cdf(hi) < p { hi *= 2; if !hi.isFinite || hi > 9e15 { throw NumericsError.notConverged("Could not bracket the discrete quantile.") } }
            while lo < hi { let mid = floor((lo + hi) / 2); if try cdf(mid) >= p { hi = mid } else { lo = mid + 1 } }
            return lo
        case .chiSquared, .gamma, .f:
            if p == 0 { return 0 }
            if p == 1 { throw NumericsError.invalidArgument("The quantile at probability one is unbounded.") }
        case .studentTLocationScale(let degrees, let location, let scale):
            return try location + scale * Distribution.studentT(degreesOfFreedom: degrees).quantile(p)
        case .normal, .studentT:
            if p == 0 || p == 1 { throw NumericsError.invalidArgument("Endpoint quantiles for this distribution are unbounded.") }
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
        for _ in 0..<220 {
            let mid = lower / 2 + upper / 2
            if mid == lower || mid == upper { return mid }
            if try cdf(mid) < p { lower = mid } else { upper = mid }
            if upper - lower <= 2e-13 * max(1, abs(mid)) { break }
        }
        return lower / 2 + upper / 2
    }

    public func sample(count: Int, seed: UInt64) throws -> [Double] {
        guard count >= 0, count <= 1_000_000 else { throw NumericsError.invalidArgument("Sample count must be between 0 and 1,000,000.") }
        try validate()
        var generator = SimulationRandom(seed: seed)
        return try (0..<count).map { _ in try quantile(generator.uniform()) }
    }

    /// Compatibility entry point for calculators that round an input before evaluating an integer PMF.
    public func pdfRounded(_ x: Double) throws -> Double {
        switch self {
        case .binomial, .poisson, .geometric: return try pdf(x.rounded(.toNearestOrAwayFromZero))
        default: return try pdf(x)
        }
    }

    public func summary() throws -> DistributionSummary {
        try validate()
        let mean: Double?, variance: Double?
        var notes: [String] = []
        switch self {
        case .normal(let location, let sd): mean = location; variance = sd * sd
        case .studentT(let degrees):
            mean = degrees > 1 ? 0 : nil; variance = degrees > 2 ? degrees / (degrees - 2) : nil
            if degrees <= 1 { notes.append("Mean is undefined for degrees of freedom <= 1.") }
            if degrees <= 2 { notes.append("Variance is not finite for degrees of freedom <= 2.") }
        case .studentTLocationScale(let degrees, let location, let scale):
            let base = try Distribution.studentT(degreesOfFreedom: degrees).summary()
            mean = base.mean == nil ? nil : location; variance = base.variance.map { $0 * scale * scale }; notes = base.notes
        case .chiSquared(let degrees): mean = degrees; variance = 2 * degrees
        case .uniform(let a, let b): mean = a / 2 + b / 2; variance = pow(b - a, 2) / 12
        case .binomial(let n, let p): mean = Double(n) * p; variance = Double(n) * p * (1 - p)
        case .poisson(let rate): mean = rate; variance = rate
        case .geometric(let p):
            mean = p > 0 ? (1 - p) / p : nil; variance = p > 0 ? (1 - p) / (p * p) : nil
            if p == 0 { notes.append("Zero success probability places all mass at infinity; no finite mean, median or variance.") }
        case .exponential(let rate): mean = 1 / rate; variance = 1 / (rate * rate)
        case .gamma(let shape, let scale): mean = shape * scale; variance = shape * scale * scale
        case .beta(let a, let b): mean = a / (a + b); variance = a * b / (pow(a + b, 2) * (a + b + 1))
        case .f(let d1, let d2):
            mean = d2 > 2 ? d2 / (d2 - 2) : nil
            variance = d2 > 4 ? 2 * d2 * d2 * (d1 + d2 - 2) / (d1 * pow(d2 - 2, 2) * (d2 - 4)) : nil
            if d2 <= 2 { notes.append("Mean is not finite for denominator degrees of freedom <= 2.") }
            if d2 <= 4 { notes.append("Variance is not finite for denominator degrees of freedom <= 4.") }
        case .discrete(let values, let weights):
            let total = weights.reduce(0,+), center = zip(values, weights).reduce(0) { $0 + $1.0 * ($1.1 / total) }
            mean = center; variance = zip(values, weights).reduce(0) { $0 + pow($1.0 - center, 2) * ($1.1 / total) }
        }
        let finiteMean = mean.flatMap { $0.isFinite ? $0 : nil }, finiteVariance = variance.flatMap { $0.isFinite ? $0 : nil }
        if mean != nil && finiteMean == nil || variance != nil && finiteVariance == nil { notes.append("A moment overflowed binary64 and is omitted.") }
        return DistributionSummary(mean: finiteMean, median: try? quantile(0.5), variance: finiteVariance, standardDeviation: finiteVariance.map(sqrt), notes: notes)
    }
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
    public static func logBeta(_ a: Double, _ b: Double) -> Double { logGamma(a) + logGamma(b) - logGamma(a + b) }

    public static func regularizedBeta(_ x: Double, a: Double, b: Double) throws -> Double {
        guard a > 0, b > 0, a.isFinite, b.isFinite, x >= 0, x <= 1 else { throw NumericsError.invalidArgument("Incomplete beta requires positive parameters and 0 <= x <= 1.") }
        if x == 0 { return 0 }; if x == 1 { return 1 }
        let factor = exp(a * log(x) + b * log1p(-x) - logBeta(a, b))
        if x < (a + 1) / (a + b + 2) { return try factor * betaFraction(x, a: a, b: b) / a }
        return try 1 - factor * betaFraction(1 - x, a: b, b: a) / b
    }

    private static func betaFraction(_ x: Double, a: Double, b: Double) throws -> Double {
        let tiny = 1e-300
        func nonzero(_ value: Double) -> Double { abs(value) < tiny ? (value < 0 ? -tiny : tiny) : value }
        var c = 1.0, d = 1 / nonzero(1 - (a + b) * x / (a + 1)), result = 0.0
        result = d
        for m in 1...10000 {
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
        if x < a + 1 { return try 1 - gammaPSeries(a, x) }
        return try gammaQFraction(a, x)
    }
    private static func gammaPSeries(_ a: Double, _ x: Double) throws -> Double {
        var term = 1 / a, sum = term
        for n in 1...100000 {
            term *= x / (a + Double(n)); sum += term
            if abs(term) <= abs(sum) * 3e-14 { return min(1, max(0, sum * exp(-x + a * log(x) - logGamma(a)))) }
        }
        throw NumericsError.notConverged("Incomplete gamma series did not converge.")
    }
    private static func gammaQFraction(_ a: Double, _ x: Double) throws -> Double {
        let tiny = 1e-300
        func nonzero(_ value: Double) -> Double { abs(value) < tiny ? (value < 0 ? -tiny : tiny) : value }
        var b = x + 1 - a, c = 1 / tiny, d = 1 / nonzero(b), result = 0.0
        result = d
        for i in 1...100000 {
            let index = Double(i), numerator = -index * (index - a)
            b += 2; d = 1 / nonzero(numerator * d + b); c = nonzero(b + numerator / c)
            let delta = d * c; result *= delta
            if abs(delta - 1) <= 3e-14 { return min(1, max(0, exp(-x + a * log(x) - logGamma(a)) * result)) }
        }
        throw NumericsError.notConverged("Incomplete gamma continued fraction did not converge.")
    }
}
