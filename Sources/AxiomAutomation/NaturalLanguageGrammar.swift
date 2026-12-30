import Foundation
import AxiomMath

/// Bounded bilingual sentence forms with explicit mathematical operands.
/// A match is an inspectable ordinary request, never a model-generated answer.
enum NaturalLanguageGrammar {
    static func request(_ text: String, scalar: (String) throws -> Double) throws -> AutomationRequest? {
        func match(_ pattern: String) throws -> [String]? {
            let regex = try NSRegularExpression(pattern: "^(?:" + pattern + ")$", options: [.caseInsensitive])
            guard let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)) else { return nil }
            return (1..<result.numberOfRanges).map { index in
                guard let range = Range(result.range(at: index), in: text) else { return "" }
                return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        func math(_ operation: String, _ expression: String, _ variable: String? = nil,
                  extra: [String: JSONValue] = [:]) throws -> AutomationRequest {
            guard !expression.isEmpty else { throw AutomationError.invalidArgument("A mathematical expression is required") }
            var arguments = extra; arguments["expression"] = .string(expression)
            if let variable, !variable.isEmpty { arguments["variable"] = .string(try MathEngine.validatedIdentifier(variable)) }
            return .init(operation: operation, arguments: arguments)
        }
        func finite(_ expression: String) throws -> Double {
            let value = try scalar(expression)
            guard value.isFinite else { throw AutomationError.invalidArgument("A scalar parameter must be finite: \(expression)") }
            return value
        }
        func endpoint(_ source: String) throws -> JSONValue {
            switch source.lowercased() {
            case "infinity", "+infinity", "inf", "+inf", "∞", "+∞", "无穷", "正无穷": return .string("infinity")
            case "-infinity", "-inf", "−infinity", "−inf", "-∞", "−∞", "负无穷": return .string("-infinity")
            default: return .number(try finite(source))
            }
        }
        for pattern in [
            #"(?:differentiate|(?:find\s+)?(?:the\s+)?derivative\s+of)\s+(.+?)\s+(?:with\s+respect\s+to|wrt)\s+([^\s]+)"#,
            #"对\s*(.+?)\s*关于\s*(.+?)\s*求导"#,
            #"求\s*(.+?)\s*关于\s*(.+?)\s*的导数"#,
            #"求导\s*(.+?)\s*关于\s*(.+)"#
        ] {
            if let p = try match(pattern) { return try math("differentiate", p[0], p[1]) }
        }
        for pattern in [#"对\s*(.+?)\s*求导"#, #"求\s*(.+?)\s*的导数"#] {
            if let p = try match(pattern) { return try math("differentiate", p[0]) }
        }
        for pattern in [
            #"(?:integrate|integral\s+of)\s+(.+?)\s+from\s+(.+?)\s+to\s+(.+?)(?:\s+(?:with\s+respect\s+to|wrt)\s+([^\s]+))?"#,
            #"(?:积分|计算积分)\s*(.+?)\s*从\s*(.+?)\s*到\s*(.+?)(?:\s*关于\s*([^\s]+))?"#
        ] {
            if let p = try match(pattern) { return try math("integrate.improper", p[0], p[3], extra: ["lower": endpoint(p[1]), "upper": endpoint(p[2])]) }
        }
        if let p = try match(#"(?:integrate|integral\s+of)\s+(.+?)\s+(?:with\s+respect\s+to|wrt)\s+([^\s]+)"#) {
            return try math("integrate", p[0], p[1])
        }
        if let p = try match(#"(?:limit\s+of|limit)\s+(.+?)\s+as\s+([^\s]+)\s+(?:approaches|tends\s+to|->)\s+(.+?)(?:\s+from\s+(?:the\s+)?(left|right))?"#) {
            return try math("limit.analyze", p[0], p[1], extra: ["point": endpoint(p[2]), "side": .string(p[3].isEmpty ? "both" : p[3].lowercased())])
        }
        if let p = try match(#"求\s*(.+?)\s*在\s*(.+?)\s*趋于\s*(.+?)\s*时的(?:(左|右))?极限"#) {
            return try math("limit.analyze", p[0], p[1], extra: ["point": endpoint(p[2]), "side": .string(p[3] == "左" ? "left" : p[3] == "右" ? "right" : "both")])
        }
        if let p = try match(#"solve\s+(.+?)\s+for\s+([^\s]+)(?:\s+in\s+\[\s*(.+?)\s*,\s*(.+?)\s*\])?"#) {
            var bounds: [String: JSONValue] = [:]
            if !p[2].isEmpty { bounds["lower"] = .number(try finite(p[2])); bounds["upper"] = .number(try finite(p[3])) }
            return try math("solve", p[0], p[1], extra: bounds)
        }
        if let p = try match(#"解(?:方程)?\s*(.+?)\s*关于\s*(.+)"#) { return try math("solve", p[0], p[1]) }
        for pattern in [#"convert\s+(.+?)\s+from\s+([^\s]+)\s+to\s+([^\s]+)"#,
                        #"(?:将|转换)\s*(.+?)\s+([^\s]+)\s*(?:转换为|换算为|到|为)\s*([^\s]+)"#] {
            if let p = try match(pattern) { return .init(operation: "convert", arguments: ["value": .number(try finite(p[0])), "from": .string(p[1]), "to": .string(p[2])]) }
        }
        let statistics: [(String, String)] = [
            (#"(?:mean|average)\s+of\s+(.+)"#, "mean"), (#"median\s+of\s+(.+)"#, "median"),
            (#"sample\s+variance\s+of\s+(.+)"#, "var"), (#"population\s+variance\s+of\s+(.+)"#, "varp"),
            (#"sample\s+standard\s+deviation\s+of\s+(.+)"#, "stdev"), (#"population\s+standard\s+deviation\s+of\s+(.+)"#, "stdevp"),
            (#"求?\s*(.+?)\s*的平均(?:数|值)"#, "mean"), (#"求?\s*(.+?)\s*的中位数"#, "median"),
            (#"求?\s*(.+?)\s*的样本方差"#, "var"), (#"求?\s*(.+?)\s*的总体方差"#, "varp")
        ]
        for (pattern, function) in statistics {
            if let p = try match(pattern) { return try math("evaluate", "builtin(\(function),\(p[0]))") }
        }
        for operation in ["determinant", "inverse", "transpose", "rank", "nullspace"] {
            if let p = try match(operation + #"\s+of\s+(.+)"#) { return try math("matrix", p[0], extra: ["op": .string(operation)]) }
        }
        return nil
    }
}
