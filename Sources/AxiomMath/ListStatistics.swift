import Foundation

/// Shared real-list arithmetic for expression functions and numerical tools.
/// Rational observations stay exact; finite binary64 observations are lifted
/// to the exact values of their stored bits, not to rounded decimal strings.
public enum ListStatistics {
    public struct Moments: Sendable {
        public let count: Int
        public let sum: Rational
        public let mean: Rational
        public let populationVariance: Rational
        public let sampleVariance: Rational?
    }

    /// Retain the engine's existing exact-arithmetic budget. Approximate final
    /// results additionally obey the native rational conversion's 4096-digit
    /// budget. No discarded low-order term is treated as zero.
    private static let maximumExactDigits = 100_000

    public static func exactValues(_ data: [Double]) throws -> [Rational] {
        try data.map { value in
            try Task.checkCancellation()
            return try Rational(exactBinary64: value)
        }
    }

    package static func exactValues(_ data: [MathValue]) throws -> [Rational] {
        try data.map { value in
            try Task.checkCancellation()
            if case .exact(let exact) = value { return try bounded(exact) }
            return try Rational(exactBinary64: value.requireReal())
        }
    }

    public static func mean(_ data: [Rational]) throws -> Rational {
        try bounded(total(data).divided(by: Rational(Int64(data.count))))
    }

    public static func total(_ data: [Rational]) throws -> Rational {
        try validate(data)
        var total: Rational = 0
        for value in data {
            try Task.checkCancellation()
            total = try bounded(total + value)
        }
        return total
    }

    public static func moments(_ data: [Rational]) throws -> Moments {
        try validate(data)
        let origin = data[0], count = Rational(Int64(data.count))
        var offsets: Rational = 0, squares: Rational = 0
        for value in data {
            try Task.checkCancellation()
            let difference = try bounded(value - origin)
            offsets = try bounded(offsets + difference)
            squares = try bounded(squares + bounded(difference * difference))
        }
        let meanOffset = try bounded(offsets.divided(by: count))
        let mean = try bounded(origin + meanOffset)
        let sum = try bounded(origin * count + offsets)
        let centeredSquares = try bounded(squares - bounded(offsets * meanOffset))
        guard centeredSquares >= 0 else { throw MathError.nonConvergence("Exact centered sum of squares is negative") }
        return try Moments(count: data.count, sum: sum, mean: mean,
                           populationVariance: bounded(centeredSquares.divided(by: count)),
                           sampleVariance: data.count > 1 ? bounded(centeredSquares.divided(by: Rational(Int64(data.count - 1)))) : nil)
    }

    /// Real paired observations enter as the exact rationals or binary64 bits
    /// supplied by the caller. The off-diagonal product and both norms are
    /// centered before the only conversion back to a floating result.
    private static func paired(_ x: [Rational], _ y: [Rational], norms: Bool) throws
        -> (cross: Rational, xx: Rational, yy: Rational) {
        guard x.count == y.count, !x.isEmpty else {
            throw MathError.dimensionMismatch("Paired data must have equal nonempty lengths")
        }
        let mx = try mean(x), my = try mean(y)
        var cross: Rational = 0, xx: Rational = 0, yy: Rational = 0
        for i in x.indices {
            try Task.checkCancellation()
            let a = try bounded(x[i] - mx), b = try bounded(y[i] - my)
            cross = try bounded(cross + bounded(a * b))
            if norms {
                xx = try bounded(xx + bounded(a * a))
                yy = try bounded(yy + bounded(b * b))
            }
        }
        return (cross, xx, yy)
    }

    public static func covariance(_ x: [Rational], _ y: [Rational], sample: Bool) throws -> Rational {
        let count = x.count - (sample ? 1 : 0)
        guard count > 0 else { throw MathError.dimensionMismatch("Paired data have insufficient observations") }
        let sum = try paired(x, y, norms: false)
        return try bounded(sum.cross.divided(by: Rational(Int64(count))))
    }

    /// Pearson correlation. Determine the sign separately and project
    /// sqrt(cross² / (xx * yy)) directly, even for a subnormal correlation.
    public static func correlation(_ x: [Rational], _ y: [Rational], ranks: Bool = false) throws -> Double {
        guard x.count == y.count, x.count >= 2 else {
            throw MathError.dimensionMismatch("Paired data must have equal lengths and at least two observations")
        }
        let sums = try paired(ranks ? midranks(x) : x, ranks ? midranks(y) : y, norms: true)
        guard !sums.xx.isZero, !sums.yy.isZero else { throw MathError.domain("Correlation is undefined for constant data") }
        if sums.cross.isZero { return 0 }
        let square = try bounded(bounded(sums.cross * sums.cross).divided(by: bounded(sums.xx * sums.yy)))
        guard square <= 1 else { throw MathError.nonConvergence("Correlation failed its exact magnitude bound") }
        let value = try square.binary64(squareRoot: true)
        guard value != 0 else { throw MathError.resourceLimit("A nonzero correlation is below binary64 range") }
        return sums.cross < 0 ? -value : value
    }

    private static func midranks(_ data: [Rational]) throws -> [Rational] {
        try validate(data)
        let order = try data.indices.sorted { first, second in
            try Task.checkCancellation()
            return data[first] < data[second]
        }
        var result = Array(repeating: Rational(0), count: data.count)
        var first = 0
        while first < order.count {
            try Task.checkCancellation()
            var end = first + 1
            while end < order.count && data[order[first]] == data[order[end]] {
                if end & 255 == 0 { try Task.checkCancellation() }
                end += 1
            }
            let midpoint = try Rational(Int64(first + end + 1)).divided(by: 2)
            for index in first..<end { result[order[index]] = midpoint }
            first = end
        }
        return result
    }

    public static func meanAbsoluteDeviation(_ data: [Rational]) throws -> Rational {
        let center = try mean(data)
        var total: Rational = 0
        for value in data {
            try Task.checkCancellation()
            let difference = try bounded(value - center)
            total = try bounded(total + (difference < 0 ? -difference : difference))
        }
        return try bounded(total.divided(by: Rational(Int64(data.count))))
    }

    /// Hyndman–Fan type 7: h=(n-1)p, followed by exact convex interpolation.
    /// In particular, opposite large endpoints do not require forming their
    /// binary64 difference, and a nonzero interpolation cannot silently vanish.
    public static func quantile(_ data: [Rational], probability: Rational) throws -> Rational {
        try quantiles(data, probabilities: [probability])[0]
    }

    public static func quantiles(_ data: [Rational], probabilities: [Rational]) throws -> [Rational] {
        try validate(data)
        for probability in probabilities {
            _ = try bounded(probability)
            guard probability >= 0, probability <= 1 else { throw MathError.domain("Quantile probability must be between zero and one") }
        }
        let sorted = data.sorted()
        try Task.checkCancellation()
        return try probabilities.map { try quantileSorted(sorted, probability: $0) }
    }

    private static func quantileSorted(_ sorted: [Rational], probability: Rational) throws -> Rational {
        try Task.checkCancellation()
        let position = try bounded(probability * Rational(Int64(sorted.count - 1)))
        let division = try position.numerator.quotientAndRemainder(dividingBy: position.denominator)
        guard let integer = division.quotient.int64Value, integer >= 0, integer < Int64(sorted.count) else {
            throw MathError.resourceLimit("Quantile index is outside the observation list")
        }
        let index = Int(integer)
        if division.remainder.isZero { return sorted[index] }
        let fraction = try Rational(division.remainder, position.denominator)
        return try bounded(bounded(sorted[index] * (1 - fraction)) + bounded(sorted[index + 1] * fraction))
    }

    /// Preserve exact square roots only for exact source observations. A
    /// rational lifting of an approximate observation does not make it exact.
    package static func exactSquareRoot(_ value: Rational) throws -> Rational? {
        guard value >= 0 else { throw MathError.domain("Standard deviation requires a nonnegative variance") }
        let numerator = try value.numerator.squareRoot(), denominator = try value.denominator.squareRoot()
        guard numerator.remainder.isZero, denominator.remainder.isZero else { return nil }
        return try Rational(numerator.root, denominator.root)
    }

    private static func validate(_ data: [Rational]) throws {
        try Task.checkCancellation()
        guard !data.isEmpty else { throw MathError.domain("A nonempty list of observations is required") }
        for value in data { try Task.checkCancellation(); _ = try bounded(value) }
    }

    private static func bounded(_ value: Rational) throws -> Rational {
        guard value.numerator.decimalDigitCount <= maximumExactDigits,
              value.denominator.decimalDigitCount <= maximumExactDigits else {
            throw MathError.resourceLimit("Exact list statistics exceed the 100000-digit intermediate budget")
        }
        return value
    }
}

/// The range policy shared by descriptive and distribution summaries. It
/// distinguishes a mathematically exact zero from a nonzero quantity outside
/// binary64's magnitude range, even when IEEE rounding would produce zero.
public enum StatisticalRounding {
    public static func optional(_ exact: Rational?, name: String, squareRoot: Bool = false,
                                notes: inout [String]) throws -> Double? {
        try Task.checkCancellation()
        guard let exact else { return nil }
        if exact.isZero { return 0 }
        guard !squareRoot || exact > 0 else { throw MathError.domain("A real standard deviation requires a nonnegative variance") }
        let magnitude = exact < 0 ? -exact : exact
        // These constructors can observe task cancellation. Do not put them
        // behind try! in a lazily initialized static value.
        let least = try Rational(exactBinary64: Double.leastNonzeroMagnitude)
        let greatest = try Rational(exactBinary64: Double.greatestFiniteMagnitude)
        let lower = squareRoot ? least * least : least, upper = squareRoot ? greatest * greatest : greatest
        if magnitude < lower {
            notes.append("The nonzero \(name) is below binary64's smallest nonzero magnitude and is omitted.")
            return nil
        }
        if magnitude > upper {
            notes.append("The finite \(name) exceeds binary64's largest finite magnitude and is omitted.")
            return nil
        }
        return try exact.roundedBinary64(squareRoot: squareRoot)
    }

    public static func required(_ exact: Rational, name: String, squareRoot: Bool = false) throws -> Double {
        var notes: [String] = []
        guard let value = try optional(exact, name: name, squareRoot: squareRoot, notes: &notes) else {
            throw MathError.unsupported(notes.joined(separator: " "))
        }
        return value
    }
}
