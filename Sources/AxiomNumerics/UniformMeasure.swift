import AxiomMath

/// The original finite binary64 endpoints define one continuous uniform law.
/// GMP retains differences and affine products, then MPFR projects the complete
/// probability or coordinate once. The amount of input data is two binary64
/// endpoints and one bound/probability, not an unbounded decimal expression.
struct UniformMeasure {
    private let minimum: Double
    private let maximum: Double
    private let lower: Rational
    private let upper: Rational
    private let width: Rational

    init(minimum: Double, maximum: Double) throws {
        try Task.checkCancellation()
        try Distribution.uniform(minimum: minimum, maximum: maximum).validate()
        self.minimum = minimum
        self.maximum = maximum
        let a = try Rational(exactBinary64: minimum), b = try Rational(exactBinary64: maximum)
        lower = a
        upper = b
        width = b - a
    }

    func density(_ x: Double) throws -> Double {
        guard x >= minimum, x <= maximum else { return 0 }
        // The public density entry applies its existing final finite-range
        // policy; an unrepresentable density remains an explicit error.
        return try Rational(1).divided(by: width).binary64()
    }

    func cdf(_ x: Double) throws -> Double {
        if x <= minimum { return 0 }
        if x >= maximum { return 1 }
        return try (Rational(exactBinary64: x) - lower).divided(by: width).binary64()
    }

    func survival(_ x: Double) throws -> Double {
        if x <= minimum { return 1 }
        if x >= maximum { return 0 }
        return try (upper - Rational(exactBinary64: x)).divided(by: width).binary64()
    }

    func probability(from first: Double, through last: Double) throws -> Double {
        let a = max(minimum, first), b = min(maximum, last)
        if a >= b { return 0 }
        return try (Rational(exactBinary64: b) - Rational(exactBinary64: a))
            .divided(by: width).binary64()
    }

    func quantile(_ p: Double) throws -> Double {
        try Task.checkCancellation()
        // Keep the original upper endpoint's sign when it is negative zero.
        // At the lower zero endpoint, the prior convex sum produced +0.
        if p == 1 { return maximum }
        let coordinate = try lower + width * Rational(exactBinary64: p)
        let result = try coordinate.binary64()
        guard result.isFinite else { throw NumericsError.nonFiniteResult }
        return result
    }
}
