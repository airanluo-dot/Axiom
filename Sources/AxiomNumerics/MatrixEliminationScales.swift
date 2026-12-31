import Foundation

/// When coordinates have extreme units, normalize by exact powers of two
/// before elimination. For B[i,j] = A[i,j] * 2^(-r[i]-c[j]), each pivot
/// row of RREF(A) is RREF(B)[i,j] * 2^(c[j]-c[pivot[i]]). The same rule
/// applies to appended right-hand sides. Pivot scores still use the original
/// row maxima and the original row-relative column maxima, in working units.
struct MatrixEliminationScales {
    let rows: [Double]
    let columns: [Double]
    let columnExponents: [Int]
    let determinantExponent: Int

    func restore(_ values: inout [[Double]], pivots: [Int]) throws {
        guard !columnExponents.isEmpty else { return }
        // Rows below the last pivot contain no solution coordinates. Leave
        // their RHS and its consistency scale in the same working units.
        for (row, pivot) in pivots.enumerated() {
            try Task.checkCancellation()
            for j in columnExponents.indices where values[row][j] != 0 {
                let shift = columnExponents[j] - columnExponents[pivot]
                let value = values[row][j]
                let restored = Double(sign: value.sign, exponent: value.exponent + shift, significand: value.significand)
                guard restored.isFinite, restored != 0 else {
                    throw NumericsError.unsupported("A nonzero matrix coordinate is outside binary64 range after restoring its units.")
                }
                values[row][j] = restored
            }
        }
    }
}

extension Matrix {
    func eliminationScales(_ working: inout [[Double]]) throws -> MatrixEliminationScales {
        let maxima = values.map { $0.lazy.map(abs).max() ?? 0 }
        let lower = Double.leastNormalMagnitude.squareRoot(), upper = Double.greatestFiniteMagnitude.squareRoot()
        let extreme = working.joined().contains { $0 != 0 && (abs($0) < lower || abs($0) > upper) }
        var rowWeights = maxima.map { $0 > 0 ? log($0) : -Double.infinity }
        var columns: [Int] = []
        var determinantExponent = 0
        if extreme {
            let rows = maxima.map { $0 == 0 ? 0 : $0.exponent }
            for j in working[0].indices {
                try Task.checkCancellation()
                var low = Int.max, high = Int.min
                for i in working.indices where working[i][j] != 0 {
                    let exponent = working[i][j].exponent - rows[i]
                    low = min(low, exponent)
                    high = max(high, exponent)
                }
                if high == Int.min { columns.append(0); continue }
                // Keep every scaled nonzero entry normal. If a single column
                // spans too many powers, preserve the original data instead
                // of rounding a small component to zero just to equilibrate.
                let shift = min(high, low - Double.leastNormalMagnitude.exponent)
                guard high - shift <= Double.greatestFiniteMagnitude.exponent else {
                    columns = []
                    break
                }
                columns.append(shift)
            }
            if !columns.isEmpty {
                for i in working.indices {
                    try Task.checkCancellation()
                    for j in columns.indices where working[i][j] != 0 {
                        let value = working[i][j]
                        working[i][j] = Double(sign: value.sign, exponent: value.exponent - rows[i] - columns[j],
                                               significand: value.significand)
                    }
                }
                rowWeights = maxima.map { $0 > 0 ? log($0.significand) : -Double.infinity }
                determinantExponent = rows.reduce(0, +) + columns.prefix(columnCount).reduce(0, +)
            }
        }
        let columnWeights = (0..<columnCount).map { j in
            working.indices.compactMap { i -> Double? in
                working[i][j] == 0 ? nil : log(abs(working[i][j])) - rowWeights[i]
            }.max() ?? -Double.infinity
        }
        return MatrixEliminationScales(rows: rowWeights, columns: columnWeights,
                                       columnExponents: columns, determinantExponent: determinantExponent)
    }
}
