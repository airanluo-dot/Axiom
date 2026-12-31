import Foundation

/// A discrete law can have rational atoms and weights that share a binary64
/// projection. Retain the original real versus rational type for each input.
public struct DiscreteSource: Codable, Equatable, Sendable {
    public enum Scalar: Codable, Equatable, Sendable {
        case exact(Rational)
        case real(Double)

        init(_ input: MathValue) throws {
            if case .exact(let value) = input {
                _ = try checked(input)
                self = .exact(value)
            } else {
                self = .real(try input.requireReal())
            }
        }

        var value: MathValue {
            switch self {
            case .exact(let x): return .exact(x)
            case .real(let x): return .real(x)
            }
        }

        func rational() throws -> Rational {
            switch self {
            case .exact(let x):
                _ = try checked(.exact(x))
                return x
            case .real(let x): return try Rational(exactBinary64: x)
            }
        }
    }
    public let values: [Scalar]
    public let weights: [Scalar]

    init(values: [MathValue], weights: [MathValue]?) throws {
        guard !values.isEmpty, values.count <= 100_000, weights == nil || values.count == weights?.count else {
            throw MathError.domain("Discrete values and weights require equal nonempty lengths up to 100000")
        }
        self.values = try values.map { try Task.checkCancellation(); return try Scalar($0) }
        self.weights = try weights?.map { try Task.checkCancellation(); return try Scalar($0) }
            ?? Array(repeating: .exact(1), count: values.count)
    }

    init(values: [Double], weights: [Double]) {
        self.values = values.map(Scalar.real)
        self.weights = weights.map(Scalar.real)
    }

    /// Preserve the legacy arrays if every entry has a finite projection.
    /// Distinct atoms cannot be silently encoded as one point. An empty
    /// projection requires a reader that understands the exact source field.
    func projected(_ inputs: [Scalar], support: Bool) throws -> [Double] {
        var result: [Double] = []
        var seen: [Double: Int] = [:]
        result.reserveCapacity(inputs.count)
        for (index, input) in inputs.enumerated() {
            try Task.checkCancellation()
            let number: Double
            switch input {
            case .real(let value): number = value
            case .exact(let value):
                number = try value.binary64()
                if number == 0 && !value.isZero { return [] }
            }
            guard number.isFinite else { return [] }
            if support, let previous = seen.updateValue(index, forKey: number),
               try inputs[previous].rational() != input.rational() { return [] }
            result.append(number)
        }
        return result
    }

    var description: String {
        func list(_ data: [Scalar]) -> String {
            "[" + data.map { $0.value.description }.joined(separator: ", ") + "]"
        }
        return "discretedist(" + list(values) + ", " + list(weights) + ")"
    }
}

/// Immutable, shared by the structured numerical API, typed distributions and
/// scalar aliases. Only positive masses enter the ordered support. A tree of
/// exact subtotals avoids retaining n growing rational prefix denominators.
package final class FiniteMeasure: Sendable {
    package let support: [Rational]
    private let representatives: [DiscreteSource.Scalar]
    private let sums: [Rational]
    private let base: Int
    package let isExact: Bool
    private var total: Rational { sums[1] }

    package convenience init(values: [Double], weights: [Double]) throws {
        try self.init(source: DiscreteSource(values: values, weights: weights))
    }

    init(source: DiscreteSource) throws {
        try Task.checkCancellation()
        guard source.values.count <= 100_000 else { throw MathError.resourceLimit("Discrete measure exceeds 100000 entries") }
        guard !source.values.isEmpty, source.values.count == source.weights.count else {
            throw MathError.domain("Discrete values and weights require equal nonempty lengths")
        }
        var entries: [(x: Rational, weight: Rational, index: Int)] = []
        var exact = true
        for i in source.values.indices {
            try Task.checkCancellation()
            let x = try source.values[i].rational(), mass = try source.weights[i].rational()
            guard mass >= 0 else { throw MathError.domain("Discrete weights must be nonnegative") }
            if !mass.isZero {
                entries.append((x, mass, i))
                exact = exact && source.values[i].value.isExact && source.weights[i].value.isExact
            }
        }
        guard !entries.isEmpty else { throw MathError.domain("A discrete distribution needs positive total weight") }
        try entries.sort { lhs, rhs in
            try Task.checkCancellation()
            return lhs.x == rhs.x ? lhs.index < rhs.index : lhs.x < rhs.x
        }
        // Equal coordinates form a contiguous mass interval. Keeping their
        // original order also preserves sign bits and typed quantile results.
        let atoms = entries.map(\.x)
        let types = entries.map { source.values[$0.index] }
        let weights = entries.map(\.weight)
        var size = 1
        while size < atoms.count { size *= 2 }
        var tree = Array(repeating: Rational(0), count: size * 2)
        for i in weights.indices { tree[size + i] = weights[i] }
        for index in stride(from: size - 1, through: 1, by: -1) {
            try Task.checkCancellation()
            tree[index] = try Self.bounded(tree[index * 2] + tree[index * 2 + 1])
        }
        support = atoms
        representatives = types
        sums = tree
        base = size
        isExact = exact
    }

    private static func bounded(_ x: Rational) throws -> Rational {
        _ = try checked(.exact(x))
        return x
    }

    private func boundary(_ x: Rational, after: Bool) -> Int {
        var lo = 0, hi = support.count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if support[mid] < x || after && support[mid] == x { lo = mid + 1 }
            else { hi = mid }
        }
        return lo
    }

    /// Closed endpoints. A nil bound is unbounded. Compute each interval's
    /// own mass before normalization, including a small strict upper tail.
    package func probability(from lower: Rational? = nil, through upper: Rational? = nil,
                             excludingLower: Bool = false) throws -> Rational {
        try Task.checkCancellation()
        if let lower, let upper, lower > upper { throw MathError.domain("Discrete interval bounds must be ordered") }
        var left = base + (lower.map { boundary($0, after: excludingLower) } ?? 0)
        var right = base + (upper.map { boundary($0, after: true) } ?? support.count)
        var mass: Rational = 0
        while left < right {
            try Task.checkCancellation()
            if left & 1 == 1 {
                mass = try Self.bounded(mass + sums[left])
                left += 1
            }
            if right & 1 == 1 {
                right -= 1
                mass = try Self.bounded(mass + sums[right])
            }
            left /= 2
            right /= 2
        }
        return try Self.bounded(mass.divided(by: total))
    }

    package func quantile(_ probability: Rational) throws -> MathValue {
        try Task.checkCancellation()
        guard probability >= 0, probability <= 1 else {
            throw MathError.domain("Probability must be between zero and one")
        }
        if probability.isZero { return representatives[0].value }
        if probability == 1 { return representatives[support.count - 1].value }
        var target = try Self.bounded(probability * total)
        var index = 1
        while index < base {
            try Task.checkCancellation()
            index *= 2
            if target > sums[index] {
                target = try Self.bounded(target - sums[index])
                index += 1
            }
        }
        return representatives[index - base].value
    }

    package func moments() throws -> (mean: Rational, variance: Rational) {
        let origin = support[0]
        var displacement: Rational = 0, squares: Rational = 0
        for index in support.indices {
            try Task.checkCancellation()
            let offset = try Self.bounded(support[index] - origin)
            if offset.isZero { continue }
            let mass = try Self.bounded(sums[base + index].divided(by: total))
            let first = try Self.bounded(mass * offset)
            displacement = try Self.bounded(displacement + first)
            squares = try Self.bounded(squares + Self.bounded(first * offset))
        }
        let variance = try Self.bounded(squares - displacement * displacement)
        guard variance >= 0 else { throw MathError.nonConvergence("A discrete variance cannot be negative") }
        return (try Self.bounded(origin + displacement), variance)
    }

    package func selectedValue(at index: Int) -> MathValue { representatives[index].value }

    /// Number of existing open-grid simulation values (2k+1)/2^53 <= each
    /// exact cumulative probability. One table serves an entire sample.
    package func samplingCutoffs() throws -> [UInt64] {
        var prefix: Rational = 0
        let scale = BigInteger(9_007_199_254_740_992)
        var boundaries: [UInt64] = []
        boundaries.reserveCapacity(support.count)
        for i in support.indices {
            try Task.checkCancellation()
            prefix = try Self.bounded(prefix + sums[base + i])
            let probability = try Self.bounded(prefix.divided(by: total))
            let scaled = try (probability.numerator * scale).quotientAndRemainder(dividingBy: probability.denominator)
            guard let threshold = scaled.quotient.int64Value, threshold >= 0 else {
                throw MathError.nonConvergence("Discrete cumulative mass exceeds the sampling grid")
            }
            boundaries.append((UInt64(threshold) + 1) / 2)
        }
        return boundaries
    }
}
