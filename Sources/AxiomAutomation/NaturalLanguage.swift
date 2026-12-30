import Foundation

/// Offline, inspectable command grammar. Ambiguity is reported; a model never invents a result.
public enum NaturalLanguageInterpreter {
    public static func interpret(_ text: String) throws -> AutomationRequest {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes: [(String, String)] = [
            ("differentiate ", "differentiate"), ("derivative of ", "differentiate"), ("求导 ", "differentiate"),
            ("integrate ", "integrate"), ("integral of ", "integrate"), ("积分 ", "integrate"),
            ("solve ", "solve"), ("解方程 ", "solve"), ("simplify ", "simplify"), ("化简 ", "simplify"),
            ("expand ", "expand"), ("展开 ", "expand"), ("calculate ", "evaluate"), ("计算 ", "evaluate"),
            ("plot ", "plot2d"), ("绘制 ", "plot2d")
        ]
        for (prefix, operation) in prefixes where normalized.lowercased().hasPrefix(prefix) {
            let expression = String(normalized.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !expression.isEmpty else { throw AutomationError.invalidArgument("A mathematical expression is required after the command") }
            return .init(operation: operation, arguments: ["expression": .string(expression)])
        }
        throw AutomationError.invalidArgument("Use a supported offline command: calculate, solve, differentiate, integrate, simplify, expand, plot, or 计算／解方程／求导／积分／化简／展开／绘制 followed by an expression. Arbitrary language requires a separately configured local model and confirmation of the interpreted expression.")
    }
}
