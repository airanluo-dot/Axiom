import AxiomMath

/// Adapter for the numerical API. Formula and numerical inputs use the
/// same measure. Original floating-point support retains its sign bits.
struct DiscreteMeasure {
    private let measure: FiniteMeasure

    init(values: [Double], weights: [Double]) throws {
        try Task.checkCancellation()
        try Distribution.discrete(values: values, weights: weights).validate()
        measure = try FiniteMeasure(values: values, weights: weights)
    }

    private func coordinate(_ x: Double) throws -> Rational {
        guard x.isFinite else { throw NumericsError.invalidArgument("A finite support coordinate is required.") }
        return try Rational(exactBinary64: x)
    }

    func mass(at x: Double) throws -> Double {
        let q = try coordinate(x)
        return try measure.probability(from: q, through: q).binary64()
    }

    func cdf(_ x: Double) throws -> Double {
        try measure.probability(through: coordinate(x)).binary64()
    }

    func survival(_ x: Double) throws -> Double {
        try measure.probability(from: coordinate(x), excludingLower: true).binary64()
    }

    func probability(from lower: Double, through upper: Double) throws -> Double {
        guard lower <= upper else { throw NumericsError.invalidArgument("The lower bound must not exceed the upper bound.") }
        if lower == .infinity || upper == -.infinity { return 0 }
        let a = try lower.isFinite ? coordinate(lower) : nil
        let b = try upper.isFinite ? coordinate(upper) : nil
        return try measure.probability(from: a, through: b).binary64()
    }

    func quantile(_ probability: Rational) throws -> Double {
        guard probability >= 0, probability <= 1 else {
            throw NumericsError.invalidArgument("Probability must be between zero and one.")
        }
        return try measure.quantile(probability).requireReal()
    }

    func sample(count: Int, seed: UInt64) throws -> [Double] {
        try measure.sample(count: count, seed: seed) { try $0.requireReal() }
    }

    func moments() throws -> (mean: Rational, variance: Rational) {
        try measure.moments()
    }
}

extension FiniteMeasure {
    /// Use precisely the same open-grid variates as SimulationRandom.uniform.
    /// Compare integer grid indices to the inclusive cumulative cutoffs.
    /// No projection of a small cumulative mass or repeated sorting is needed.
    package func sample<T>(count: Int, seed: UInt64, transform: (MathValue) throws -> T) throws -> [T] {
        try Task.checkCancellation()
        guard count >= 0 && count <= 1_000_000 else {
            throw NumericsError.invalidArgument("Sample count must be between 0 and 1000000.")
        }
        if count == 0 { return [] }
        var generator = SimulationRandom(seed: seed)
        // Small draws avoid constructing a second table for a large data set.
        if count < 16 {
            return try (0..<count).map { _ in
                try transform(quantile(Rational(exactBinary64: generator.uniform())))
            }
        }
        let cutoffs = try samplingCutoffs()
        return try (0..<count).map { i in
            if i & 255 == 0 { try Task.checkCancellation() }
            let gridIndex = generator.next() >> 12
            var low = 0, high = cutoffs.count
            while low < high {
                let mid = low + (high - low) / 2
                if gridIndex < cutoffs[mid] { high = mid } else { low = mid + 1 }
            }
            guard low < cutoffs.count else { throw NumericsError.notConverged("Discrete sampling cutoffs do not span the uniform grid.") }
            return try transform(selectedValue(at: low))
        }
    }
}

extension Distribution {
    /// Preserve an exact probability when locating a jump of a finite discrete
    /// distribution. Other families retain their existing numerical paths.
    public func quantile(exactDiscreteProbability probability: Rational) throws -> Double {
        guard case .discrete(let values, let weights) = self else {
            throw NumericsError.unsupported("An exact discrete probability requires a finite discrete distribution")
        }
        return try DiscreteMeasure(values: values, weights: weights).quantile(probability)
    }
}
