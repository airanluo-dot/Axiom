import Foundation

struct NormalizedSource {
    var text: String
    var spans: [SourceSpan]
}

/// A small, explicit mathematical input normalizer. It never executes TeX.
enum MathInputNormalizer {
    static func normalize(_ source: String) throws -> NormalizedSource {
        let characters = Array(source)
        var offsets = [0]
        for character in characters { offsets.append(offsets.last! + String(character).utf8.count) }
        func span(_ lower: Int, _ upper: Int) -> SourceSpan { SourceSpan(start: offsets[lower], end: offsets[upper]) }
        let replacements: [String: String] = [
            "cdot": "*", "times": "*", "div": "/", "pi": "pi", "theta": "theta", "alpha": "alpha", "beta": "beta", "gamma": "gamma", "phi": "phi", "tau": "tau", "infty": "inf", "le": "<=", "leq": "<=", "ge": ">=", "geq": ">=", "ne": "!=", "neq": "!=", "land": " and ", "lor": " or ", "lvert": "|", "rvert": "|", "vert": "|", "left": "", "right": "", "quad": " ", "qquad": " "
        ]
        let unicode: [Character: String] = [
            "−": "-", "–": "-", "×": "*", "·": "*", "÷": "/", "≤": "<=", "≥": ">=", "≠": "!=", "∞": "inf", "∧": " and ", "∨": " or ", "…": "...", "％": "%",
            "α": "alpha", "β": "beta", "γ": "gamma", "δ": "delta", "ε": "epsilon", "ζ": "zeta", "η": "eta", "θ": "theta", "ι": "iota", "κ": "kappa", "λ": "lambda", "μ": "mu", "ν": "nu", "ξ": "xi", "ο": "omicron", "π": "pi", "ρ": "rho", "σ": "sigma", "τ": "tau", "υ": "upsilon", "φ": "phi", "χ": "chi", "ψ": "psi", "ω": "omega",
            "Γ": "Gamma", "Δ": "Delta", "Θ": "Theta", "Λ": "Lambda", "Ξ": "Xi", "Π": "Pi", "Σ": "Sigma", "Υ": "Upsilon", "Φ": "Phi", "Ψ": "Psi", "Ω": "Omega"
        ]
        let superscript: [Character: String] = ["⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4", "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9", "⁻": "-", "⁺": "+"]

        func run(_ lower: Int, _ upper: Int, depth: Int) throws -> NormalizedSource {
            guard depth <= 128 else { throw MathError.resourceLimit("Formula nesting exceeds 128 levels") }
            var output = ""; var mapping: [SourceSpan] = []
            func append(_ text: String, _ sourceSpan: SourceSpan) { output += text; mapping += Array(repeating: sourceSpan, count: text.count) }
            func appendPart(_ part: NormalizedSource) { output += part.text; mapping += part.spans }
            func group(_ start: Int, open: Character = "{", close: Character = "}") throws -> (NormalizedSource, Int) {
                var position = start
                while position < upper && characters[position].isWhitespace { position += 1 }
                guard position < upper, characters[position] == open else { throw MathError.syntax("Expected \(open)", span(min(position, upper), min(position + 1, upper))) }
                var level = 1; let contentStart = position + 1; position += 1
                while position < upper && level > 0 {
                    if characters[position] == open { level += 1 }
                    if characters[position] == close { level -= 1 }
                    position += 1
                }
                guard level == 0 else { throw MathError.syntax("Unclosed \(open)", span(start, upper)) }
                return (try run(contentStart, position - 1, depth: depth + 1), position)
            }
            var i = lower
            while i < upper {
                let c = characters[i]
                if c == "\\" {
                    let begin = i; i += 1; let commandStart = i
                    while i < upper && characters[i].isLetter { i += 1 }
                    let command = String(characters[commandStart..<i])
                    if command == "frac" || command == "dfrac" || command == "tfrac" {
                        let (numerator, afterNumerator) = try group(i)
                        let (denominator, afterDenominator) = try group(afterNumerator)
                        append("((", span(begin, i)); appendPart(numerator); append(")/(", span(begin, i)); appendPart(denominator); append("))", span(begin, afterDenominator)); i = afterDenominator
                    } else if command == "sqrt" {
                        var index: NormalizedSource?
                        if i < upper && characters[i] == "[" { let result = try group(i, open: "[", close: "]"); index = result.0; i = result.1 }
                        let (radicand, after) = try group(i)
                        append(index == nil ? "sqrt(" : "root(", span(begin, i)); appendPart(radicand)
                        if let index { append(",", span(begin, i)); appendPart(index) }
                        append(")", span(begin, after)); i = after
                    } else if ["operatorname", "mathrm", "text"].contains(command) {
                        let (body, after) = try group(i); appendPart(body); i = after
                    } else if command == "begin" {
                        let (environment, afterName) = try group(i)
                        guard ["bmatrix", "pmatrix", "matrix", "cases"].contains(environment.text) else { throw MathError.syntax("Unsupported mathematical TeX environment", span(begin, afterName)) }
                        let closing = "\\end{\(environment.text)}", remainder = String(characters[afterName..<upper])
                        guard let closingRange = remainder.range(of: closing) else { throw MathError.syntax("Unclosed TeX environment", span(begin, upper)) }
                        let contentEnd = afterName + remainder.distance(from: remainder.startIndex, to: closingRange.lowerBound)
                        let after = afterName + remainder.distance(from: remainder.startIndex, to: closingRange.upperBound)
                        var rows: [(Int, Int)] = []; var start = afterName; var cursor = afterName
                        while cursor + 1 < contentEnd {
                            if characters[cursor] == "\\" && characters[cursor + 1] == "\\" { rows.append((start, cursor)); cursor += 2; start = cursor } else { cursor += 1 }
                        }
                        rows.append((start, contentEnd))
                        append(environment.text == "cases" ? "{" : "matrix([", span(begin, afterName))
                        var rowCount = 0
                        for row in rows where !String(characters[row.0..<row.1]).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            let content = try run(row.0, row.1, depth: depth + 1)
                            if rowCount > 0 { append(",", span(row.0, row.1)) }; rowCount += 1
                            if environment.text == "cases" {
                                let parts = content.text.split(separator: "&", maxSplits: 1, omittingEmptySubsequences: false)
                                if parts.count == 2, !parts[1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased().contains("otherwise") { append(String(parts[1]) + ":" + String(parts[0]), span(row.0, row.1)) }
                                else { append(String(parts[0]), span(row.0, row.1)) }
                            } else {
                                append("[", span(row.0, row.1)); appendPart(NormalizedSource(text: content.text.replacingOccurrences(of: "&", with: ","), spans: content.spans)); append("]", span(row.0, row.1))
                            }
                        }
                        append(environment.text == "cases" ? "}" : "])", span(begin, after)); i = after
                    } else if command.isEmpty {
                        if i < upper && [",", ";", "!", " "].contains(characters[i]) { append(" ", span(begin, i + 1)); i += 1 }
                        else if i < upper { append(String(characters[i]), span(begin, i + 1)); i += 1 }
                    } else { append(replacements[command] ?? command, span(begin, i)) }
                } else if c == "^", i + 1 < upper, characters[i + 1] == "{" {
                    let (body, after) = try group(i + 1)
                    append("^(", span(i, i + 2)); appendPart(body); append(")", span(i, after)); i = after
                } else if c == "_", i + 1 < upper, characters[i + 1] == "{" {
                    let (body, after) = try group(i + 1)
                    guard !body.text.isEmpty, body.text.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { throw MathError.syntax("A subscript identifier must contain letters or digits", span(i, after)) }
                    append("_", span(i, i + 1)); appendPart(body); i = after
                } else if superscript[c] != nil {
                    let begin = i; var power = ""
                    while i < upper, let digit = superscript[characters[i]] { power += digit; i += 1 }
                    append("^(\(power))", span(begin, i))
                } else if c == "√" { append("√", span(i, i + 1)); i += 1 }
                else if let replacement = unicode[c] { append(replacement, span(i, i + 1)); i += 1 }
                else { append(String(c), span(i, i + 1)); i += 1 }
            }
            return NormalizedSource(text: output, spans: mapping)
        }
        return try run(0, characters.count, depth: 0)
    }
}

public struct MathParser: Sendable {
    public var knownFunctions: Set<String>
    public init(knownFunctions: Set<String> = MathEngine.builtinFunctionNames) { self.knownFunctions = Set(knownFunctions.map(MathEngine.canonicalIdentifier)) }
    public func parse(_ source: String) throws -> MathExpression {
        guard source.utf8.count <= 1_000_000 else { throw MathError.resourceLimit("Expression exceeds 1 MB") }
        let normalized = try MathInputNormalizer.normalize(source)
        var parser = PrattParser(source: normalized, originalLength: source.utf8.count, functions: knownFunctions)
        return try parser.parse()
    }
}

private struct Token {
    enum Kind: Equatable { case number(String), identifier(String), operation(String), leftParen, rightParen, leftBracket, rightBracket, leftBrace, rightBrace, comma, semicolon, colon, bar, end }
    var kind: Kind
    var span: SourceSpan
}

private struct PrattParser {
    let source: NormalizedSource
    let originalLength: Int
    let functions: Set<String>
    var tokens: [Token] = []
    var cursor = 0
    var depth = 0
    var absoluteDepth = 0
    var current: Token { tokens[cursor] }

    mutating func parse() throws -> MathExpression {
        try tokenize()
        guard current.kind != .end else { throw MathError.syntax("Enter a mathematical expression", current.span) }
        let result = try expression(0)
        guard current.kind == .end else { throw MathError.syntax("Unexpected token", current.span) }
        return result
    }

    mutating func tokenize() throws {
        let characters = Array(source.text); var i = 0
        func sourceSpan(_ start: Int, _ end: Int) -> SourceSpan {
            guard start < source.spans.count else { return SourceSpan(start: originalLength, end: originalLength) }
            return SourceSpan(start: source.spans[start].start, end: source.spans[min(end - 1, source.spans.count - 1)].end)
        }
        while i < characters.count {
            let c = characters[i]
            if c.isWhitespace { i += 1; continue }
            let begin = i
            if c.isNumber || (c == "." && i + 1 < characters.count && characters[i + 1].isNumber) {
                var hasPoint = false
                while i < characters.count {
                    if characters[i].isNumber { i += 1 }
                    else if characters[i] == ".", !hasPoint, !(i + 1 < characters.count && characters[i + 1] == ".") { hasPoint = true; i += 1 }
                    else { break }
                }
                if i < characters.count && (characters[i] == "e" || characters[i] == "E") {
                    var exponentEnd = i + 1
                    if exponentEnd < characters.count && (characters[exponentEnd] == "+" || characters[exponentEnd] == "-") { exponentEnd += 1 }
                    let digitStart = exponentEnd
                    while exponentEnd < characters.count && characters[exponentEnd].isNumber { exponentEnd += 1 }
                    if exponentEnd > digitStart { i = exponentEnd }
                }
                tokens.append(Token(kind: .number(String(characters[begin..<i])), span: sourceSpan(begin, i))); continue
            }
            if c.isLetter || c == "_" {
                i += 1
                while i < characters.count && (characters[i].isLetter || characters[i].isNumber || characters[i] == "_" || characters[i] == "'") { i += 1 }
                let identifier = MathEngine.canonicalIdentifier(String(characters[begin..<i]))
                tokens.append(Token(kind: ["and", "or", "not"].contains(identifier) ? .operation(identifier) : .identifier(identifier), span: sourceSpan(begin, i))); continue
            }
            i += 1
            let kind: Token.Kind
            switch c {
            case "(": kind = .leftParen
            case ")": kind = .rightParen
            case "[": kind = .leftBracket
            case "]": kind = .rightBracket
            case "{": kind = .leftBrace
            case "}": kind = .rightBrace
            case ",": kind = .comma
            case ";": kind = .semicolon
            case ":": kind = .colon
            case "|": kind = .bar
            case "√": kind = .operation("sqrt")
            case "." where i + 1 < characters.count && characters[i] == "." && characters[i + 1] == ".": kind = .operation("..."); i += 2
            case "+", "-", "*", "/", "^", "!", "%", "=", "<", ">":
                var operation = String(c)
                if i < characters.count && characters[i] == "=" && ["=", "!", "<", ">"].contains(c) { operation += "="; i += 1 }
                if operation == "==" { operation = "=" }
                kind = .operation(operation)
            default: throw MathError.syntax("Unsupported character \(c)", sourceSpan(begin, i))
            }
            tokens.append(Token(kind: kind, span: sourceSpan(begin, i)))
        }
        tokens.append(Token(kind: .end, span: SourceSpan(start: originalLength, end: originalLength)))
    }

    mutating func advance() { cursor += 1 }
    mutating func expect(_ kind: Token.Kind, _ message: String) throws {
        guard current.kind == kind else { throw MathError.syntax(message, current.span) }; advance()
    }
    mutating func expression(_ minimum: Int) throws -> MathExpression {
        depth += 1; defer { depth -= 1 }
        guard depth <= 256 else { throw MathError.resourceLimit("Expression nesting exceeds 256 levels") }
        var left = try prefix()
        while true {
            if case .operation(let op) = current.kind, ["!", "%"].contains(op), minimum <= 10 { advance(); left = .unary(op, left); continue }
            if current.kind == .leftBracket && minimum <= 10 {
                advance()
                let row = try indexSelector()
                if current.kind == .semicolon {
                    advance(); let column = try indexSelector()
                    try expect(.rightBracket, "Expected ] after matrix indices")
                    if let row, let column { left = .call("matrixAt", [left, row, column]) }
                    else if let row { left = .call("matrixRows", [left, row]) }
                    else if let column { left = .call("matrixColumns", [left, column]) }
                    else { left = .call("matrix", [left]) }
                } else {
                    guard let row else { throw MathError.syntax("A list index is required", current.span) }
                    try expect(.rightBracket, "Expected ] after list index")
                    left = .call("at", [left, row])
                }
                continue
            }
            if current.kind == .leftBrace && minimum <= 2 {
                advance(); let condition = try expression(0); try expect(.rightBrace, "Expected } after domain restriction")
                left = .piecewise([(condition, left)], otherwise: nil); continue
            }
            let op: String; let binding: Int; let implicit: Bool
            if case .operation(let operation) = current.kind {
                op = operation; implicit = false
                switch operation {
                case "or": binding = 1
                case "and": binding = 2
                case "=", "!=", "<", ">", "<=", ">=": binding = 3
                case "...": binding = 4
                case "+", "-": binding = 5
                case "*", "/": binding = 6
                case "^": binding = 8
                default: return left
                }
            } else {
                switch current.kind {
                case .number, .identifier, .leftParen: op = "*"; binding = 6; implicit = true
                case .bar where absoluteDepth == 0: op = "*"; binding = 6; implicit = true
                default: return left
                }
            }
            guard binding >= minimum else { return left }
            if !implicit { advance() }
            let right = try expression(op == "^" ? binding : binding + 1)
            if op == "..." { left = .call("range", [left, right]) }
            else if binding == 3, let previous = lastComparisonOperand(left) { left = .binary("and", left, .binary(op, previous, right)) }
            else { left = .binary(op, left, right) }
        }
    }
    func lastComparisonOperand(_ expression: MathExpression) -> MathExpression? {
        if case .binary(let operation, _, let right) = expression {
            if ["=", "!=", "<", ">", "<=", ">="].contains(operation) { return right }
            if operation == "and" { return lastComparisonOperand(right) }
        }
        return nil
    }
    mutating func indexSelector() throws -> MathExpression? {
        if current.kind == .semicolon || current.kind == .rightBracket { return nil }
        var selections = [try expression(0)]
        while current.kind == .comma { advance(); selections.append(try expression(0)) }
        return selections.count == 1 ? selections[0] : .list(selections)
    }
    mutating func prefix() throws -> MathExpression {
        let token = current; advance()
        switch token.kind {
        case .number(let number): return .number(try Rational(decimal: number))
        case .identifier(let name):
            if current.kind == .operation("^"), functions.contains(name) {
                advance(); let exponent = try expression(9)
                try expect(.leftParen, "Expected ( after function power")
                var arguments: [MathExpression] = []
                if current.kind != .rightParen {
                    repeat { arguments.append(try expression(0)); if current.kind != .comma && current.kind != .semicolon { break }; advance() } while true
                }
                try expect(.rightParen, "Expected ) after function arguments")
                if exponent == .unary("-", .number(1)), let inverse = ["sin": "asin", "cos": "acos", "tan": "atan", "sec": "asec", "csc": "acsc", "cot": "acot"][name] { return .call(inverse, arguments) }
                return .binary("^", .call(name, arguments), exponent)
            }
            if current.kind == .leftParen && (functions.contains(name) || name.count > 1 || ["f", "g", "h"].contains(name)) {
                advance(); var arguments: [MathExpression] = []
                if current.kind != .rightParen {
                    repeat {
                        arguments.append(try expression(0))
                        if current.kind != .comma && current.kind != .semicolon { break }; advance()
                    } while true
                }
                try expect(.rightParen, "Expected ) after function arguments")
                return .call(name, arguments)
            }
            return .symbol(name)
        case .operation(let op) where ["+", "-", "not"].contains(op): return .unary(op, try expression(op == "not" ? 3 : 7))
        case .operation("sqrt"): return .call("sqrt", [try expression(7)])
        case .leftParen:
            let value = try expression(0); try expect(.rightParen, "Expected )"); return value
        case .bar:
            absoluteDepth += 1
            let value = try expression(0); try expect(.bar, "Expected closing absolute-value bar"); absoluteDepth -= 1
            return .call("abs", [value])
        case .leftBracket:
            var values: [MathExpression] = []
            if current.kind != .rightBracket {
                repeat { values.append(try expression(0)); if current.kind != .comma && current.kind != .semicolon { break }; advance() } while true
            }
            try expect(.rightBracket, "Expected ] after list")
            if values.count == 1, case .call("range", _) = values[0] { return values[0] }
            return .list(values)
        case .leftBrace:
            var pieces: [(condition: MathExpression, value: MathExpression)] = []; var otherwise: MathExpression?
            while current.kind != .rightBrace {
                let condition = try expression(0)
                if current.kind == .colon { advance(); let value = try expression(0); pieces.append((condition, value)) }
                else { otherwise = condition; break }
                if current.kind != .comma && current.kind != .semicolon { break }; advance()
            }
            try expect(.rightBrace, "Expected } after piecewise expression")
            return .piecewise(pieces, otherwise: otherwise)
        default: throw MathError.syntax("Expected a number, variable, or expression", token.span)
        }
    }
}
