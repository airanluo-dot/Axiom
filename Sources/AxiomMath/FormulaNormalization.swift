import Foundation

extension MathParser {
    /// Converts the supported TeX and Unicode input notation to canonical
    /// source without parsing, evaluating, or choosing function-call semantics.
    /// Editors should retain the original input for editing and diagnostics.
    public static func normalizedInput(_ source: String) throws -> String {
        try Task.checkCancellation()
        guard source.utf8.count <= 1_000_000 else { throw MathError.resourceLimit("Expression exceeds 1 MB") }
        return try MathInputNormalizer.normalize(source).text
    }
}
