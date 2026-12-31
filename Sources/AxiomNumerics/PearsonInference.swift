import Foundation
import AxiomMath

/// Accumulating exact fractions with unrelated expected counts can cause
/// unbounded denominator growth. Enclose each nonnegative contribution on a
/// common binary grid, carrying every discarded remainder into an upper bound.
/// Even Int.max cells leave less than 2^-1089 total uncertainty.
private struct PearsonSum {
    private let scale: BigInteger
    private var lower = BigInteger.zero
    private var inexact = BigInteger.zero

    init() throws { scale = try BigInteger(2).power(1152) }

    mutating func add(observed: Rational, expected: Rational) throws {
        try Task.checkCancellation()
        guard expected > 0 else { throw NumericsError.invalidArgument("Expected counts must be positive.") }
        let residual = observed - expected
        if residual.isZero { return }
        let contribution = try (residual * residual).divided(by: expected)
        let parts = try (contribution.numerator * scale).quotientAndRemainder(dividingBy: contribution.denominator)
        lower = lower + parts.quotient
        if !parts.remainder.isZero { inexact = inexact + .one }
    }

    func score() throws -> Double {
        if lower.isZero && inexact.isZero { return 0 }
        let lo = try Rational(lower, scale).binary64()
        let hi = try Rational(lower + inexact, scale).binary64()
        guard lo == hi else { throw NumericsError.notConverged("Pearson score bounds do not resolve binary64 rounding.") }
        guard lo > 0 && lo.isFinite else { throw NumericsError.unsupported("Nonzero Pearson score is outside binary64 range.") }
        return lo
    }
}

public extension Statistics {
    /// Without an explicit expectation, every cell receives the same exact
    /// share of the observed total, even if that total overflows binary64.
    static func chiSquareGoodnessOfFit(observed: [Double], expected: [Double]? = nil,
                                       estimatedParameters: Int = 0) throws -> HypothesisTestResult {
        guard observed.count >= 2, estimatedParameters >= 0, estimatedParameters < observed.count - 1 else {
            throw NumericsError.invalidArgument("The goodness-of-fit degrees of freedom must be positive.")
        }
        guard observed.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            throw NumericsError.invalidArgument("Observed counts must be finite and nonnegative.")
        }
        let data = try ListStatistics.exactValues(observed)
        let average = try ListStatistics.mean(data)
        guard average > 0 else { throw NumericsError.invalidArgument("The observed total must be positive.") }
        let targets: [Rational]
        if let expected {
            guard expected.count == observed.count, expected.allSatisfy({ $0.isFinite && $0 > 0 }) else {
                throw NumericsError.invalidArgument("Require equal list lengths and finite positive expected counts.")
            }
            targets = try ListStatistics.exactValues(expected)
            let expectedMean = try ListStatistics.mean(targets)
            let difference = average > expectedMean ? average - expectedMean : expectedMean - average
            guard difference * 1_000_000_000 <= expectedMean else {
                throw NumericsError.invalidArgument("Observed and expected counts must have equal totals.")
            }
        } else { targets = Array(repeating: average, count: observed.count) }
        var sum = try PearsonSum()
        for (actual, expected) in zip(data, targets) { try sum.add(observed: actual, expected: expected) }
        let df = Double(observed.count - 1 - estimatedParameters)
        return try HypothesisTestResult(statistic: sum.score(), distribution: .chiSquared(degreesOfFreedom: df),
            degreesOfFreedom: df, standardError: nil, alternative: .greater, estimate: nil, nullValue: nil,
            confidenceInterval: nil, method: "Pearson chi-square goodness-of-fit test; asymptotic")
    }

    static func chiSquareIndependence(_ counts: [[Double]]) throws -> HypothesisTestResult {
        let matrix = try Matrix(counts)
        guard matrix.rowCount >= 2, matrix.columnCount >= 2, counts.joined().allSatisfy({ $0 >= 0 }) else {
            throw NumericsError.invalidArgument("Independence testing requires a nonnegative contingency table with at least two rows and columns.")
        }
        var rows = Array(repeating: Rational(0), count: matrix.rowCount)
        var columns = Array(repeating: Rational(0), count: matrix.columnCount)
        for i in rows.indices {
            for j in columns.indices {
                try Task.checkCancellation()
                let value = try Rational(exactBinary64: counts[i][j])
                rows[i] = rows[i] + value
                columns[j] = columns[j] + value
            }
        }
        guard rows.allSatisfy({ $0 > 0 }), columns.allSatisfy({ $0 > 0 }) else {
            throw NumericsError.invalidArgument("Contingency table row and column totals must be positive.")
        }
        let total = rows.reduce(0, +)
        var sum = try PearsonSum()
        for i in rows.indices {
            for j in columns.indices {
                try sum.add(observed: Rational(exactBinary64: counts[i][j]),
                            expected: (rows[i] * columns[j]).divided(by: total))
            }
        }
        let df = Double(matrix.rowCount - 1) * Double(matrix.columnCount - 1)
        return try HypothesisTestResult(statistic: sum.score(), distribution: .chiSquared(degreesOfFreedom: df),
            degreesOfFreedom: df, standardError: nil, alternative: .greater, estimate: nil, nullValue: nil,
            confidenceInterval: nil, method: "Pearson chi-square independence test; no continuity correction; asymptotic")
    }
}
