import Foundation

public enum NumericsError: Error, LocalizedError, Equatable, Sendable, CustomStringConvertible {
    case invalidArgument(String)
    case dimensionMismatch(String)
    case singularMatrix
    case nonFiniteResult
    case notConverged(String)
    case unsupported(String)
    public var errorDescription: String? { description }

    public var description: String {
        switch self {
        case .invalidArgument(let message), .dimensionMismatch(let message), .notConverged(let message), .unsupported(let message): message
        case .singularMatrix: "Matrix is singular to the requested tolerance."
        case .nonFiniteResult: "The computation produced a non-finite result."
        }
    }
}

/// A finite, nonempty rectangular real matrix. All algorithms use IEEE 754 binary64.
public struct Matrix: Codable, Equatable, Sendable {
    public let values: [[Double]]
    public var rowCount: Int { values.count }
    public var columnCount: Int { values[0].count }
    public var isSquare: Bool { rowCount == columnCount }

    public init(_ values: [[Double]]) throws {
        guard let first = values.first, !first.isEmpty, values.allSatisfy({ $0.count == first.count }) else {
            throw NumericsError.invalidArgument("A matrix must have nonempty rows of equal length.")
        }
        guard values.joined().allSatisfy(\.isFinite) else { throw NumericsError.invalidArgument("Matrix entries must be finite.") }
        self.values = values
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(container.decode([[Double]].self, forKey: .values))
    }

    public static func identity(_ size: Int) throws -> Matrix {
        guard size > 0 else { throw NumericsError.invalidArgument("Matrix dimension must be positive.") }
        return try Matrix((0..<size).map { i in (0..<size).map { j in i == j ? 1.0 : 0.0 } })
    }

    public subscript(row: Int, column: Int) -> Double { values[row][column] }
    public func transposed() throws -> Matrix { try Matrix((0..<columnCount).map { j in values.map { $0[j] } }) }
    public func scaled(by scalar: Double) throws -> Matrix { try Matrix(values.map { $0.map { $0 * scalar } }) }
    public func adding(_ other: Matrix) throws -> Matrix {
        guard rowCount == other.rowCount, columnCount == other.columnCount else { throw NumericsError.dimensionMismatch("Addition requires equal matrix dimensions.") }
        return try Matrix((0..<rowCount).map { i in (0..<columnCount).map { j in values[i][j] + other.values[i][j] } })
    }
    public func subtracting(_ other: Matrix) throws -> Matrix { try adding(other.scaled(by: -1)) }
    public func multiplied(by other: Matrix) throws -> Matrix {
        guard columnCount == other.rowCount else { throw NumericsError.dimensionMismatch("Inner matrix dimensions must match.") }
        var result = Array(repeating: Array(repeating: 0.0, count: other.columnCount), count: rowCount)
        for i in 0..<rowCount {
            for j in 0..<other.columnCount {
                var sum = 0.0, correction = 0.0
                for k in 0..<columnCount {
                    let adjusted = values[i][k] * other.values[k][j] - correction
                    let next = sum + adjusted
                    correction = (next - sum) - adjusted
                    sum = next
                }
                result[i][j] = sum
            }
        }
        return try Matrix(result)
    }

    public func multiplied(by vector: [Double]) throws -> [Double] {
        guard vector.count == columnCount else { throw NumericsError.dimensionMismatch("Vector length must equal the number of columns.") }
        guard vector.allSatisfy(\.isFinite) else { throw NumericsError.invalidArgument("Vector entries must be finite.") }
        let result = values.map { zip($0, vector).reduce(0.0) { $0 + $1.0 * $1.1 } }
        guard result.allSatisfy(\.isFinite) else { throw NumericsError.nonFiniteResult }
        return result
    }

    /// LU elimination with row/column-scaled pivot selection. Binary exponent
    /// accumulation avoids intermediate overflow when the determinant itself is finite.
    public func determinant(tolerance: Double = 1e-12) throws -> Double {
        try validateTolerance(tolerance)
        guard isSquare else { throw NumericsError.dimensionMismatch("A determinant requires a square matrix.") }
        var a = values, sign = 1.0
        let scales = pivotLogScales(), threshold = log(tolerance)
        var rowScales = scales.rows
        for k in 0..<rowCount {
            let pivot = (k..<rowCount).max { pivotScore(a[$0][k], rowScale: rowScales[$0], columnScale: scales.columns[k]) < pivotScore(a[$1][k], rowScale: rowScales[$1], columnScale: scales.columns[k]) }!
            if pivotScore(a[pivot][k], rowScale: rowScales[pivot], columnScale: scales.columns[k]) <= threshold { return 0 }
            if pivot != k { a.swapAt(pivot, k); rowScales.swapAt(pivot, k); sign = -sign }
            if k + 1 < rowCount {
                for i in (k + 1)..<rowCount {
                    let multiplier = a[i][k] / a[k][k]
                    for j in (k + 1)..<columnCount { a[i][j] -= multiplier * a[k][j] }
                    a[i][k] = 0
                }
            }
            guard a.joined().allSatisfy(\.isFinite) else { throw NumericsError.nonFiniteResult }
        }
        var significand = 1.0, exponent = 0
        for i in 0..<rowCount {
            let diagonal = a[i][i]
            if diagonal < 0 { sign = -sign }
            let product = significand * diagonal.significand
            let combined = exponent.addingReportingOverflow(diagonal.exponent)
            guard !combined.overflow else { throw NumericsError.nonFiniteResult }
            let normalizedExponent = combined.partialValue.addingReportingOverflow(product.exponent)
            guard !normalizedExponent.overflow else { throw NumericsError.nonFiniteResult }
            exponent = normalizedExponent.partialValue
            significand = product.significand
        }
        let result = Double(sign: sign < 0 ? .minus : .plus, exponent: exponent, significand: significand)
        guard result.isFinite else { throw NumericsError.nonFiniteResult }
        guard result != 0 else { throw NumericsError.unsupported("The nonzero determinant is smaller than binary64 can represent; it was not classified as zero.") }
        return result
    }

    public func inverse(tolerance: Double = 1e-12) throws -> Matrix {
        guard isSquare else { throw NumericsError.dimensionMismatch("An inverse requires a square matrix.") }
        let unit = try Matrix.identity(rowCount)
        let reduced = try elimination(augment: unit.values, tolerance: tolerance)
        guard reduced.pivots.count == rowCount else { throw NumericsError.singularMatrix }
        return try Matrix(reduced.rows.map { Array($0.dropFirst(columnCount)) })
    }

    public func rref(tolerance: Double = 1e-12) throws -> RowReduction {
        let reduced = try elimination(augment: nil, tolerance: tolerance)
        return RowReduction(matrix: try Matrix(reduced.rows), pivotColumns: reduced.pivots, tolerance: tolerance)
    }

    public func solve(_ rightHandSide: [Double], tolerance: Double = 1e-12) throws -> LinearSolution {
        guard rightHandSide.count == rowCount, rightHandSide.allSatisfy(\.isFinite) else { throw NumericsError.dimensionMismatch("The right-hand side must contain one finite value per row.") }
        let reduced = try elimination(augment: rightHandSide.map { [$0] }, tolerance: tolerance)
        for i in reduced.pivots.count..<rowCount where abs(reduced.rows[i][columnCount]) > tolerance * reduced.augmentationScales[i] {
            return LinearSolution(kind: .none, particular: nil, nullspaceBasis: [], rank: reduced.pivots.count, maximumResidual: nil)
        }
        var particular = Array(repeating: 0.0, count: columnCount)
        for (i, pivot) in reduced.pivots.enumerated() { particular[pivot] = reduced.rows[i][columnCount] }
        let free = (0..<columnCount).filter { !reduced.pivots.contains($0) }
        let basis: [[Double]] = free.map { column in
            var vector = Array(repeating: 0.0, count: columnCount)
            vector[column] = 1
            for (row, pivot) in reduced.pivots.enumerated() { vector[pivot] = -reduced.rows[row][column] }
            return vector
        }
        let calculated = try multiplied(by: particular)
        let residual = zip(calculated, rightHandSide).map { abs($0.0 - $0.1) }.max() ?? 0
        return LinearSolution(kind: free.isEmpty ? .unique : .infinite, particular: particular, nullspaceBasis: basis, rank: reduced.pivots.count, maximumResidual: residual)
    }

    public func nullspace(tolerance: Double = 1e-12) throws -> [[Double]] {
        try solve(Array(repeating: 0, count: rowCount), tolerance: tolerance).nullspaceBasis
    }

    /// Householder QR; overdetermined full-column-rank real least squares.
    public func leastSquares(_ rhs: [Double], tolerance: Double = 1e-12) throws -> [Double] {
        try leastSquaresFactorization(rhs, tolerance: tolerance).solution
    }

    /// The same QR factorization also supplies its triangular factor for
    /// regression uncertainty, without forming the squared-condition X'X.
    func leastSquaresFactorization(_ rhs: [Double], tolerance: Double = 1e-12) throws -> (solution: [Double], upper: [[Double]]) {
        try validateTolerance(tolerance)
        guard rowCount >= columnCount, rhs.count == rowCount, rhs.allSatisfy(\.isFinite) else { throw NumericsError.dimensionMismatch("Least squares requires rows >= columns and one finite response per row.") }
        var a = values, b = rhs
        let scale = values.joined().map(abs).max() ?? 0
        for k in 0..<columnCount {
            try Task.checkCancellation()
            let norm = (k..<rowCount).reduce(0.0) { hypot($0, a[$1][k]) }
            guard norm > tolerance * scale else { throw NumericsError.singularMatrix }
            let alpha = a[k][k] >= 0 ? -norm : norm
            var v = (k..<rowCount).map { a[$0][k] }
            v[0] -= alpha
            let vNorm = v.reduce(0.0) { hypot($0, $1) }
            guard vNorm > 0 else { throw NumericsError.singularMatrix }
            v = v.map { $0 / vNorm }
            for j in k..<columnCount {
                let dot = (k..<rowCount).reduce(0.0) { $0 + v[$1 - k] * a[$1][j] }
                for i in k..<rowCount { a[i][j] -= 2 * v[i - k] * dot }
            }
            let dot = (k..<rowCount).reduce(0.0) { $0 + v[$1 - k] * b[$1] }
            for i in k..<rowCount { b[i] -= 2 * v[i - k] * dot }
        }
        var x = Array(repeating: 0.0, count: columnCount)
        for i in stride(from: columnCount - 1, through: 0, by: -1) {
            var remainder = b[i]
            if i + 1 < columnCount { for j in (i + 1)..<columnCount { remainder -= a[i][j] * x[j] } }
            x[i] = remainder / a[i][i]
        }
        guard x.allSatisfy(\.isFinite) else { throw NumericsError.nonFiniteResult }
        let upper = (0..<columnCount).map { i in (0..<columnCount).map { j in j < i ? 0 : a[i][j] } }
        return (x, upper)
    }

    /// Jacobi rotations for real symmetric matrices. Eigenvectors are matrix columns.
    public func eigendecompositionSymmetric(tolerance: Double = 1e-12, maxIterations: Int = 10000) throws -> EigenDecomposition {
        try validateTolerance(tolerance)
        guard isSquare else { throw NumericsError.dimensionMismatch("Eigendecomposition requires a square matrix.") }
        guard maxIterations > 0 else { throw NumericsError.invalidArgument("The iteration limit must be positive.") }
        let scale = values.joined().map(abs).max() ?? 0
        for i in 0..<rowCount {
            for j in 0..<rowCount where abs(values[i][j] - values[j][i]) > tolerance * max(scale, Double.leastNormalMagnitude) {
                throw NumericsError.unsupported("This eigenvalue algorithm accepts real symmetric matrices only.")
            }
        }
        var a = values, v = try Matrix.identity(rowCount).values
        var iterations = 0, converged = rowCount == 1
        if rowCount > 1 {
            while iterations < maxIterations {
                var p = 0, q = 1, largest = abs(a[0][1])
                for i in 0..<rowCount {
                    if i + 1 < rowCount {
                        for j in (i + 1)..<rowCount where abs(a[i][j]) > largest { p = i; q = j; largest = abs(a[i][j]) }
                    }
                }
                if largest <= tolerance * max(scale, Double.leastNormalMagnitude) { converged = true; break }
                let tau = (a[q][q] - a[p][p]) / (2 * a[p][q])
                let t = (tau >= 0 ? 1.0 : -1.0) / (abs(tau) + hypot(1, tau))
                let c = 1 / sqrt(1 + t * t), s = t * c
                let app = a[p][p], aqq = a[q][q], apq = a[p][q]
                a[p][p] = app - t * apq; a[q][q] = aqq + t * apq
                a[p][q] = 0; a[q][p] = 0
                for k in 0..<rowCount where k != p && k != q {
                    let akp = a[k][p], akq = a[k][q]
                    a[k][p] = c * akp - s * akq; a[p][k] = a[k][p]
                    a[k][q] = s * akp + c * akq; a[q][k] = a[k][q]
                }
                for k in 0..<rowCount {
                    let vkp = v[k][p], vkq = v[k][q]
                    v[k][p] = c * vkp - s * vkq; v[k][q] = s * vkp + c * vkq
                }
                iterations += 1
            }
        }
        guard converged else { throw NumericsError.notConverged("Symmetric eigendecomposition reached its iteration limit.") }
        let order = (0..<rowCount).sorted { a[$0][$0] < a[$1][$1] }
        let eigenvalues = order.map { a[$0][$0] }
        let vectors = try Matrix((0..<rowCount).map { row in order.map { v[row][$0] } })
        var residual = 0.0
        for j in 0..<rowCount {
            let vector = (0..<rowCount).map { vectors.values[$0][j] }
            let av = try multiplied(by: vector)
            for i in 0..<rowCount { residual = max(residual, abs(av[i] - eigenvalues[j] * vector[i])) }
        }
        return EigenDecomposition(eigenvalues: eigenvalues, eigenvectors: vectors, maximumResidual: residual, iterations: iterations)
    }

    /// Logarithmic equilibration scores avoid underflow while comparing very different units.
    private func pivotLogScales() -> (rows: [Double], columns: [Double]) {
        let rows = values.map { row in let scale = row.map(abs).max() ?? 0; return scale > 0 ? log(scale) : -Double.infinity }
        let columns = (0..<columnCount).map { column in
            (0..<rowCount).compactMap { row -> Double? in
                values[row][column] == 0 ? nil : log(abs(values[row][column])) - rows[row]
            }.max() ?? -Double.infinity
        }
        return (rows, columns)
    }
    private func pivotScore(_ value: Double, rowScale: Double, columnScale: Double) -> Double {
        value == 0 ? -Double.infinity : log(abs(value)) - rowScale - columnScale
    }

    private func elimination(augment: [[Double]]?, tolerance: Double) throws -> (rows: [[Double]], pivots: [Int], augmentationScales: [Double]) {
        try validateTolerance(tolerance)
        var a = values.enumerated().map { index, row in row + (augment?[index] ?? []) }
        let width = a[0].count
        let scales = pivotLogScales(), threshold = log(tolerance)
        var rowScales = scales.rows
        var augmentationScales = (0..<rowCount).map { index -> Double in
            guard let row = augment?[index] else { return 0 }
            return row.map(abs).max() ?? 0
        }
        var pivotRow = 0, pivots: [Int] = []
        for column in 0..<columnCount {
            if pivotRow >= rowCount { break }
            let selected = (pivotRow..<rowCount).max { pivotScore(a[$0][column], rowScale: rowScales[$0], columnScale: scales.columns[column]) < pivotScore(a[$1][column], rowScale: rowScales[$1], columnScale: scales.columns[column]) }!
            if pivotScore(a[selected][column], rowScale: rowScales[selected], columnScale: scales.columns[column]) <= threshold { continue }
            if selected != pivotRow { a.swapAt(selected, pivotRow); rowScales.swapAt(selected, pivotRow); augmentationScales.swapAt(selected, pivotRow) }
            let divisor = a[pivotRow][column]
            for j in column..<width { a[pivotRow][j] /= divisor }
            augmentationScales[pivotRow] /= abs(divisor)
            a[pivotRow][column] = 1
            for i in 0..<rowCount where i != pivotRow {
                let factor = a[i][column]
                for j in column..<width { a[i][j] -= factor * a[pivotRow][j] }
                augmentationScales[i] += abs(factor) * augmentationScales[pivotRow]
                a[i][column] = 0
            }
            guard a.joined().allSatisfy(\.isFinite), augmentationScales.allSatisfy(\.isFinite) else { throw NumericsError.nonFiniteResult }
            pivots.append(column); pivotRow += 1
        }
        guard a.joined().allSatisfy(\.isFinite) else { throw NumericsError.nonFiniteResult }
        return (a, pivots, augmentationScales)
    }
}

public struct RowReduction: Codable, Sendable {
    public let matrix: Matrix
    public let pivotColumns: [Int]
    public let tolerance: Double
    public var rank: Int { pivotColumns.count }
}
public struct LinearSolution: Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case unique, infinite, none }
    public let kind: Kind
    public let particular: [Double]?
    public let nullspaceBasis: [[Double]]
    public let rank: Int
    public let maximumResidual: Double?
}
public struct EigenDecomposition: Codable, Sendable {
    public let eigenvalues: [Double]
    public let eigenvectors: Matrix
    public let maximumResidual: Double
    public let iterations: Int
}

func validateTolerance(_ tolerance: Double) throws {
    guard tolerance > 0, tolerance < 1, tolerance.isFinite else { throw NumericsError.invalidArgument("Tolerance must be finite and between zero and one.") }
}
