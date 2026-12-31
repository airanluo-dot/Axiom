import Foundation

enum MatrixBuiltins {
    static let names: Set<String> = ["matrix", "identity", "zeros", "matmul", "matadd", "matsub", "transpose", "trace", "det", "determinant", "inverse", "rref", "rank", "rows", "columns", "eigenvalues", "eigenvectors", "nullspace", "leftnullspace", "rowspace", "columnspace", "pseudoinverse", "singularvalues", "matrixat", "matrixrows", "matrixcolumns", "matrixslice"]

    /// Explicit matrix operations accept legacy nested-list arguments. Normal
    /// list arithmetic never calls this conversion implicitly.
    static func matrix(_ value: MathValue) throws -> MathMatrix {
        if let matrix = value.matrixValue { return matrix }
        let outer = try value.requireList()
        guard !outer.isEmpty else { throw MathError.dimensionMismatch("A matrix requires at least one row") }
        var result: [[MathValue]] = []
        for rowValue in outer {
            try Task.checkCancellation()
            let row = try rowValue.requireList()
            guard !row.isEmpty else { throw MathError.dimensionMismatch("A matrix requires at least one column") }
            let height = row[0].matrixValue?.rowCount ?? 1
            var expanded = Array(repeating: [MathValue](), count: height)
            for value in row {
                let block = value.matrixValue?.values ?? [[value]]
                guard block.count == height else { throw MathError.dimensionMismatch("Blocks in one matrix row must have the same height") }
                for index in 0..<height {
                    guard expanded[index].count + block[index].count <= 1024 else { throw MathError.resourceLimit("Matrix width exceeds 1024") }
                    expanded[index].append(contentsOf: block[index])
                }
            }
            guard result.count + height <= 1024 else { throw MathError.resourceLimit("Matrix height exceeds 1024") }
            result.append(contentsOf: expanded)
        }
        return try MathMatrix(result)
    }

    static func apply(_ name: String, _ values: [MathValue], backend: MatrixBackend?) throws -> MathValue {
        if name == "matrix" {
            if values.isEmpty { return .matrix(try MathMatrix.zeros(rows: 2, columns: 2)) }
            if values.count == 2 {
                return .matrix(try MathMatrix.zeros(rows: BuiltinFunctions.integer(values[0]), columns: BuiltinFunctions.integer(values[1])))
            }
            try BuiltinFunctions.arity(name, values, 1...1)
            return .matrix(try matrix(values[0]))
        }
        if name == "identity" {
            try BuiltinFunctions.arity(name, values, 1...1)
            return .matrix(try MathMatrix.identity(BuiltinFunctions.integer(values[0])))
        }
        if name == "zeros" {
            try BuiltinFunctions.arity(name, values, 1...2)
            let rows = try BuiltinFunctions.integer(values[0])
            let columns = values.count == 2 ? try BuiltinFunctions.integer(values[1]) : rows
            return .matrix(try MathMatrix.zeros(rows: rows, columns: columns))
        }
        if ["matmul", "matadd", "matsub"].contains(name) {
            try BuiltinFunctions.arity(name, values, 2...2)
            let a = try matrix(values[0]), b = try matrix(values[1])
            if name == "matmul" { return .matrix(try a.multiplied(by: b)) }
            if name == "matadd" { return .matrix(try a.adding(b)) }
            return .matrix(try a.subtracting(b))
        }
        if ["matrixat", "matrixrows", "matrixcolumns", "matrixslice"].contains(name) {
            try BuiltinFunctions.arity(name, values, name == "matrixrows" || name == "matrixcolumns" ? 2...2 : 3...3)
            let source = try matrix(values[0])
            let rows: [Int], columns: [Int]
            if name == "matrixcolumns" {
                rows = Array(0..<source.rowCount); columns = try indices(values[1], limit: source.columnCount)
            } else if name == "matrixrows" {
                rows = try indices(values[1], limit: source.rowCount); columns = Array(0..<source.columnCount)
            } else {
                rows = try indices(values[1], limit: source.rowCount); columns = try indices(values[2], limit: source.columnCount)
                if name == "matrixat", values[1].listValue == nil, values[2].listValue == nil { return source[rows[0], columns[0]] }
            }
            return .matrix(try MathMatrix(rows.map { row in columns.map { source[row, $0] } }))
        }
        try BuiltinFunctions.arity(name, values, 1...1)
        let source = try matrix(values[0])
        switch name {
        case "transpose": return .matrix(try source.transposed())
        case "trace": return try source.trace()
        case "rows": return .list(try source.rows().map(MathValue.matrix))
        case "columns": return .list(try source.columns().map(MathValue.matrix))
        default:
            guard let operation = MatrixOperation(rawValue: name == "det" ? "determinant" : name) else { throw MathError.unknownFunction(name) }
            return try performMatrixOperation(operation, matrix: source, backend: backend)
        }
    }

    private static func indices(_ value: MathValue, limit: Int) throws -> [Int] {
        let values = value.listValue ?? [value]
        guard !values.isEmpty else { throw MathError.dimensionMismatch("An empty selection cannot form a nonempty matrix") }
        // Check the output dimensions before materializing the Cartesian
        // product. Repeated selections count towards the same dimension limit.
        guard values.count <= 1024 else { throw MathError.resourceLimit("Matrix selection dimensions must not exceed 1024") }
        return try values.map { value in
            let index = try BuiltinFunctions.integer(value)
            guard index >= 1, index <= limit else { throw MathError.domain("Matrix indices start at 1 and must not exceed the corresponding dimension") }
            return index - 1
        }
    }
}
