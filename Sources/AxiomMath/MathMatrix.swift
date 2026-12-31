import Foundation

/// A matrix is a distinct mathematical value. A list of lists remains a list
/// until an explicit matrix constructor or a matrix operation consumes it.
public struct MathMatrix: Codable, Sendable, Equatable, CustomStringConvertible {
    public let values: [[MathValue]]
    public var rowCount: Int { values.count }
    public var columnCount: Int { values[0].count }
    public var isSquare: Bool { rowCount == columnCount }
    public var isExact: Bool { values.allSatisfy { $0.allSatisfy { if case .exact = $0 { return true }; return false } } }

    public init(_ values: [[MathValue]]) throws {
        try Task.checkCancellation()
        guard let first = values.first, !first.isEmpty, values.allSatisfy({ $0.count == first.count }) else {
            throw MathError.dimensionMismatch("A matrix requires nonempty rows of equal length")
        }
        guard values.count <= 1024, first.count <= 1024 else { throw MathError.resourceLimit("Matrix dimensions must not exceed 1024") }
        let values = try values.map { row in
            try Task.checkCancellation()
            return try row.map { value -> MathValue in
                if let angle = value.geometryValue, angle.isAngle { return try angle.measure }
                return value
            }
        }
        for (index, row) in values.enumerated() {
            if index & 63 == 0 { try Task.checkCancellation() }
            for value in row {
                switch value {
                case .exact, .real, .complex, .regressionParameter: _ = try checked(value)
                default: throw MathError.domain("Matrix entries must be numeric scalars")
                }
            }
        }
        self.values = values
    }

    /// Explicit matrix inputs accept the same scalar and block rows as the
    /// matrix constructor. Ordinary nested lists retain list semantics.
    public init(matrixInput value: MathValue) throws {
        self = try MatrixBuiltins.matrix(value)
    }

    enum CodingKeys: String, CodingKey { case values }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(container.decode([[MathValue]].self, forKey: .values))
    }
    public var description: String {
        "matrix([" + values.map { "[" + $0.map(\.description).joined(separator: ", ") + "]" }.joined(separator: ", ") + "])"
    }
    public subscript(row: Int, column: Int) -> MathValue { values[row][column] }

    public static func identity(_ size: Int) throws -> MathMatrix {
        guard (1...1024).contains(size) else { throw MathError.domain("Identity size must be in 1...1024") }
        return try MathMatrix((0..<size).map { row in (0..<size).map { column in .integer(row == column ? 1 : 0) } })
    }
    public static func zeros(rows: Int, columns: Int) throws -> MathMatrix {
        guard (1...1024).contains(rows), (1...1024).contains(columns) else { throw MathError.domain("Matrix dimensions must be in 1...1024") }
        return try MathMatrix(Array(repeating: Array(repeating: .integer(0), count: columns), count: rows))
    }
    public func transposed() throws -> MathMatrix {
        try MathMatrix((0..<columnCount).map { column in
            if column & 63 == 0 { try Task.checkCancellation() }
            return values.map { $0[column] }
        })
    }
    public func rows() throws -> [MathMatrix] {
        try values.map { try MathMatrix([$0]) }
    }
    public func columns() throws -> [MathMatrix] {
        try (0..<columnCount).map { column in try MathMatrix(values.map { [$0[column]] }) }
    }
    public func adding(_ other: MathMatrix) throws -> MathMatrix { try combining(other, operation: "+") }
    public func subtracting(_ other: MathMatrix) throws -> MathMatrix { try combining(other, operation: "-") }
    private func combining(_ other: MathMatrix, operation: String) throws -> MathMatrix {
        guard rowCount == other.rowCount, columnCount == other.columnCount else { throw MathError.dimensionMismatch("Matrix addition/subtraction requires equal shapes") }
        var result = values
        for row in 0..<rowCount {
            if row & 15 == 0 { try Task.checkCancellation() }
            for column in 0..<columnCount { result[row][column] = try arithmetic(operation, values[row][column], other.values[row][column]) }
        }
        return try MathMatrix(result)
    }
    public func scaled(by scalar: MathValue) throws -> MathMatrix {
        try mappingScalars(scalar, operation: "*")
    }
    public func divided(by scalar: MathValue) throws -> MathMatrix {
        try mappingScalars(scalar, operation: "/")
    }
    private func mappingScalars(_ scalar: MathValue, operation: String) throws -> MathMatrix {
        switch scalar { case .exact, .real, .complex, .regressionParameter: break; default: throw MathError.domain("A numeric scalar is required") }
        return try MathMatrix(values.map { row in
            try Task.checkCancellation()
            return try row.map { try arithmetic(operation, $0, scalar) }
        })
    }
    public func multiplied(by other: MathMatrix) throws -> MathMatrix {
        try Task.checkCancellation()
        guard columnCount == other.rowCount else { throw MathError.dimensionMismatch("Matrix multiplication requires matching inner dimensions") }
        guard rowCount * columnCount * other.columnCount <= 5_000_000 else { throw MathError.resourceLimit("Matrix multiplication exceeds 5000000 scalar products") }
        var result = Array(repeating: Array(repeating: MathValue.integer(0), count: other.columnCount), count: rowCount)
        for row in 0..<rowCount {
            for column in 0..<other.columnCount {
                result[row][column] = try MatrixAccumulation.typedDot(count: columnCount) { inner in
                    (values[row][inner], other.values[inner][column])
                }
            }
        }
        return try MathMatrix(result)
    }
    public func trace() throws -> MathValue {
        guard isSquare else { throw MathError.dimensionMismatch("Trace requires a square matrix") }
        let unit = MathValue.integer(1)
        return try MatrixAccumulation.typedDot(count: rowCount) { (values[$0][$0], unit) }
    }

    /// Exact elimination uses rational zero tests, never a floating tolerance.
    public func determinantExactly() throws -> Rational {
        try Task.checkCancellation()
        guard isSquare else { throw MathError.dimensionMismatch("Determinant requires a square matrix") }
        var rows = try exactValues(), determinant = Rational(1), budget = MatrixWorkBudget()
        for column in 0..<columnCount {
            guard let pivotRow = (column..<rowCount).first(where: { !rows[$0][column].isZero }) else { return Rational(0) }
            if pivotRow != column { rows.swapAt(column, pivotRow); determinant = -determinant }
            let pivot = rows[column][column]
            determinant = try budget.check(determinant * pivot)
            if column + 1 < rowCount {
                for row in (column + 1)..<rowCount where !rows[row][column].isZero {
                    let factor = try rows[row][column].divided(by: pivot)
                    rows[row][column] = Rational(0)
                    for index in (column + 1)..<columnCount {
                        rows[row][index] = try budget.check(rows[row][index] - factor * rows[column][index])
                    }
                }
            }
        }
        return determinant
    }
    public func reducedRowEchelonExactly() throws -> ExactMatrixReduction {
        let reduced = try reduceExactRows(exactValues(), pivotColumnLimit: columnCount)
        return ExactMatrixReduction(matrix: try MathMatrix(reduced.rows.map { $0.map(MathValue.exact) }), pivotColumns: reduced.pivots)
    }
    /// The nonzero reduced rows span the row space. Pivot columns must
    /// instead come from the original matrix, before the row operations.
    public func rowSpaceExactly() throws -> [MathMatrix] {
        let reduced = try reducedRowEchelonExactly()
        return try reduced.matrix.values.prefix(reduced.rank).map { try MathMatrix([$0]) }
    }
    public func columnSpaceExactly() throws -> [MathMatrix] {
        let reduced = try reducedRowEchelonExactly()
        return try reduced.pivotColumns.map { column in try MathMatrix(values.map { [$0[column]] }) }
    }
    public func invertedExactly() throws -> MathMatrix {
        guard isSquare else { throw MathError.dimensionMismatch("Matrix inversion requires a square matrix") }
        let original = try exactValues()
        let augmented = original.enumerated().map { row, values in
            values + (0..<rowCount).map { Rational(Int64($0 == row ? 1 : 0)) }
        }
        let reduced = try reduceExactRows(augmented, pivotColumnLimit: columnCount)
        guard reduced.pivots.count == rowCount else { throw MathError.domain("A singular matrix has no inverse") }
        return try MathMatrix(reduced.rows.map { Array($0.dropFirst(columnCount)).map(MathValue.exact) })
    }
    public func nullspaceExactly() throws -> [MathMatrix] {
        let reduced = try reduceExactRows(exactValues(), pivotColumnLimit: columnCount)
        let pivotSet = Set(reduced.pivots)
        return try (0..<columnCount).filter { !pivotSet.contains($0) }.map { freeColumn in
            var vector = Array(repeating: Rational(0), count: columnCount)
            vector[freeColumn] = Rational(1)
            for (row, pivot) in reduced.pivots.enumerated() { vector[pivot] = -reduced.rows[row][freeColumn] }
            return try MathMatrix(vector.map { [.exact($0)] })
        }
    }
    private func exactValues() throws -> [[Rational]] {
        try Task.checkCancellation()
        return try values.map { row in try row.map { value in
            guard case .exact(let rational) = value else { throw MathError.unsupported("Exact matrix elimination requires rational entries; use the numerical matrix backend for approximate entries") }
            return rational
        } }
    }
}

public struct ExactMatrixReduction: Codable, Sendable, Equatable {
    public let matrix: MathMatrix
    /// Zero-based pivot columns, consistent with the numerical module.
    public let pivotColumns: [Int]
    public var rank: Int { pivotColumns.count }
    public init(matrix: MathMatrix, pivotColumns: [Int]) { self.matrix = matrix; self.pivotColumns = pivotColumns }
}

public enum MatrixOperation: String, Codable, Sendable {
    case determinant, inverse, rref, rank, eigenvalues, eigenvectors, nullspace, leftnullspace, rowspace, columnspace
    case pseudoinverse, singularvalues
}
/// Installed by the composition layer; AxiomMath never imports AxiomNumerics.
/// The tolerance applies to numerical algorithms only.
public typealias MatrixBackend = @Sendable (MatrixOperation, MathMatrix, Double) throws -> MathValue

extension MathEngine {
    public mutating func registerMatrixBackend(_ backend: @escaping MatrixBackend) { matrixBackend = backend }
    public func matrixOperation(_ operation: MatrixOperation, matrix: MathMatrix, tolerance: Double = 1e-12) throws -> MathValue {
        try performMatrixOperation(operation, matrix: matrix, tolerance: tolerance, backend: matrixBackend)
    }
    public func matrixPower(_ matrix: MathMatrix, exponent: Int, tolerance: Double = 1e-12) throws -> MathMatrix {
        try matrix.raised(to: exponent, tolerance: tolerance, backend: matrixBackend)
    }
}

extension MathMatrix {
    fileprivate func raised(to exponent: Int, tolerance: Double = 1e-12, backend: MatrixBackend?) throws -> MathMatrix {
        try Task.checkCancellation()
        guard (-100_000...100_000).contains(exponent) else { throw MathError.resourceLimit("Matrix exponent must be in -100000...100000") }
        guard isSquare else { throw MathError.dimensionMismatch("Matrix powers require a square matrix") }
        guard exponent != 0 else { return try MathMatrix.identity(rowCount) }
        var base = exponent < 0
            ? try performMatrixOperation(.inverse, matrix: self, tolerance: tolerance, backend: backend).requireMatrix()
            : self
        var result: MathMatrix?
        var power = abs(exponent)
        while power > 0 {
            if power % 2 == 1 { result = try result?.multiplied(by: base) ?? base }
            power /= 2
            if power > 0 { base = try base.multiplied(by: base) }
        }
        return result ?? base
    }
}

func performMatrixOperation(_ operation: MatrixOperation, matrix: MathMatrix, tolerance: Double = 1e-12, backend: MatrixBackend?) throws -> MathValue {
    try Task.checkCancellation()
    guard tolerance.isFinite, tolerance > 0 else { throw MathError.domain("Matrix tolerance must be finite and positive") }
    if matrix.isExact {
        switch operation {
        case .determinant: return .exact(try matrix.determinantExactly())
        case .inverse: return .matrix(try matrix.invertedExactly())
        case .rref: return .matrix(try matrix.reducedRowEchelonExactly().matrix)
        case .rank: return .integer(Int64(try matrix.reducedRowEchelonExactly().rank))
        case .nullspace: return .list(try matrix.nullspaceExactly().map(MathValue.matrix))
        case .leftnullspace: return .list(try matrix.transposed().nullspaceExactly().map(MathValue.matrix))
        case .rowspace: return .list(try matrix.rowSpaceExactly().map(MathValue.matrix))
        case .columnspace: return .list(try matrix.columnSpaceExactly().map(MathValue.matrix))
        default: break
        }
    }
    if matrix.values.contains(where: { $0.contains(where: { !$0.isRealScalar }) }) {
        switch operation {
        case .eigenvalues, .eigenvectors:
            return try NativeComplexMatrixEigen.evaluate(operation, matrix: matrix, tolerance: tolerance)
        case .determinant, .inverse, .rref, .rank, .nullspace, .leftnullspace, .rowspace, .columnspace:
            guard tolerance < 1 else { throw MathError.domain("Matrix tolerance must be less than one") }
            if operation == .determinant { return .complex(try matrix.complexDeterminant()) }
            if operation == .inverse { return .matrix(try matrix.complexInverse(tolerance: tolerance)) }
            if operation == .rref { return .matrix(try matrix.complexReducedRowEchelon(tolerance: tolerance)) }
            return try matrix.complexVectorSpace(operation, tolerance: tolerance)
        default: break
        }
    }
    guard let backend else { throw MathError.unsupported("\(operation.rawValue) for these matrix entries requires a numerical matrix backend") }
    return try checked(backend(operation, matrix, tolerance))
}

func matrixArithmetic(_ operation: String, _ left: MathValue, _ right: MathValue, backend: MatrixBackend?) throws -> MathValue {
    if let a = left.matrixValue, let b = right.matrixValue {
        switch operation {
        case "+": return .matrix(try a.adding(b))
        case "-": return .matrix(try a.subtracting(b))
        case "*": return .matrix(try a.multiplied(by: b))
        case "=", "!=":
            if a.rowCount != b.rowCount || a.columnCount != b.columnCount { return .boolean(operation == "!=") }
            var equal = true
            for row in 0..<a.rowCount {
                for column in 0..<a.columnCount {
                    if try !truth(arithmetic("=", a[row, column], b[row, column])) { equal = false }
                }
            }
            return .boolean(operation == "=" ? equal : !equal)
        default: throw MathError.domain("Matrix operation \(operation) requires a scalar exponent/divisor or is undefined")
        }
    }
    if let matrix = left.matrixValue {
        switch operation {
        case "*": return .matrix(try matrix.scaled(by: right))
        case "/": return .matrix(try matrix.divided(by: right))
        case "^":
            return .matrix(try matrix.raised(to: BuiltinFunctions.integer(right), backend: backend))
        case "=", "!=": return .boolean(operation == "!=")
        default: throw MathError.domain("A scalar cannot be added to or subtracted from a matrix")
        }
    }
    if let matrix = right.matrixValue {
        if operation == "*" { return .matrix(try matrix.scaled(by: left)) }
        if operation == "=" || operation == "!=" { return .boolean(operation == "!=") }
        throw MathError.domain("This operation is undefined between a scalar and a matrix")
    }
    throw MathError.domain("A matrix operand is required")
}

package struct MatrixWorkBudget {
    private var remaining = 5_000_000
    package init() {}
    package mutating func check(_ value: Rational) throws -> Rational {
        if remaining & 255 == 0 { try Task.checkCancellation() }
        remaining -= 1
        guard remaining >= 0 else { throw MathError.resourceLimit("Exact matrix elimination exceeded its scalar operation budget") }
        guard value.numerator.decimalDigitCount <= 100_000, value.denominator.decimalDigitCount <= 100_000 else { throw MathError.resourceLimit("Exact matrix intermediate exceeds 100000 digits") }
        return value
    }
}

private func reduceExactRows(_ original: [[Rational]], pivotColumnLimit: Int) throws -> (rows: [[Rational]], pivots: [Int]) {
    try Task.checkCancellation()
    var rows = original, pivotRow = 0, pivots: [Int] = [], budget = MatrixWorkBudget()
    let width = rows[0].count
    for column in 0..<pivotColumnLimit {
        if pivotRow == rows.count { break }
        guard let selected = (pivotRow..<rows.count).first(where: { !rows[$0][column].isZero }) else { continue }
        if selected != pivotRow { rows.swapAt(selected, pivotRow) }
        let divisor = rows[pivotRow][column]
        if divisor != 1 {
            for index in column..<width { rows[pivotRow][index] = try budget.check(rows[pivotRow][index].divided(by: divisor)) }
        }
        for row in rows.indices where row != pivotRow && !rows[row][column].isZero {
            let factor = rows[row][column]
            for index in column..<width { rows[row][index] = try budget.check(rows[row][index] - factor * rows[pivotRow][index]) }
        }
        pivots.append(column); pivotRow += 1
    }
    return (rows, pivots)
}
