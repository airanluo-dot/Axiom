import AxiomMath

/// A zero, subnormal or infinite intermediate in a nonzero row multiplier
/// can remove a representable result. Restart with the original input bits.
/// A legitimate zero from cancellation is still zero.
enum MatrixRangeReplay: Error {
    case required

    @inline(__always)
    static func quotient(_ numerator: Double, _ denominator: Double) throws -> Double {
        if numerator == 0 { return numerator / denominator }
        let value = numerator / denominator
        guard value.isNormal else { throw required }
        return value
    }

    @inline(__always)
    static func product(_ a: Double, _ b: Double) throws -> Double {
        let value = a * b
        guard value.isNormal || a == 0 || b == 0 else { throw required }
        return value
    }
}

extension Matrix {
    /// Repeat scaled pivot selection in the original units. The relative
    /// tolerance belongs to numerical rank even though elimination itself
    /// now uses GMP rationals. A zero-only pivot test would change rank.
    func replayElimination(augment: [[Double]]?, tolerance: Double, restoreRows: Bool,
                           determinantOnly: Bool = false) throws
        -> (rows: [[Double]], pivots: [Int], inconsistent: Bool, determinant: Double?) {
        try Task.checkCancellation()
        func magnitude(_ x: Rational) -> Rational { x < 0 ? -x : x }
        var budget = MatrixWorkBudget()
        let threshold = try Rational(exactBinary64: tolerance)
        var rowUnits = [Rational](), columnUnits = Array(repeating: Rational(0), count: columnCount)
        var rightUnits = [Rational](), a = [[Rational]]()
        for i in values.indices {
            try Task.checkCancellation()
            let row = try (values[i] + (augment?[i] ?? [])).map {
                try budget.check(Rational(exactBinary64: $0))
            }
            let unit = row.prefix(columnCount).map(magnitude).max() ?? 0
            rowUnits.append(unit)
            rightUnits.append(row.dropFirst(columnCount).map(magnitude).max() ?? 0)
            if !unit.isZero {
                for j in 0..<columnCount where !row[j].isZero {
                    columnUnits[j] = max(columnUnits[j], try budget.check(magnitude(row[j]).divided(by: unit)))
                }
            }
            a.append(row)
        }
        let width = a[0].count
        var pivots = [Int](), determinant: Rational = 1
        for j in 0..<columnCount {
            try Task.checkCancellation()
            let k = pivots.count
            if k >= rowCount { break }
            var selected = k, best: Rational = 0
            for i in k..<rowCount where !a[i][j].isZero {
                let score = try budget.check(magnitude(a[i][j]).divided(by: rowUnits[i]))
                if score > best { selected = i; best = score }
            }
            if best <= threshold * columnUnits[j] {
                if determinantOnly { return ([], pivots, false, 0) }
                for i in k..<rowCount { a[i][j] = 0 }
                continue
            }
            if selected != k {
                a.swapAt(k, selected)
                rowUnits.swapAt(k, selected)
                rightUnits.swapAt(k, selected)
                determinant = -determinant
            }
            let divisor = a[k][j]
            if determinantOnly { determinant = try budget.check(determinant * divisor) }
            for i in (determinantOnly ? k + 1 : 0)..<rowCount where i != k && !a[i][j].isZero {
                let multiplier = try budget.check(a[i][j].divided(by: divisor))
                for l in (j+1)..<width where !a[k][l].isZero {
                    let product = try budget.check(multiplier * a[k][l])
                    a[i][l] = try budget.check(a[i][l] - product)
                }
                if augment != nil {
                    rightUnits[i] = try budget.check(rightUnits[i] + magnitude(multiplier) * rightUnits[k])
                }
                a[i][j] = 0
            }
            if !determinantOnly {
                for l in (j+1)..<width where !a[k][l].isZero {
                    a[k][l] = try budget.check(a[k][l].divided(by: divisor))
                }
                if augment != nil { rightUnits[k] = try budget.check(rightUnits[k].divided(by: magnitude(divisor))) }
                a[k][j] = 1
            }
            pivots.append(j)
        }
        if determinantOnly { return ([], pivots, false, try MatrixAccumulation.project(determinant)) }
        // Only a single RHS uses the consistency criterion. Never project a
        // residual row to Double before this comparison.
        if width == columnCount + 1 {
            for i in pivots.count..<rowCount where magnitude(a[i][columnCount]) > threshold * rightUnits[i] {
                return ([], pivots, true, nil)
            }
        }
        guard restoreRows else { return ([], pivots, false, nil) }
        var result = Array(repeating: Array(repeating: 0.0, count: width), count: rowCount)
        for i in pivots.indices {
            try Task.checkCancellation()
            for j in 0..<width where !a[i][j].isZero {
                result[i][j] = try MatrixAccumulation.project(a[i][j])
            }
        }
        return (result, pivots, false, nil)
    }
}
