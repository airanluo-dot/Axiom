import Foundation
import AxiomMath
import AxiomDocument

extension AutomationService {
    /// Source expressions reach the typed engine before any optional numerical
    /// decomposition. This is also the native matrix tool's entry point.
    func matrixExpressionOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        var evaluator = try engine(a)
        let operation = try a.string("op", default: "rref")
        let tolerance = try a.number("tolerance", default: 1e-12)
        let left = try matrixValue(evaluator.evaluate(a.string("expression")))
        var exactInputs = left.isExact
        evaluator.setVariable(name: "__axiom_matrix_left", value: .matrix(left))
        let value: MathValue
        switch operation {
        case "determinant", "det": value = try evaluator.matrixOperation(.determinant, matrix: left, tolerance: tolerance)
        case "inverse": value = try evaluator.matrixOperation(.inverse, matrix: left, tolerance: tolerance)
        case "rref": value = try evaluator.matrixOperation(.rref, matrix: left, tolerance: tolerance)
        case "rank": value = try evaluator.matrixOperation(.rank, matrix: left, tolerance: tolerance)
        case "nullspace": value = try evaluator.matrixOperation(.nullspace, matrix: left, tolerance: tolerance)
        case "transpose", "trace": value = try evaluator.evaluate(operation + "(__axiom_matrix_left)")
        case "add", "subtract", "multiply":
            let right: MathMatrix
            if a["otherExpression"] != nil { right = try matrixValue(evaluator.evaluate(a.string("otherExpression"))) }
            else { right = try MathMatrix(a.matrix("other").map { $0.map(MathValue.real) }) }
            exactInputs = exactInputs && right.isExact
            evaluator.setVariable(name: "__axiom_matrix_right", value: .matrix(right))
            let symbol = operation == "add" ? "+" : operation == "subtract" ? "-" : "*"
            value = try evaluator.evaluate("__axiom_matrix_left" + symbol + "__axiom_matrix_right")
        case "scale":
            let scalar = try a["scalarExpression"] == nil ? MathValue.real(a.number("scalar")) : evaluator.evaluate(a.string("scalarExpression"))
            exactInputs = exactInputs && Self.isExactValue(scalar)
            evaluator.setVariable(name: "__axiom_matrix_scalar", value: scalar)
            value = try evaluator.evaluate("__axiom_matrix_left*__axiom_matrix_scalar")
        case "power":
            let exponent = try a.integer("exponent", range: -1000...1000)
            value = try evaluator.evaluate("__axiom_matrix_left^(\(exponent))")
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

    private func matrixValue(_ value: MathValue) throws -> MathMatrix {
        if let matrix = value.matrixValue { return matrix }
        return try MathMatrix(value.requireList().map { try $0.requireList() })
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
    private func exactLinearSystem(_ matrix: MathMatrix, rhs: [MathValue], engine: MathEngine, tolerance: Double) throws -> JSONValue {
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
