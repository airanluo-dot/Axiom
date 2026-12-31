import AxiomMath

/// A finite positive measure over the original binary64 data. GMP keeps every
/// weight through normalization and quantile comparisons; MPFR rounds only the
/// final probability or moment. The serialized input lists remain unchanged.
struct DiscreteMeasure {
    private let values: [Double]
    private let weights: [Rational]
    private let cumulativeWeights: [Rational]
    private let totalWeight: Rational

    init(values sourceValues: [Double], weights sourceWeights: [Double]) throws {
        try Task.checkCancellation()
        try Distribution.discrete(values: sourceValues, weights: sourceWeights).validate()
        guard sourceValues.count <= 100_000 else {
            throw MathError.resourceLimit("A discrete measure is limited to 100000 input entries")
        }
        let indices = sourceValues.indices.filter { sourceWeights[$0] > 0 }.sorted {
            sourceValues[$0] == sourceValues[$1] ? $0 < $1 : sourceValues[$0] < sourceValues[$1]
        }
        var points: [Double] = [], masses: [Rational] = []
        for index in indices {
            try Task.checkCancellation()
            points.append(sourceValues[index])
            masses.append(try Rational(exactBinary64: sourceWeights[index]))
        }
        var cumulative: [Rational] = [], total: Rational = 0
        for weight in masses {
            try Task.checkCancellation()
            total = total + weight
            cumulative.append(total)
        }
        guard !points.isEmpty, total > 0 else {
            throw NumericsError.invalidArgument("Invalid probability distribution parameters.")
        }
        self.values = points
        self.weights = masses
        self.cumulativeWeights = cumulative
        self.totalWeight = total
    }

    /// Number of support points strictly below x, or at/below x when inclusive.
    private func count(before x: Double, inclusive: Bool) -> Int {
        var lower = 0, upper = values.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if values[middle] < x || (inclusive && values[middle] == x) {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return lower
    }

    private func prefix(_ count: Int) -> Rational {
        count == 0 ? 0 : cumulativeWeights[count - 1]
    }

    private func probability(_ mass: Rational) throws -> Double {
        try Task.checkCancellation()
        return try mass.divided(by: totalWeight).binary64()
    }

    func mass(at x: Double) throws -> Double {
        guard !x.isNaN else { throw NumericsError.invalidArgument("The argument cannot be NaN.") }
        let first = count(before: x, inclusive: false)
        let last = count(before: x, inclusive: true)
        return try probability(prefix(last) - prefix(first))
    }

    func cdf(_ x: Double) throws -> Double {
        guard !x.isNaN else { throw NumericsError.invalidArgument("The argument cannot be NaN.") }
        return try probability(prefix(count(before: x, inclusive: true)))
    }

    func survival(_ x: Double) throws -> Double {
        guard !x.isNaN else { throw NumericsError.invalidArgument("The argument cannot be NaN.") }
        return try probability(totalWeight - prefix(count(before: x, inclusive: true)))
    }

    func probability(from lower: Double, through upper: Double) throws -> Double {
        guard lower <= upper else {
            throw NumericsError.invalidArgument("The lower bound must not exceed the upper bound.")
        }
        let first = count(before: lower, inclusive: false)
        let last = count(before: upper, inclusive: true)
        return try probability(prefix(last) - prefix(first))
    }

    func quantile(_ probability: Rational) throws -> Double {
        try Task.checkCancellation()
        guard probability >= 0, probability <= 1 else {
            throw NumericsError.invalidArgument("Probability must be between zero and one.")
        }
        guard probability.numerator.decimalDigitCount <= 100_000,
              probability.denominator.decimalDigitCount <= 100_000 else {
            throw MathError.resourceLimit("A discrete quantile probability exceeds 100000 exact digits")
        }
        let target = probability * totalWeight
        var lower = 0, upper = values.count - 1
        while lower < upper {
            try Task.checkCancellation()
            let middle = lower + (upper - lower) / 2
            if cumulativeWeights[middle] >= target {
                upper = middle
            } else {
                lower = middle + 1
            }
        }
        return values[lower]
    }

    func sample(count: Int, seed: UInt64) throws -> [Double] {
        var generator = SimulationRandom(seed: seed)
        return try (0..<count).map { _ in
            try Task.checkCancellation()
            return try quantile(Rational(exactBinary64: generator.uniform()))
        }
    }

    func moments() throws -> (mean: Rational, variance: Rational) {
        var firstMoment: Rational = 0, secondMoment: Rational = 0
        for index in values.indices {
            try Task.checkCancellation()
            let value = try Rational(exactBinary64: values[index])
            let weighted = weights[index] * value
            firstMoment = firstMoment + weighted
            secondMoment = secondMoment + weighted * value
        }
        let mean = try firstMoment.divided(by: totalWeight)
        let variance = try secondMoment.divided(by: totalWeight) - mean * mean
        guard variance >= 0 else { throw NumericsError.nonFiniteResult }
        return (mean, variance)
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
