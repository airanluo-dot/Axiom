import Foundation
import AxiomMath

/// Offline, inspectable command grammar. Ambiguity is reported; a model never invents a result.
public enum NaturalLanguageInterpreter {
    public static func interpret(_ text: String, evaluateScalar: (String) throws -> Double = { try MathEngine().evaluateReal($0) }) throws -> AutomationRequest {
        guard text.count <= 20_000 else { throw MathError.resourceLimit("Natural-language input exceeds 20000 characters") }
        var normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.lowercased().hasPrefix("please ") { normalized = String(normalized.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines) }
        else if normalized.hasPrefix("请") { normalized = String(normalized.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines) }
        if let request = try NaturalLanguageGrammar.request(normalized, scalar: evaluateScalar) { return request }
        let prefixes: [(String, String)] = [
            ("explain derivative of ", "explain.differentiate"), ("explain solve ", "explain.solve"),
            ("find the derivative of ", "differentiate"), ("find derivative of ", "differentiate"),
            ("differentiate ", "differentiate"), ("derivative of ", "differentiate"), ("求导", "differentiate"),
            ("integrate ", "integrate"), ("integral of ", "integrate"), ("积分", "integrate"),
            ("solve ", "solve"), ("解方程", "solve"), ("simplify ", "simplify"), ("化简", "simplify"),
            ("expand ", "expand"), ("展开", "expand"), ("factor ", "factor"), ("因式分解", "factor"),
            ("calculate ", "evaluate"), ("compute ", "evaluate"), ("evaluate ", "evaluate"), ("计算", "evaluate"), ("求值", "evaluate"),
            ("plot3d ", "plot3d"), ("绘制三维", "plot3d"), ("plot ", "plot2d"), ("graph ", "plot2d"), ("绘制", "plot2d"),
            ("analyze ", "analyze"), ("分析函数", "analyze")
        ]
        for (prefix, operation) in prefixes where normalized.lowercased().hasPrefix(prefix) {
            let expression = String(normalized.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !expression.isEmpty else { throw AutomationError.invalidArgument("A mathematical expression is required after the command") }
            return .init(operation: operation, arguments: ["expression": .string(expression)])
        }
        throw AutomationError.invalidArgument("The offline grammar could not determine a mathematical operation and expression. Use an explicit calculation, derivative, integral, limit, solve-for, matrix, statistic, unit conversion or plot phrase. Inspect natural.interpret or edit the input; no guessed result was calculated.")
    }
}
