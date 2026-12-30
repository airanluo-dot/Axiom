import Foundation
import AxiomDocument
import AxiomMath

/// Coordinate equations are ambiguous without a user's role choice. This
/// classifier controls the native inspector switch; it never rewrites source.
enum NativeExpressionRole {
    static func coordinateAssignmentName(in block: MathBlock) -> String? {
        guard block.kind == .expression, let equals = block.source.firstIndex(of: "=") else { return nil }
        let lhs = String(block.source[..<equals]).trimmingCharacters(in: .whitespacesAndNewlines)
        let rhs = String(block.source[block.source.index(after: equals)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rhs.hasPrefix("="), let name = try? MathEngine.validatedIdentifier(lhs),
              ["x", "y", "z", "r", "rho"].contains(name) else { return nil }
        return name
    }
}
