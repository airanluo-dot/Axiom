import Foundation
import AxiomMath

/// A bounded presentation parser, not another mathematical evaluator. Written
/// operators and function names stay in their original order. Only notation
/// with an explicit structural boundary becomes a layout node.
enum FormulaPresentationParser {
    static func parse(_ original: String, knownFunctions: Set<String> = MathEngine.builtinFunctionNames,
                      customFunctions: Set<String> = []) -> FormulaTree {
        guard original.utf8.count <= 100_000 else { return .atom(original) }
        let needsNormalization = original.contains("\\") || original.contains("#") || original.contains(where: { "⁰¹²³⁴⁵⁶⁷⁸⁹⁻⁺".contains($0) })
        let source: String
        if needsNormalization {
            guard let normalized = try? MathParser.normalizedInput(original, customFunctions: customFunctions) else { return .atom(original) }
            source = normalized
        } else { source = original }
        let budget = Budget()
        let candidate = build(source, depth: 0, budget: budget, customFunctions: customFunctions)
        // Implicit multiplication, call registration and domain syntax have
        // shared-kernel precedence. A visual rewrite must preserve that exact
        // AST, not merely agree at a few numeric sample points.
        let parser = MathParser(knownFunctions: knownFunctions, customFunctions: customFunctions)
        let originalExpression = try? parser.parse(original)
        let displayedExpression = try? parser.parse(candidate.source)
        if let originalExpression {
            guard displayedExpression == originalExpression else { return .atom(original) }
        } else if displayedExpression != nil { return .atom(original) }
        return candidate
    }

    private final class Budget { var remaining = 1_024 }

    private static func build(_ source: String, depth: Int, budget: Budget, customFunctions: Set<String>) -> FormulaTree {
        guard depth < 64, budget.remaining > 0 else { return .atom(source) }
        budget.remaining -= 1
        let value = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, balanced(value) else { return .atom(source) }
        func child(_ text: String) -> FormulaTree { build(text, depth: depth + 1, budget: budget, customFunctions: customFunctions) }

        if let (base, index) = subscriptParts(value) {
            return FormulaTree(kind: .subscripted, children: [child(base), .atom(index)])
        }
        if let inside = enclosed(value, open: "(", close: ")") {
            // Keep tuple delimiters and grouping visible. They are meaningful
            // at the edges of a larger row, even when a subtree is edited.
            if split(inside, at: ",").count > 1 { return .atom(source) }
            let content = child(inside)
            if [.fraction, .power].contains(content.kind) { return content }
            return FormulaTree(kind: .row, children: [.atom("("), content, .atom(")")])
        }

        // Lowest precedence first. Splitting at the last left-associative
        // operator, or the first power, preserves a/b/c and a^(b^c).
        if let op = outerOperator(value) {
            if op.text == "^", let sign = value.first, sign == "-" || sign == "+" {
                return FormulaTree(kind: .row, children: [.atom(String(sign)), child(String(value.dropFirst()))])
            }
            let left = child(String(value[..<op.range.lowerBound]))
            let right = child(String(value[op.range.upperBound...]))
            if op.text == "/" { return FormulaTree(kind: .fraction, children: [left, right]) }
            if op.text == "^" { return FormulaTree(kind: .power, children: [left, right]) }
            return FormulaTree(kind: .row, children: [left, .atom(op.text), right])
        }

        let qualified = callArguments(value, name: "builtin")
        let builtinName = qualified?.first?.trimmingCharacters(in: .whitespacesAndNewlines)
        func standardArguments(_ name: String) -> [String]? {
            if builtinName == name, let qualified { return Array(qualified.dropFirst()) }
            return customFunctions.contains(name) ? nil : callArguments(value, name: name)
        }
        if let arguments = standardArguments("sqrt"), arguments.count == 1 {
            return FormulaTree(kind: .root, children: [child(arguments[0])], isBuiltinCall: builtinName == "sqrt")
        }
        for name in ["root", "nthroot"] {
            if let arguments = standardArguments(name), arguments.count == 2 {
                return FormulaTree(kind: .indexedRoot, children: arguments.map(child), functionName: name, isBuiltinCall: builtinName == name)
            }
        }
        if let arguments = standardArguments("matrix"), arguments.count == 1,
           let contents = enclosed(arguments[0], open: "[", close: "]") {
            let rows = split(contents, at: ",")
            var cells: [[String]] = []
            for row in rows {
                guard let contents = enclosed(row, open: "[", close: "]") else { return .atom(source) }
                cells.append(split(contents, at: ","))
            }
            guard let width = cells.first?.count, width > 0, cells.allSatisfy({ $0.count == width }) else { return .atom(source) }
            return FormulaTree(kind: .matrix, children: cells.map { row in
                FormulaTree(kind: .row, children: row.map(child))
            }, isBuiltinCall: builtinName == "matrix")
        }
        if let contents = enclosed(value, open: "{", close: "}") {
            let pieces = split(contents, at: ",")
            var rows: [FormulaTree] = []
            for (index, piece) in pieces.enumerated() {
                let pair = split(piece, at: ":")
                if pair.count == 2 {
                    rows.append(FormulaTree(kind: .row, children: [child(pair[1]), child(pair[0])]))
                } else if pair.count == 1, index == pieces.count - 1, !rows.isEmpty {
                    rows.append(FormulaTree(kind: .row, children: [child(piece)]))
                } else { return .atom(source) }
            }
            return FormulaTree(kind: .cases, children: rows)
        }
        // A generic written call is kept as text delimiters around editable
        // arguments. We deliberately do not decide whether f(x) is a call or
        // implicit multiplication; the shared engine and document decide it.
        if let opening = value.firstIndex(of: "("), opening != value.startIndex,
           let inside = enclosed(String(value[opening...]), open: "(", close: ")"),
           !String(value[..<opening]).contains(where: { "+-*/^=<>:,[]{}|".contains($0) }),
           inside.contains(where: { "/^\\".contains($0) }) || inside.contains("sqrt(") || inside.contains("root(") {
            let arguments = split(inside, at: ",")
            var children: [FormulaTree] = [.atom(String(value[...opening]))]
            for (index, argument) in arguments.enumerated() {
                if index > 0 { children.append(.atom(",")) }
                children.append(child(argument))
            }
            children.append(.atom(")"))
            return FormulaTree(kind: .row, children: children)
        }
        return .atom(source)
    }

    private static func callArguments(_ text: String, name: String) -> [String]? {
        guard text.hasPrefix(name + "("), let contents = enclosed(String(text.dropFirst(name.count)), open: "(", close: ")") else { return nil }
        return split(contents, at: ",")
    }

    private struct Operator { var text: String; var range: Range<String.Index>; var precedence: Int }
    private static func outerOperator(_ text: String) -> Operator? {
        var depth = 0, bars = false, operators: [Operator] = []
        var index = text.startIndex
        while index < text.endIndex {
            let c = text[index]
            if "([{".contains(c) { depth += 1 }
            if ")]}".contains(c) { depth -= 1 }
            if c == "|", depth == 0 { bars.toggle() }
            if depth == 0, !bars {
                let tail = text[index...]
                let word = [" or ", " and "].first(where: { tail.hasPrefix($0) })
                let candidate = word ?? (["<=", ">=", "!=", "=="].first(where: { tail.hasPrefix($0) }) ?? ("+-*/^=<>~".contains(c) ? String(c) : nil))
                if let candidate {
                    let end = text.index(index, offsetBy: candidate.count)
                    let prefix = text[..<index].trimmingCharacters(in: .whitespaces)
                    let suffix = text[end...].trimmingCharacters(in: .whitespaces)
                    let unary = prefix.isEmpty || prefix.last.map { "+-*/^=<>~,:".contains($0) } == true
                    let scientific = (c == "+" || c == "-") && prefix.last.map { $0 == "e" || $0 == "E" } == true &&
                        prefix.dropLast().last.map(\.isNumber) == true && suffix.first.map(\.isNumber) == true
                    if !unary, !scientific, !suffix.isEmpty {
                        let level = candidate == " or " ? 0 : candidate == " and " ? 1 :
                            ["=", "==", "!=", "<", ">", "<=", ">=", "~"].contains(candidate) ? 2 :
                            ["+", "-"].contains(candidate) ? 3 : ["*", "/"].contains(candidate) ? 4 : 5
                        operators.append(Operator(text: candidate, range: index..<end, precedence: level))
                    }
                    index = end; continue
                }
            }
            index = text.index(after: index)
        }
        guard let level = operators.map(\.precedence).min() else { return nil }
        let matching = operators.filter { $0.precedence == level }
        return level == 5 ? matching.first : matching.last
    }

    private static func subscriptParts(_ value: String) -> (String, String)? {
        var depth = 0
        for index in value.indices {
            let c = value[index]
            if "([{".contains(c) { depth += 1 }
            if ")]}".contains(c) { depth -= 1 }
            guard c == "_", depth == 0 else { continue }
            let base = String(value[..<index]).trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = String(value[value.index(after: index)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if let contents = enclosed(suffix, open: "{", close: "}") {
                if let grouped = enclosed(base, open: "{", close: "}") { return (grouped, contents) }
                if (try? MathEngine.validatedIdentifier(base)) != nil { return (base, contents) }
            } else if !suffix.isEmpty, (try? MathEngine.validatedIdentifier(value)) != nil,
                      (try? MathEngine.validatedIdentifier(base)) != nil { return (base, suffix) }
            return nil
        }
        return nil
    }

    private static func enclosed(_ value: String, open: Character, close: Character) -> String? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.first == open, value.last == close else { return nil }
        var depth = 0
        for index in value.indices {
            if value[index] == open { depth += 1 }
            if value[index] == close { depth -= 1 }
            if depth == 0, value.index(after: index) != value.endIndex { return nil }
        }
        return depth == 0 ? String(value.dropFirst().dropLast()) : nil
    }

    private static func balanced(_ value: String) -> Bool {
        var stack: [Character] = []
        for c in value {
            switch c {
            case "(", "[", "{": stack.append(c)
            case ")": guard stack.popLast() == "(" else { return false }
            case "]": guard stack.popLast() == "[" else { return false }
            case "}": guard stack.popLast() == "{" else { return false }
            default: break
            }
        }
        return stack.isEmpty
    }

    private static func split(_ value: String, at delimiter: Character) -> [String] {
        var depth = 0, result: [String] = [], current = ""
        for c in value {
            if "([{".contains(c) { depth += 1 }
            if ")]}".contains(c) { depth -= 1 }
            if c == delimiter, depth == 0 { result.append(current.trimmingCharacters(in: .whitespacesAndNewlines)); current = "" }
            else { current.append(c) }
        }
        result.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
        return result
    }
}
