import Foundation

/// Retain the ordinary two-binder "for" node so free-symbol collection,
/// substitution, custom function capture and Codable all see the same scope.
/// The outer standard constructor distinguishes a rectangular result from
/// the comma form's flat Cartesian list.
struct MatrixComprehension {
    static func expression(_ arguments: [MathExpression]) -> MathExpression {
        .call("builtin", [.symbol("matrixFor"), .call("for", arguments)])
    }

    static func bindings(_ name: String, _ arguments: [MathExpression]) throws -> [MathExpression]? {
        guard name == "builtin", arguments.first == .symbol("matrixFor") else { return nil }
        guard arguments.count == 2, case .call("for", let bindings) = arguments[1], bindings.count == 5 else {
            throw MathError.domain("A matrix comprehension requires a body and two variable/list bindings")
        }
        return bindings
    }

    let rows: Int
    let columns: Int

    init<Element>(axes: [[Element]]) throws {
        guard axes.count == 2, !axes[0].isEmpty, !axes[1].isEmpty else {
            throw MathError.dimensionMismatch("A matrix comprehension requires two nonempty axes")
        }
        rows = axes[0].count
        columns = axes[1].count
        guard rows <= 1024, columns <= 1024, rows * columns <= 100_000 else {
            throw MathError.resourceLimit("A matrix comprehension supports at most 1024 rows, 1024 columns and 100000 cells")
        }
    }

    func grouped<Element>(_ values: [Element]) throws -> [[Element]] {
        guard values.count == rows * columns else { throw MathError.dimensionMismatch("The matrix axes and cell count differ") }
        return try (0..<rows).map { row in
            try Task.checkCancellation()
            let start = row * columns
            return Array(values[start..<(start + columns)])
        }
    }
}
