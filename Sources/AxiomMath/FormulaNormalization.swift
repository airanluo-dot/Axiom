import Foundation

/// Only the editor expands the bare word "matrix". In source it can be
/// a variable. A dimension literal is unambiguous in either context.
public struct MatrixShortcut: Equatable, Sendable {
    public let rows: Int
    public let columns: Int

    public init?(_ spelling: String) {
        if spelling == "matrix" { rows = 2; columns = 2; return }
        guard spelling.utf8.count == 3, spelling.first == "#" else { return nil }
        let dimensions = spelling.utf8.dropFirst()
        guard let m = dimensions.first, let n = dimensions.last,
              (49...57).contains(m), (49...57).contains(n) else { return nil }
        rows = Int(m - 48)
        columns = Int(n - 48)
    }

    /// Write every cell explicitly. This never fills a blank in an existing
    /// partially edited grid or calls a same-named custom function.
    public var source: String {
        let row = "[" + Array(repeating: "0", count: columns).joined(separator: ",") + "]"
        return "builtin(matrix,[" + Array(repeating: row, count: rows).joined(separator: ",") + "])"
    }
}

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
