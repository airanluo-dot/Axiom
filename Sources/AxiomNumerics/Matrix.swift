import Foundation
import AxiomMath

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

/// A finite, nonempty rectangular real matrix with IEEE 754 binary64 inputs
/// and outputs. Risky dot products use the shared native precision fallback.
public struct Matrix: Codable, Equatable, Sendable {
    public let values: [[Double]]
    public var rowCount: Int { values.count }
    public var columnCount: Int { values[0].count }
    public var isSquare: Bool { rowCount == columnCount }
    private var hasOnlyDiagonalEntries: Bool {
        values.enumerated().allSatisfy { i, row in row.enumerated().allSatisfy { j, value in i == j || value == 0 } }
    }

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
                result[i][j] = try MatrixAccumulation.dot(count: columnCount) { k in
                    (values[i][k], other.values[k][j])
                }
            }
        }
        return try Matrix(result)
    }

    public func multiplied(by vector: [Double]) throws -> [Double] {
        guard vector.count == columnCount else { throw NumericsError.dimensionMismatch("Vector length must equal the number of columns.") }
        guard vector.allSatisfy(\.isFinite) else { throw NumericsError.invalidArgument("Vector entries must be finite.") }
        return try values.map { row in
            try MatrixAccumulation.dot(count: columnCount) { (row[$0], vector[$0]) }
        }
    }

    public func trace() throws -> Double {
        guard isSquare else { throw NumericsError.dimensionMismatch("Trace requires a square matrix.") }
        return try MatrixAccumulation.dot(count: rowCount) { (values[$0][$0], 1) }
    }

    /// LU elimination with row/column-scaled pivot selection. Binary exponent
    /// accumulation avoids intermediate overflow when the determinant itself is finite.
    public func determinant(tolerance: Double = 1e-12) throws -> Double {
        try validateTolerance(tolerance)
        guard isSquare else { throw NumericsError.dimensionMismatch("A determinant requires a square matrix.") }
        do { return try numericalDeterminant(tolerance: tolerance) }
        catch MatrixRangeReplay.required {
            let result = try replayElimination(augment: nil, tolerance: tolerance, restoreRows: false, determinantOnly: true)
            guard let determinant = result.determinant else { throw NumericsError.nonFiniteResult }
            return determinant
        }
    }

    private func numericalDeterminant(tolerance: Double) throws -> Double {
        var a = values, sign = 1.0
        let scales = try eliminationScales(&a), threshold = log(tolerance)
        var rowScales = scales.rows
        for k in 0..<rowCount {
            try Task.checkCancellation()
            let pivot = (k..<rowCount).max { pivotScore(a[$0][k], rowScale: rowScales[$0], columnScale: scales.columns[k]) < pivotScore(a[$1][k], rowScale: rowScales[$1], columnScale: scales.columns[k]) }!
            if pivotScore(a[pivot][k], rowScale: rowScales[pivot], columnScale: scales.columns[k]) <= threshold { return 0 }
            if pivot != k { a.swapAt(pivot, k); rowScales.swapAt(pivot, k); sign = -sign }
            if k + 1 < rowCount {
                for i in (k + 1)..<rowCount {
                    let multiplier = try MatrixRangeReplay.quotient(a[i][k], a[k][k])
                    for j in (k + 1)..<columnCount { a[i][j] -= try MatrixRangeReplay.product(multiplier, a[k][j]) }
                    a[i][k] = 0
                }
            }
            guard a.joined().allSatisfy(\.isFinite) else { throw MatrixRangeReplay.required }
        }
        var significand = 1.0, exponent = scales.determinantExponent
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

    public func rank(tolerance: Double = 1e-12) throws -> Int {
        try elimination(augment: nil, tolerance: tolerance, restoreRows: false).pivots.count
    }

    public func solve(_ rightHandSide: [Double], tolerance: Double = 1e-12) throws -> LinearSolution {
        guard rightHandSide.count == rowCount, rightHandSide.allSatisfy(\.isFinite) else { throw NumericsError.dimensionMismatch("The right-hand side must contain one finite value per row.") }
        let reduced = try elimination(augment: rightHandSide.map { [$0] }, tolerance: tolerance)
        if reduced.inconsistent {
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

    public func rowSpace(tolerance: Double = 1e-12) throws -> [[Double]] {
        let reduced = try rref(tolerance: tolerance)
        return Array(reduced.matrix.values.prefix(reduced.rank))
    }

    public func columnSpace(tolerance: Double = 1e-12) throws -> [[Double]] {
        let reduced = try elimination(augment: nil, tolerance: tolerance, restoreRows: false)
        return reduced.pivots.map { column in values.map { $0[column] } }
    }

    /// Householder QR; overdetermined full-column-rank real least squares.
    public func leastSquares(_ rhs: [Double], tolerance: Double = 1e-12) throws -> [Double] {
        try leastSquaresFactorization(rhs, tolerance: tolerance).solution
    }

    /// The triangular factor is kept scaled: A = Q * upper * upperScale.
    /// Regression uncertainty consumes that scale explicitly rather than
    /// forming X'X or overflowing a representable solution's intermediate R.
    func leastSquaresFactorization(_ rhs: [Double], tolerance: Double = 1e-12) throws -> LeastSquaresFactorization {
        try validateTolerance(tolerance)
        guard rowCount >= columnCount, rhs.count == rowCount, rhs.allSatisfy(\.isFinite) else { throw NumericsError.dimensionMismatch("Least squares requires rows >= columns and one finite response per row.") }
        let scale = values.joined().map(abs).max() ?? 0
        guard scale > 0 else { throw NumericsError.singularMatrix }
        if hasOnlyDiagonalEntries {
            // No mixed-coordinate projection is needed. Preserve independently
            // representable response components even across a huge unit range.
            for i in 0..<columnCount where abs(values[i][i]) / scale <= tolerance { throw NumericsError.singularMatrix }
            let solution = try (0..<columnCount).map { i in
                try linearAlgebraRescale(rhs[i], multiply: 1, divide: abs(values[i][i])) * (values[i][i] < 0 ? -1 : 1)
            }
            let upper = (0..<columnCount).map { i in (0..<columnCount).map { j in i == j ? values[i][i] / scale : 0 } }
            return LeastSquaresFactorization(solution: solution, upper: upper, upperScale: scale, method: "Analytic diagonal QR least squares")
        }
        let responseMagnitude = rhs.map(abs).max() ?? 0
        let responseScale = linearAlgebraResponseScale(responseMagnitude)
        let normalized = try values.map { try $0.map { try linearAlgebraNormalize($0, by: scale, tolerance: tolerance) } }
        let response = try rhs.map { try linearAlgebraNormalize($0, by: responseScale, tolerance: tolerance) }
        let factor: (solution: [Double], upper: [[Double]], method: String)
        #if canImport(Accelerate)
        factor = try Self.acceleratedQR(normalized, response: response, tolerance: tolerance)
        #else
        factor = try Self.portableQR(normalized, response: response, tolerance: tolerance)
        #endif
        let solution = try factor.solution.map { try linearAlgebraRescale($0, multiply: responseScale, divide: scale) }
        return LeastSquaresFactorization(solution: solution, upper: factor.upper, upperScale: scale, method: factor.method)
    }

    private static func portableQR(_ normalized: [[Double]], response: [Double], tolerance: Double) throws -> (solution: [Double], upper: [[Double]], method: String) {
        var a = normalized, b = response
        let rowCount = a.count, columnCount = a[0].count
        for k in 0..<columnCount {
            try Task.checkCancellation()
            let norm = (k..<rowCount).reduce(0.0) { hypot($0, a[$1][k]) }
            guard norm > tolerance else { throw NumericsError.singularMatrix }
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
        return (x, upper, "Scaled portable Householder QR")
    }

    /// Native LAPACK on macOS; a supplied iteration limit selects the portable
    /// Jacobi implementation so that the explicit budget remains enforceable.
    /// Eigenvectors are matrix columns. LAPACK does not report iteration counts.
    public func eigendecompositionSymmetric(tolerance: Double = 1e-12, maxIterations: Int? = nil) throws -> EigenDecomposition {
        try validateTolerance(tolerance)
        guard isSquare else { throw NumericsError.dimensionMismatch("Eigendecomposition requires a square matrix.") }
        if let maxIterations, maxIterations <= 0 { throw NumericsError.invalidArgument("The iteration limit must be positive.") }
        if hasOnlyDiagonalEntries {
            let order = (0..<rowCount).sorted { values[$0][$0] < values[$1][$1] }
            let vectors = try Matrix((0..<rowCount).map { i in order.map { $0 == i ? 1.0 : 0.0 } })
            return EigenDecomposition(eigenvalues: order.map { values[$0][$0] }, eigenvectors: vectors,
                maximumResidual: 0, maximumRelativeResidual: 0, iterations: 0,
                method: "Analytic diagonal symmetric eigendecomposition")
        }
        let magnitude = values.joined().map(abs).max() ?? 0
        let scale = magnitude > 0 ? magnitude : 1
        let normalized = try values.map { try $0.map { try linearAlgebraNormalize($0, by: scale, tolerance: tolerance) } }
        for i in 0..<rowCount {
            for j in 0..<rowCount where abs(normalized[i][j] - normalized[j][i]) > tolerance {
                throw NumericsError.unsupported("This eigenvalue algorithm accepts real symmetric matrices only.")
            }
        }
        let factor: (values: [Double], vectors: [[Double]], iterations: Int?, method: String)
        #if canImport(Accelerate)
        if maxIterations == nil {
            let native = try Self.acceleratedSymmetricEigen(normalized)
            factor = (native.values, native.vectors, nil, "Apple Accelerate LAPACK DSYEV; scaled input")
        } else {
            factor = try Self.portableSymmetricEigen(normalized, tolerance: tolerance, maxIterations: maxIterations!)
        }
        #else
        factor = try Self.portableSymmetricEigen(normalized, tolerance: tolerance, maxIterations: maxIterations ?? 10_000)
        #endif
        let eigenvalues = try factor.values.map { try linearAlgebraRescale($0, multiply: scale) }
        let vectors = try Matrix(factor.vectors)
        let matrixNorm = normalized.map { $0.reduce(0.0) { $0 + abs($1) } }.max() ?? 0
        var scaledResidual = 0.0, relativeResidual = 0.0
        for j in 0..<rowCount {
            try Task.checkCancellation()
            let vector = (0..<rowCount).map { vectors.values[$0][j] }
            let vectorNorm = vector.map(abs).max() ?? 0
            guard vectorNorm > 0 else { throw NumericsError.notConverged("An eigenvector has zero norm.") }
            var columnResidual = 0.0
            for i in 0..<rowCount {
                let av = (0..<rowCount).reduce(0.0) { $0.addingProduct(normalized[i][$1], vector[$1]) }
                columnResidual = max(columnResidual, abs(av - factor.values[j] * vector[i]))
            }
            let denominator = (matrixNorm + abs(factor.values[j])) * vectorNorm
            relativeResidual = max(relativeResidual, denominator > 0 ? columnResidual / denominator : columnResidual)
            scaledResidual = max(scaledResidual, columnResidual)
        }
        let residual = try linearAlgebraRescale(scaledResidual, multiply: scale)
        guard residual.isFinite, relativeResidual.isFinite else { throw NumericsError.nonFiniteResult }
        let residualBudget = max(tolerance, 64 * Double.ulpOfOne) * Double(rowCount)
        guard relativeResidual <= residualBudget else { throw NumericsError.notConverged("Symmetric eigenpairs exceed their scaled residual budget.") }
        return EigenDecomposition(eigenvalues: eigenvalues, eigenvectors: vectors, maximumResidual: residual,
                                  maximumRelativeResidual: relativeResidual, iterations: factor.iterations, method: factor.method)
    }

    private static func portableSymmetricEigen(_ normalized: [[Double]], tolerance: Double, maxIterations: Int) throws -> (values: [Double], vectors: [[Double]], iterations: Int?, method: String) {
        let rowCount = normalized.count
        // Use the validated upper triangle on both implementations. Residuals
        // are still measured against every entry of the original input.
        var a = (0..<rowCount).map { i in (0..<rowCount).map { j in normalized[min(i, j)][max(i, j)] } }
        var v = try Matrix.identity(rowCount).values, iterations = 0
        if rowCount > 1 {
            while true {
                try Task.checkCancellation()
                var p = 0, q = 1, largest = abs(a[0][1])
                for i in 0..<rowCount {
                    if i + 1 < rowCount {
                        for j in (i + 1)..<rowCount where abs(a[i][j]) > largest { p = i; q = j; largest = abs(a[i][j]) }
                    }
                }
                if largest <= tolerance { break }
                guard iterations < maxIterations else { throw NumericsError.notConverged("Symmetric eigendecomposition reached its iteration limit.") }
                let app = a[p][p], aqq = a[q][q], apq = a[p][q]
                let difference = (aqq - app) / 2
                let t = difference == 0 ? (apq < 0 ? -1.0 : 1.0)
                    : (difference > 0 ? apq : -apq) / (abs(difference) + hypot(difference, apq))
                let c = 1 / sqrt(1 + t * t), s = t * c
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
        let order = (0..<rowCount).sorted { a[$0][$0] < a[$1][$1] }
        let eigenvalues = order.map { a[$0][$0] }
        let vectors = (0..<rowCount).map { row in order.map { v[row][$0] } }
        guard eigenvalues.allSatisfy(\.isFinite), vectors.joined().allSatisfy(\.isFinite) else { throw NumericsError.nonFiniteResult }
        return (eigenvalues, vectors, iterations, "Scaled portable symmetric Jacobi rotations")
    }

    private func pivotScore(_ value: Double, rowScale: Double, columnScale: Double) -> Double {
        value == 0 ? -Double.infinity : log(abs(value)) - rowScale - columnScale
    }

    private func elimination(augment: [[Double]]?, tolerance: Double, restoreRows: Bool = true) throws
        -> (rows: [[Double]], pivots: [Int], inconsistent: Bool) {
        try validateTolerance(tolerance)
        do { return try numericalElimination(augment: augment, tolerance: tolerance, restoreRows: restoreRows) }
        catch MatrixRangeReplay.required {
            let replay = try replayElimination(augment: augment, tolerance: tolerance, restoreRows: restoreRows)
            return (replay.rows, replay.pivots, replay.inconsistent)
        }
    }

    private func numericalElimination(augment: [[Double]]?, tolerance: Double, restoreRows: Bool) throws
        -> (rows: [[Double]], pivots: [Int], inconsistent: Bool) {
        var a = values.enumerated().map { index, row in row + (augment?[index] ?? []) }
        let width = a[0].count
        let scales = try eliminationScales(&a), threshold = log(tolerance)
        var rowScales = scales.rows
        var augmentationScales = (0..<rowCount).map { index -> Double in
            a[index].dropFirst(columnCount).map(abs).max() ?? 0
        }
        var pivotRow = 0, pivots: [Int] = []
        for column in 0..<columnCount {
            try Task.checkCancellation()
            if pivotRow >= rowCount { break }
            let selected = (pivotRow..<rowCount).max { pivotScore(a[$0][column], rowScale: rowScales[$0], columnScale: scales.columns[column]) < pivotScore(a[$1][column], rowScale: rowScales[$1], columnScale: scales.columns[column]) }!
            if pivotScore(a[selected][column], rowScale: rowScales[selected], columnScale: scales.columns[column]) <= threshold {
                // The active column is zero at the requested relative rank
                // tolerance. Do not leave a spurious leading entry in RREF.
                for row in pivotRow..<rowCount { a[row][column] = 0 }
                continue
            }
            if selected != pivotRow { a.swapAt(selected, pivotRow); rowScales.swapAt(selected, pivotRow); augmentationScales.swapAt(selected, pivotRow) }
            let divisor = a[pivotRow][column]
            // Form the row multiplier before normalizing the pivot row.
            // Matching pivot entries then cancel equal right-hand sides
            // exactly, even if 1/divisor cannot be represented exactly.
            for i in 0..<rowCount where i != pivotRow && a[i][column] != 0 {
                let factor = try MatrixRangeReplay.quotient(a[i][column], divisor)
                for j in (column + 1)..<width { a[i][j] -= try MatrixRangeReplay.product(factor, a[pivotRow][j]) }
                augmentationScales[i] += try MatrixRangeReplay.product(abs(factor), augmentationScales[pivotRow])
                a[i][column] = 0
            }
            for j in (column + 1)..<width { a[pivotRow][j] = try MatrixRangeReplay.quotient(a[pivotRow][j], divisor) }
            augmentationScales[pivotRow] = try MatrixRangeReplay.quotient(augmentationScales[pivotRow], abs(divisor))
            a[pivotRow][column] = 1
            guard a.joined().allSatisfy(\.isFinite), augmentationScales.allSatisfy(\.isFinite) else { throw MatrixRangeReplay.required }
            pivots.append(column); pivotRow += 1
        }
        guard a.joined().allSatisfy(\.isFinite) else { throw MatrixRangeReplay.required }
        if width == columnCount + 1 {
            for i in pivots.count..<rowCount {
                let bound = try MatrixRangeReplay.product(tolerance, augmentationScales[i])
                if abs(a[i][columnCount]) > bound { return ([], pivots, true) }
            }
        }
        if restoreRows { try scales.restore(&a, pivots: pivots) }
        return (a, pivots, false)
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
    /// max_j ||A*v_j-lambda_j*v_j||∞ / ((||A||∞+|lambda_j|)*||v_j||∞).
    public let maximumRelativeResidual: Double
    /// Nil when the selected native routine does not expose an iteration count.
    public let iterations: Int?
    public let method: String
}

struct LeastSquaresFactorization {
    let solution: [Double]
    let upper: [[Double]]
    let upperScale: Double
    let method: String
}

func linearAlgebraNormalize(_ value: Double, by scale: Double, tolerance: Double) throws -> Double {
    if scale == 1 { return value }
    let normalized = value / scale
    let relativeResolution = normalized == 0 ? Double.infinity : normalized.ulp / abs(normalized)
    guard value == 0 || (normalized != 0 && relativeResolution <= max(tolerance / 8, 8 * Double.ulpOfOne)) else {
        throw NumericsError.unsupported("The current binary64 working scale cannot preserve a nonzero input component at sufficient relative resolution; the input is not classified as singular.")
    }
    return normalized
}

private func linearAlgebraResponseScale(_ magnitude: Double) -> Double {
    if magnitude == 0 { return 1 }
    let upper = Double.greatestFiniteMagnitude.squareRoot()
    if magnitude > upper {
        return Double(sign: .plus, exponent: magnitude.exponent - upper.exponent + 1, significand: 1)
    }
    if magnitude < Double.leastNormalMagnitude.squareRoot() {
        return Double(sign: .plus, exponent: magnitude.exponent, significand: 1)
    }
    return 1
}

/// Avoid an overflowing intermediate multiply/divide when the final value is finite.
func linearAlgebraRescale(_ value: Double, multiply: Double, divide: Double = 1) throws -> Double {
    guard value.isFinite, multiply.isFinite, divide.isFinite, multiply > 0, divide > 0 else { throw NumericsError.nonFiniteResult }
    if value == 0 { return value }
    let result = Double(sign: value.sign, exponent: value.exponent + multiply.exponent - divide.exponent,
                        significand: abs(value.significand * multiply.significand / divide.significand))
    guard result.isFinite else { throw NumericsError.nonFiniteResult }
    return result
}

func validateTolerance(_ tolerance: Double) throws {
    guard tolerance > 0, tolerance < 1, tolerance.isFinite else { throw NumericsError.invalidArgument("Tolerance must be finite and between zero and one.") }
}
