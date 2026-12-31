import Foundation
import AxiomMath
import AxiomDocument

extension AutomationService {
    /// Source expressions reach the typed engine before any optional numerical
    /// decomposition. This is also the native matrix tool's entry point.
    func matrixExpressionOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        let evaluator = try engine(a)
        let operation = try a.string("op", default: "rref")
        let tolerance = try a.number("tolerance", default: 1e-12)
        let left = try MathMatrix(matrixInput: evaluator.evaluate(a.string("expression")))
        var exactInputs = left.isExact
        // Evaluate all supplied operands in the user's unmodified environment.
        // Structured operations choose the typed algorithm directly. Re-parsing
        // a generated helper expression could shadow a user's variable or
        // accidentally dispatch to a same-named custom function.
        let value: MathValue
        switch operation {
        case "determinant", "det": value = try evaluator.matrixOperation(.determinant, matrix: left, tolerance: tolerance)
        case "inverse": value = try evaluator.matrixOperation(.inverse, matrix: left, tolerance: tolerance)
        case "rref": value = try evaluator.matrixOperation(.rref, matrix: left, tolerance: tolerance)
        case "rank": value = try evaluator.matrixOperation(.rank, matrix: left, tolerance: tolerance)
        case "eigenvalues": value = try evaluator.matrixOperation(.eigenvalues, matrix: left, tolerance: tolerance)
        case "eigenvectors": value = try evaluator.matrixOperation(.eigenvectors, matrix: left, tolerance: tolerance)
        case "nullspace": value = try evaluator.matrixOperation(.nullspace, matrix: left, tolerance: tolerance)
        case "leftnullspace": value = try evaluator.matrixOperation(.leftnullspace, matrix: left, tolerance: tolerance)
        case "rowspace": value = try evaluator.matrixOperation(.rowspace, matrix: left, tolerance: tolerance)
        case "columnspace": value = try evaluator.matrixOperation(.columnspace, matrix: left, tolerance: tolerance)
        case "rows": value = .list(try left.rows().map(MathValue.matrix))
        case "columns": value = .list(try left.columns().map(MathValue.matrix))
        case "transpose": value = .matrix(try left.transposed())
        case "trace": value = try left.trace()
        case "add", "subtract", "multiply":
            let right: MathMatrix
            if a["otherExpression"] != nil { right = try MathMatrix(matrixInput: evaluator.evaluate(a.string("otherExpression"))) }
            else { right = try MathMatrix(a.matrix("other").map { $0.map(MathValue.real) }) }
            exactInputs = exactInputs && right.isExact
            if operation == "add" { value = .matrix(try left.adding(right)) }
            else if operation == "subtract" { value = .matrix(try left.subtracting(right)) }
            else { value = .matrix(try left.multiplied(by: right)) }
        case "scale":
            let scalar = try a["scalarExpression"] == nil ? MathValue.real(a.number("scalar")) : evaluator.evaluate(a.string("scalarExpression"))
            exactInputs = exactInputs && Self.isExactValue(scalar)
            value = .matrix(try left.scaled(by: scalar))
        case "power":
            let exponent = try a.integer("exponent", range: -1000...1000)
            value = .matrix(try evaluator.matrixPower(left, exponent: exponent, tolerance: tolerance))
        case "solve":
            let rhs = try matrixRightHandSide(a, engine: evaluator)
            guard rhs.count == left.rowCount else { throw AutomationError.invalidArgument("Right-hand side length must equal the matrix row count") }
            if left.isExact && rhs.allSatisfy({ if case .exact = $0 { return true }; return false }) {
                return try exactLinearSystem(left, rhs: rhs, engine: evaluator, tolerance: tolerance)
            }
            return try numericalMatrixResult(a, matrix: left, rhs: rhs)
        case "leastSquares": return try numericalMatrixResult(a, matrix: left, rhs: matrixRightHandSide(a, engine: evaluator))
        case "eigen", "eigenSymmetric", "svd", "pseudoinverse":
            return try numericalMatrixResult(a, matrix: left, rhs: nil)
        default: throw AutomationError.invalidArgument("Unknown matrix operation for expression input: \(operation)")
        }
        let exact = exactInputs && Self.isExactValue(value)
        return .object(["value": try .from(value), "text": .string(WorkspaceEvaluator.display(value)), "exact": .bool(exact), "arithmetic": .string(exact ? "exact-rational" : "binary64-real-or-complex")])
    }

    private func matrixRightHandSide(_ a: [String: JSONValue], engine: MathEngine) throws -> [MathValue] {
        if a["rhsExpression"] != nil { return try engine.evaluate(a.string("rhsExpression")).requireList() }
        return try a.numbers("rhs").map(MathValue.real)
    }
    private func numericalMatrixResult(_ a: [String: JSONValue], matrix: MathMatrix, rhs: [MathValue]?) throws -> JSONValue {
        var converted = a
        converted.removeValue(forKey: "expression")
        converted["values"] = try .from(matrix.values.map { try $0.map { try $0.requireReal() } })
        if let rhs { converted["rhs"] = try .from(rhs.map { try $0.requireReal() }) }
        let result = try matrixOperation(converted)
        return .object(["result": result, "exact": .bool(false), "arithmetic": .string("binary64"), "inputConvertedFromExact": .bool(matrix.isExact)])
    }
    private static func isExactValue(_ value: MathValue) -> Bool {
        switch value {
        case .exact: return true
        case .matrix(let matrix): return matrix.isExact
        case .list(let list): return list.allSatisfy(isExactValue)
        default: return false
        }
    }
    func exactLinearSystem(_ matrix: MathMatrix, rhs: [MathValue], engine: MathEngine, tolerance: Double) throws -> JSONValue {
        let augmented = try MathMatrix(zip(matrix.values, rhs).map { $0.0 + [$0.1] })
        let reduced = try engine.matrixOperation(.rref, matrix: augmented, tolerance: tolerance).requireMatrix()
        func isZero(_ value: MathValue) -> Bool { if case .exact(let rational) = value { return rational.isZero }; return false }
        let n = matrix.columnCount
        var pivotRows: [(row: Int, column: Int)] = []
        var inconsistent = false
        for (index, row) in reduced.values.enumerated() {
            if let column = row.prefix(n).firstIndex(where: { !isZero($0) }) { pivotRows.append((index, column)) }
            else if !isZero(row[n]) { inconsistent = true }
        }
        let pivots = pivotRows.map(\.column), free = (0..<n).filter { !pivots.contains($0) }
        var response: [String: JSONValue] = [
            "status": .string(inconsistent ? "none" : free.isEmpty ? "unique" : "infinite"),
            "exact": .bool(true), "arithmetic": .string("exact-rational"),
            "rank": .number(Double(pivots.count)), "pivotColumns": try .from(pivots),
            "freeColumns": try .from(free), "rref": try .from(MathValue.matrix(reduced))
        ]
        if !inconsistent {
            var particular = Array(repeating: MathValue.integer(0), count: n)
            for pivot in pivotRows { particular[pivot.column] = reduced.values[pivot.row][n] }
            let basis: [[MathValue]] = free.map { column in
                var vector = Array(repeating: MathValue.integer(0), count: n)
                vector[column] = .integer(1)
                for pivot in pivotRows {
                    if case .exact(let rational) = reduced.values[pivot.row][column] { vector[pivot.column] = .exact(-rational) }
                }
                return vector
            }
            response["particularSolution"] = try .from(MathValue.list(particular))
            response["nullspaceBasis"] = try .from(basis)
        }
        return .object(response)
    }
}
