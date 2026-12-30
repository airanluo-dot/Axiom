import Foundation

extension MathParser {
    /// Converts the supported TeX and Unicode input notation to canonical
    /// source without parsing or evaluating ordinary function calls. Explicit
    /// standard notation is qualified when a same-named custom function exists.
    /// Editors should retain the original input for editing and diagnostics.
    public static func normalizedInput(_ source: String, customFunctions: Set<String> = []) throws -> String {
        try Task.checkCancellation()
        guard source.utf8.count <= 1_000_000 else { throw MathError.resourceLimit("Expression exceeds 1 MB") }
        return try MathInputNormalizer.normalize(source, customFunctions: Set(customFunctions.map(MathEngine.canonicalIdentifier))).text
    }
}
