import Foundation

struct NormalizedSource {
    var text: String
    var spans: [SourceSpan]
}

/// A small, explicit mathematical input normalizer. It never executes TeX.
enum MathInputNormalizer {
    static func normalize(_ source: String, customFunctions: Set<String> = []) throws -> NormalizedSource {
        let characters = Array(source)
        var offsets = [0]
        for character in characters { offsets.append(offsets.last! + String(character).utf8.count) }
        func span(_ lower: Int, _ upper: Int) -> SourceSpan { SourceSpan(start: offsets[lower], end: offsets[upper]) }
        let replacements: [String: String] = [
            "cdot": "*", "times": "*", "div": "/", "sim": "~", "pi": "pi", "theta": "theta", "alpha": "alpha", "beta": "beta", "gamma": "gamma", "phi": "phi", "tau": "tau", "infty": "inf", "prime": "'", "le": "<=", "leq": "<=", "ge": ">=", "geq": ">=", "ne": "!=", "neq": "!=", "land": " and ", "lor": " or ", "lvert": "|", "rvert": "|", "vert": "|", "left": "", "right": "", "quad": " ", "qquad": " "
        ]
        let unicode: [Character: String] = [
            "−": "-", "–": "-", "×": "*", "·": "*", "÷": "/", "∼": "~", "≤": "<=", "≥": ">=", "≠": "!=", "∞": "inf", "∧": " and ", "∨": " or ", "…": "...", "％": "%", "′": "'", "″": "''", "‴": "'''",
            "α": "alpha", "β": "beta", "γ": "gamma", "δ": "delta", "ε": "epsilon", "ζ": "zeta", "η": "eta", "θ": "theta", "ι": "iota", "κ": "kappa", "λ": "lambda", "μ": "mu", "ν": "nu", "ξ": "xi", "ο": "omicron", "π": "pi", "ρ": "rho", "σ": "sigma", "τ": "tau", "υ": "upsilon", "φ": "phi", "χ": "chi", "ψ": "psi", "ω": "omega",
            "Γ": "Gamma", "Δ": "Delta", "Θ": "Theta", "Λ": "Lambda", "Ξ": "Xi", "Π": "Pi", "Σ": "Sigma", "Υ": "Upsilon", "Φ": "Phi", "Ψ": "Psi", "Ω": "Omega"
        ]
        let superscript: [Character: String] = ["⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4", "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9", "⁻": "-", "⁺": "+"]
        var shortcutCells = 0

        func run(_ lower: Int, _ upper: Int, depth: Int, texGrouping: Bool = false) throws -> NormalizedSource {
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
                    if let token = control(at: position) { position = token.after; continue }
                    if characters[position] == open { level += 1 }
                    if characters[position] == close { level -= 1 }
                    position += 1
                }
                guard level == 0 else { throw MathError.syntax("Unclosed \(open)", span(start, upper)) }
                return (try run(contentStart, position - 1, depth: depth + 1, texGrouping: texGrouping), position)
            }
            func skippingWhitespace(_ start: Int) -> Int {
                var position = start
                while position < upper && characters[position].isWhitespace { position += 1 }
                return position
            }
            func control(at start: Int) -> (name: String, after: Int)? {
                guard start + 1 < upper, characters[start] == "\\" else { return nil }
                var end = start + 1
                if characters[end].isLetter {
                    while end < upper && characters[end].isLetter { end += 1 }
                } else { end += 1 }
                return (String(characters[(start + 1)..<end]), end)
            }
            func braceRange(_ start: Int) throws -> (content: Range<Int>, after: Int) {
                let opening = skippingWhitespace(start)
                guard opening < upper, characters[opening] == "{" else {
                    throw MathError.syntax("Expected {", span(opening, min(opening + 1, upper)))
                }
                var position = opening + 1, level = 1
                while position < upper {
                    if (position - opening) & 1023 == 0 { try Task.checkCancellation() }
                    if let command = control(at: position) { position = command.after; continue }
                    if characters[position] == "{" { level += 1 }
                    if characters[position] == "}" {
                        level -= 1
                        if level == 0 { return ((opening + 1)..<position, position + 1) }
                    }
                    position += 1
                }
                throw MathError.syntax("Unclosed {", span(opening, upper))
            }
            func trimmed(_ range: Range<Int>) -> Range<Int> {
                var lower = range.lowerBound, upper = range.upperBound
                while lower < upper && characters[lower].isWhitespace { lower += 1 }
                while upper > lower && characters[upper - 1].isWhitespace { upper -= 1 }
                return lower..<upper
            }
            func isOtherwise(_ source: String) -> Bool {
                let text = Array(source.lowercased())
                var lower = 0, upper = text.count, wrappers = 0
                while lower < upper {
                    if text[lower].isWhitespace { lower += 1 }
                    else if text[lower] == "(" { wrappers += 1; lower += 1 }
                    else { break }
                }
                for _ in 0..<wrappers {
                    while upper > lower && text[upper - 1].isWhitespace { upper -= 1 }
                    guard upper > lower, text[upper - 1] == ")" else { return false }
                    upper -= 1
                }
                while upper > lower && text[upper - 1].isWhitespace { upper -= 1 }
                return String(text[lower..<upper]) == "otherwise"
            }
            // A braced, two-column array is standard piecewise notation. An
            // unfenced array is deliberately not guessed to be a function or
            // matrix. TeX groups and nested environments own their separators.
            func appendBracedArray(afterLeft start: Int, sourceStart: Int) throws -> Int? {
                let opening = skippingWhitespace(start)
                guard let brace = control(at: opening), brace.name == "{" else { return nil }
                let environmentStart = skippingWhitespace(brace.after)
                guard let command = control(at: environmentStart), command.name == "begin" else { return nil }
                let name = try braceRange(command.after)
                guard String(characters[name.content]).trimmingCharacters(in: .whitespacesAndNewlines) == "array" else { return nil }
                let alignment = try braceRange(name.after)
                let columns = characters[alignment.content].filter { !$0.isWhitespace }
                guard columns.allSatisfy({ "lcr|".contains($0) }),
                      columns.filter({ $0 != "|" }).count == 2 else {
                    throw MathError.syntax("A braced piecewise array requires two l/c/r columns", span(name.after, alignment.after))
                }
                var rows: [(Range<Int>, Range<Int>)] = []
                var firstCell: Range<Int>?, cellStart = alignment.after
                var cursor = alignment.after, groupDepth = 0
                var environments: [String] = []
                var afterEnvironment: Int?
                func finishRow(at end: Int, allowEmpty: Bool) throws {
                    let lastCell = trimmed(cellStart..<end)
                    if allowEmpty, firstCell == nil, lastCell.isEmpty { return }
                    guard let firstCell, !trimmed(firstCell).isEmpty, !lastCell.isEmpty else {
                        throw MathError.syntax("Each piecewise array row needs a value and a condition", span(cellStart, end))
                    }
                    rows.append((trimmed(firstCell), lastCell))
                }
                while cursor < upper {
                    if (cursor - alignment.after) & 1023 == 0 { try Task.checkCancellation() }
                    if let token = control(at: cursor) {
                        if token.name == "begin" || token.name == "end" {
                            let nestedName = try braceRange(token.after)
                            let environment = String(characters[nestedName.content]).trimmingCharacters(in: .whitespacesAndNewlines)
                            if token.name == "begin" {
                                guard environments.count < 128 else { throw MathError.resourceLimit("Formula nesting exceeds 128 levels") }
                                environments.append(environment)
                            } else if environments.isEmpty {
                                guard environment == "array", groupDepth == 0 else {
                                    throw MathError.syntax("Mismatched piecewise array environment or group", span(cursor, nestedName.after))
                                }
                                try finishRow(at: cursor, allowEmpty: true)
                                afterEnvironment = nestedName.after; break
                            } else if environments.removeLast() != environment {
                                throw MathError.syntax("Mismatched nested TeX environment", span(cursor, nestedName.after))
                            }
                            cursor = nestedName.after; continue
                        }
                        if token.name == "\\", groupDepth == 0, environments.isEmpty {
                            try finishRow(at: cursor, allowEmpty: false)
                            firstCell = nil; cellStart = token.after
                        }
                        cursor = token.after; continue
                    }
                    if characters[cursor] == "{" { groupDepth += 1 }
                    if characters[cursor] == "}" {
                        guard groupDepth > 0 else { throw MathError.syntax("Unmatched TeX group", span(cursor, cursor + 1)) }
                        groupDepth -= 1
                    }
                    if characters[cursor] == "&", groupDepth == 0, environments.isEmpty {
                        guard firstCell == nil else {
                            throw MathError.syntax("A piecewise array row has more than two columns", span(cursor, cursor + 1))
                        }
                        firstCell = cellStart..<cursor; cellStart = cursor + 1
                    }
                    cursor += 1
                }
                guard let afterEnvironment, !rows.isEmpty else {
                    throw MathError.syntax("Unclosed or empty piecewise array", span(sourceStart, upper))
                }
                let closing = skippingWhitespace(afterEnvironment)
                guard let right = control(at: closing), right.name == "right" else {
                    throw MathError.syntax("Expected \\right. after a braced piecewise array", span(closing, min(closing + 1, upper)))
                }
                let invisibleDelimiter = skippingWhitespace(right.after)
                guard invisibleDelimiter < upper, characters[invisibleDelimiter] == "." else {
                    throw MathError.syntax("Expected an invisible right delimiter for a piecewise array", span(invisibleDelimiter, min(invisibleDelimiter + 1, upper)))
                }
                append("{", span(sourceStart, alignment.after))
                for (index, row) in rows.enumerated() {
                    let value = try run(row.0.lowerBound, row.0.upperBound, depth: depth + 1, texGrouping: true)
                    let condition = try run(row.1.lowerBound, row.1.upperBound, depth: depth + 1, texGrouping: true)
                    if index > 0 { append(",", span(row.0.lowerBound, row.1.upperBound)) }
                    if isOtherwise(condition.text) {
                        guard index == rows.count - 1 else {
                            throw MathError.syntax("Otherwise must be the final piecewise branch", span(row.1.lowerBound, row.1.upperBound))
                        }
                    } else {
                        appendPart(condition); append(":", span(row.0.lowerBound, row.1.upperBound))
                    }
                    appendPart(value)
                }
                append("}", span(closing, invisibleDelimiter + 1))
                return invisibleDelimiter + 1
            }
            var i = lower
            while i < upper {
                if (i - lower) & 1023 == 0 { try Task.checkCancellation() }
                let c = characters[i]
                if c == "#" || (c == "\\" && i + 1 < upper && characters[i + 1] == "#") {
                    let hash = c == "#" ? i : i + 1
                    var after = hash + 1
                    while after < upper && characters[after].isASCII && characters[after].isNumber { after += 1 }
                    if after + 1 < upper, characters[after] == ".", characters[after + 1].isNumber {
                        after += 1
                        while after < upper && characters[after].isNumber { after += 1 }
                        throw MathError.syntax("Matrix shortcut dimensions must be whole digits", span(i, after))
                    }
                    guard after == hash + 3, let shortcut = MatrixShortcut(String(characters[hash..<after])) else {
                        throw MathError.syntax("Use # followed by one row digit and one column digit, each 1...9. For larger dimensions use matrix(rows,columns).",
                                               span(i, after))
                    }
                    shortcutCells += shortcut.rows * shortcut.columns
                    guard shortcutCells <= 100_000 else { throw MathError.resourceLimit("Matrix shortcuts exceed 100000 expanded entries") }
                    // Keep an adjacent symbol from becoming part of the
                    // generated constructor's name during tokenization.
                    append(" " + shortcut.source + " ", span(i, after))
                    i = after
                } else if c == "{" {
                    var end = i + 1, nesting = 1
                    while end < upper && nesting > 0 {
                        if let token = control(at: end) { end = token.after; continue }
                        if characters[end] == "{" { nesting += 1 }
                        if characters[end] == "}" { nesting -= 1 }
                        end += 1
                    }
                    var suffix = end
                    while suffix < upper && characters[suffix].isWhitespace { suffix += 1 }
                    if nesting == 0, suffix + 1 < upper, characters[suffix] == "_", characters[suffix + 1] == "{" {
                        let (base, _) = try group(i), (index, after) = try group(suffix + 1)
                        let baseName = base.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        let indexName = index.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard let first = baseName.first, first.isLetter || first == "_",
                              baseName.dropFirst().allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "'" }),
                              !["and", "or", "not", "for", "with"].contains(baseName) else { throw MathError.syntax("A grouped subscript base must be one identifier", span(i, end)) }
                        guard !indexName.isEmpty, indexName.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { throw MathError.syntax("A subscript identifier must contain letters or digits", span(suffix, after)) }
                        append(baseName, span(i, end)); append("_", span(suffix, suffix + 1)); append(indexName, span(suffix + 1, after)); i = after
                    } else if texGrouping {
                        let (body, after) = try group(i)
                        append("(", span(i, i + 1)); appendPart(body); append(")", span(after - 1, after)); i = after
                    } else { append("{", span(i, i + 1)); i += 1 }
                } else if c == "\\" {
                    let begin = i; i += 1; let commandStart = i
                    while i < upper && characters[i].isLetter { i += 1 }
                    let command = String(characters[commandStart..<i])
                    if command == "frac" || command == "dfrac" || command == "tfrac" {
                        let (numerator, afterNumerator) = try group(i)
                        let (denominator, afterDenominator) = try group(afterNumerator)
                        append("((", span(begin, i)); appendPart(numerator); append(")/(", span(begin, i)); appendPart(denominator); append("))", span(begin, afterDenominator)); i = afterDenominator
                    } else if command == "sqrt" {
                        var index: NormalizedSource?
                        i = skippingWhitespace(i)
                        if i < upper && characters[i] == "[" { let result = try group(i, open: "[", close: "]"); index = result.0; i = result.1 }
                        let (radicand, after) = try group(i)
                        let function = index == nil ? "sqrt" : "root"
                        append(customFunctions.contains(function) ? "builtin(\(function)," : "\(function)(", span(begin, i)); appendPart(radicand)
                        if let index { append(",", span(begin, i)); appendPart(index) }
                        append(")", span(begin, after)); i = after
                    } else if command == "left", let after = try appendBracedArray(afterLeft: i, sourceStart: begin) {
                        i = after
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
                        let matrixStart = customFunctions.contains("matrix") ? "builtin(matrix,[" : "matrix(["
                        append(environment.text == "cases" ? "{" : matrixStart, span(begin, afterName))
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
                    let exponent = body.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !exponent.isEmpty, exponent.allSatisfy({ $0 == "'" }) { append(exponent, span(i, after)) }
                    else { append("^(", span(i, i + 2)); appendPart(body); append(")", span(i, after)) }
                    i = after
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
    public var customFunctions: Set<String>
    public init(knownFunctions: Set<String> = MathEngine.builtinFunctionNames, customFunctions: Set<String> = []) {
        self.knownFunctions = Set(knownFunctions.map(MathEngine.canonicalIdentifier))
        self.customFunctions = Set(customFunctions.map(MathEngine.canonicalIdentifier))
    }
    public func parse(_ source: String) throws -> MathExpression {
        try Task.checkCancellation()
        guard source.utf8.count <= 1_000_000 else { throw MathError.resourceLimit("Expression exceeds 1 MB") }
        let normalized = try MathInputNormalizer.normalize(source, customFunctions: customFunctions)
        var parser = PrattParser(source: normalized, originalLength: source.utf8.count, functions: knownFunctions, customFunctions: customFunctions)
        return try parser.parse()
    }
}

private struct Token {
    enum Kind: Equatable { case number(String), identifier(String), operation(String), leftParen, rightParen, leftBracket, rightBracket, leftBrace, rightBrace, comma, semicolon, colon, bar, dot, end }
    var kind: Kind
    var span: SourceSpan
}

private struct PrattParser {
    let source: NormalizedSource
    let originalLength: Int
    let functions: Set<String>
    let customFunctions: Set<String>
    var tokens: [Token] = []
    var cursor = 0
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
                    else if characters[i] == ".", !hasPoint,
                            !(i + 1 < characters.count && (characters[i + 1] == "." || characters[i + 1].isLetter || characters[i + 1] == "_")) { hasPoint = true; i += 1 }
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
                tokens.append(Token(kind: ["and", "or", "not", "for", "with"].contains(identifier) ? .operation(identifier) : .identifier(identifier), span: sourceSpan(begin, i))); continue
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
            case ".": kind = .dot
            case "+", "-", "*", "/", "^", "!", "%", "=", "<", ">", "~":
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
    /// A child expression suspends its parent at a specific grammar rule.
    /// Keep those rules on the heap. Deep but valid returned expressions
    /// otherwise consume the small native stacks used by async callers.
    private struct Context {
        let minimum: Int
        let allowOpenRange: Bool
    }

    private enum Step {
        case value(MathExpression)
        case child(Int, Resume, allowOpenRange: Bool = false)
    }

    // Sibling expressions append to a single buffer. Copying an accumulated
    // argument array for each suspended child would make long lists quadratic.
    private final class Elements {
        var values: [MathExpression]
        var ellipses: [Bool] = []
        init(_ values: [MathExpression] = []) { self.values = values }
    }

    private final class Branches {
        var pairs: [(condition: MathExpression, value: MathExpression)] = []
    }

    private enum Axis {
        case row
        case column(MathExpression?)
    }

    private enum Resume {
        case binary(MathExpression, String, Int)
        case unary(String)
        case functionPower(String)
        case argument(String, Elements, MathExpression?, String)
        case group(SourceSpan)
        case coordinate(SourceSpan, Elements)
        case absolute
        case radical
        case listElement(SourceSpan, Elements, Int)
        case condition(Branches)
        case branch(Branches, MathExpression)
        case restriction(MathExpression)
        case binding(String, Elements, Bool)
        case selection(MathExpression, Axis, Elements)
    }

    mutating func expression(_ minimum: Int, allowOpenRange: Bool = false) throws -> MathExpression {
        var context = Context(minimum: minimum, allowOpenRange: allowOpenRange)
        var parents: [(Context, Resume)] = []
        var step = try prefix()
        while true {
            try Task.checkCancellation()
            switch step {
            case .child(let priority, let resume, let openRange):
                // The root consumes one of the original 256 levels.
                guard parents.count < 255 else {
                    throw MathError.resourceLimit("Expression nesting exceeds 256 levels")
                }
                parents.append((context, resume))
                context = Context(minimum: priority, allowOpenRange: openRange)
                step = try prefix()
            case .value(let left):
                if let next = try suffix(of: left, in: context) {
                    step = next
                } else if let (parent, rule) = parents.popLast() {
                    context = parent
                    step = try resume(rule, with: left)
                } else {
                    return left
                }
            }
        }
    }

    private mutating func suffix(of left: MathExpression, in context: Context) throws -> Step? {
        let minimum = context.minimum
        if current.kind == .dot && minimum <= 10 {
            advance()
            guard case .identifier(let member) = current.kind else {
                throw MathError.syntax("Expected a property or method name after .", current.span)
            }
            advance()
            let arguments: [MathExpression] = [left, .symbol(member)]
            guard current.kind == .leftParen else { return .value(.call("member", arguments)) }
            advance()
            return try beginCall("member", arguments: arguments, message: "Expected ) after method arguments")
        }
        if case .operation(let keyword) = current.kind, ["for", "with"].contains(keyword), minimum <= 0 {
            advance()
            return try binding(keyword, Elements([left]), matrix: false)
        }
        if case .operation(let op) = current.kind, ["!", "%"].contains(op), minimum <= 10 {
            advance()
            return .value(.unary(op, left))
        }
        if current.kind == .leftBracket && minimum <= 10 {
            advance()
            return try selector(left, axis: .row)
        }
        if current.kind == .leftBrace && minimum <= 2 {
            advance()
            return .child(0, .restriction(left))
        }

        let op: String, binding: Int, implicit: Bool
        if case .operation(let operation) = current.kind {
            op = operation
            implicit = false
            switch operation {
            case "~": binding = 0
            case "or": binding = 1
            case "and": binding = 2
            case "=", "!=", "<", ">", "<=", ">=": binding = 3
            case "...": binding = 4
            case "+", "-": binding = 5
            case "*", "/": binding = 6
            case "^": binding = 8
            default: return nil
            }
        } else {
            switch current.kind {
            case .number, .identifier, .leftParen: break
            case .bar where absoluteDepth == 0: break
            default: return nil
            }
            op = "*"
            binding = 6
            implicit = true
        }
        guard binding >= minimum else { return nil }
        if !implicit { advance() }
        if op == "...", context.allowOpenRange, current.kind == .rightBracket || current.kind == .semicolon {
            return .value(.call("__openRange", [left]))
        }
        return .child(op == "^" ? binding : binding + 1, .binary(left, op, binding))
    }

    private func lastComparisonOperand(_ expression: MathExpression) -> MathExpression? {
        var current = expression
        while case .binary(let operation, _, let right) = current {
            if ["=", "!=", "<", ">", "<=", ">="].contains(operation) { return right }
            guard operation == "and" else { return nil }
            current = right
        }
        return nil
    }

    private mutating func prefix() throws -> Step {
        let token = current
        advance()
        switch token.kind {
        case .number(let number):
            return .value(.number(try Rational(decimal: number)))
        case .identifier(let name):
            if current.kind == .operation("^"), functions.contains(name) {
                advance()
                return .child(9, .functionPower(name))
            }
            if current.kind == .leftParen && (functions.contains(name) || name.count > 1 || ["f", "g", "h"].contains(name)) {
                advance()
                return try beginCall(name)
            }
            return .value(.symbol(name))
        case .operation(let op) where ["+", "-", "not"].contains(op):
            return .child(op == "not" ? 3 : 7, .unary(op))
        case .operation(let keyword) where ["for", "with"].contains(keyword):
            try expect(.leftParen, "Expected ( after \(keyword)")
            return try beginCall(keyword, message: "Expected ) after \(keyword) arguments")
        case .operation("sqrt"):
            return .child(7, .radical)
        case .leftParen:
            return .child(0, .group(token.span))
        case .bar:
            absoluteDepth += 1
            return .child(0, .absolute)
        case .leftBracket:
            if current.kind == .rightBracket { advance(); return .value(.list([])) }
            return .child(0, .listElement(token.span, Elements(), cursor))
        case .leftBrace:
            if current.kind == .rightBrace { advance(); return .value(.piecewise([], otherwise: nil)) }
            return .child(0, .condition(Branches()))
        default:
            throw MathError.syntax("Expected a number, variable, or expression", token.span)
        }
    }

    private mutating func resume(_ rule: Resume, with value: MathExpression) throws -> Step {
        switch rule {
        case .binary(let left, let op, let binding):
            if op == "..." { return .value(.call("range", [left, value])) }
            if binding == 3, let previous = lastComparisonOperand(left) {
                return .value(.binary("and", left, .binary(op, previous, value)))
            }
            return .value(.binary(op, left, value))
        case .unary(let op): return .value(.unary(op, value))
        case .functionPower(let name):
            try expect(.leftParen, "Expected ( after function power")
            return try beginCall(name, exponent: value)
        case .argument(let name, let arguments, let exponent, let message):
            arguments.values.append(value)
            if separator() { return .child(0, rule) }
            return try finishCall(name, arguments.values, exponent, message)
        case .group(let span):
            if current.kind != .comma { try expect(.rightParen, "Expected )"); return .value(value) }
            advance()
            return .child(0, .coordinate(span, Elements([value])))
        case .coordinate(let span, let coordinates):
            coordinates.values.append(value)
            guard coordinates.values.count <= 3 else {
                throw MathError.syntax("A point has two or three coordinates; use [..] for a list", span)
            }
            if current.kind == .comma { advance(); return .child(0, rule) }
            try expect(.rightParen, "Expected ) after point coordinates")
            return .value(.call("point", coordinates.values))
        case .absolute:
            try expect(.bar, "Expected closing absolute-value bar")
            absoluteDepth -= 1
            return .value(selection("abs", [value]))
        case .radical:
            return .value(selection("sqrt", [value]))
        case .listElement(let span, let elements, let start):
            elements.values.append(value)
            elements.ellipses.append(hasTopLevelEllipsis(from: start, to: cursor))
            if separator() { return .child(0, .listElement(span, elements, cursor)) }
            try expect(.rightBracket, "Expected ] after list")
            return try finishList(elements, span: span)
        case .condition(let branches):
            if current.kind == .colon { advance(); return .child(0, .branch(branches, value)) }
            try expect(.rightBrace, "Expected } after piecewise expression")
            return .value(.piecewise(branches.pairs, otherwise: value))
        case .branch(let branches, let condition):
            branches.pairs.append((condition, value))
            if separator() && current.kind != .rightBrace { return .child(0, .condition(branches)) }
            try expect(.rightBrace, "Expected } after piecewise expression")
            return .value(.piecewise(branches.pairs, otherwise: nil))
        case .restriction(let left):
            try expect(.rightBrace, "Expected } after domain restriction")
            return .value(.piecewise([(value, left)], otherwise: nil))
        case .binding(let keyword, let arguments, let matrix):
            arguments.values.append(value)
            let axisSeparator = keyword == "for" && current.kind == .semicolon
            if current.kind == .comma || axisSeparator, cursor + 2 < tokens.count,
               case .identifier = tokens[cursor + 1].kind, tokens[cursor + 2].kind == .operation("=") {
                if matrix || (axisSeparator && arguments.values.count != 3) {
                    throw MathError.syntax("A matrix comprehension takes exactly one row and one column binding", current.span)
                }
                advance()
                return try binding(keyword, arguments, matrix: axisSeparator)
            }
            return .value(matrix ? MatrixComprehension.expression(arguments.values) : .call(keyword, arguments.values))
        case .selection(let base, let axis, let elements):
            elements.values.append(value)
            if current.kind == .comma { advance(); return .child(0, rule) }
            let index: MathExpression = elements.values.count == 1 ? value : .list(elements.values)
            return try finishSelector(base, axis: axis, index: index)
        }
    }

    private mutating func separator() -> Bool {
        guard current.kind == .comma || current.kind == .semicolon else { return false }
        advance()
        return true
    }

    private mutating func beginCall(_ name: String, arguments: [MathExpression] = [],
                                    exponent: MathExpression? = nil,
                                    message: String = "Expected ) after function arguments") throws -> Step {
        if current.kind == .rightParen { return try finishCall(name, arguments, exponent, message) }
        return .child(0, .argument(name, Elements(arguments), exponent, message))
    }

    private mutating func finishCall(_ name: String, _ arguments: [MathExpression],
                                     _ exponent: MathExpression?, _ message: String) throws -> Step {
        try expect(.rightParen, message)
        guard let exponent else { return .value(.call(name, arguments)) }
        if exponent == .unary("-", .number(1)),
           let inverse = ["sin": "asin", "cos": "acos", "tan": "atan", "sec": "asec", "csc": "acsc", "cot": "acot"][name] {
            return .value(.call(inverse, arguments))
        }
        return .value(.binary("^", .call(name, arguments), exponent))
    }

    private mutating func binding(_ keyword: String, _ arguments: Elements, matrix: Bool) throws -> Step {
        guard case .identifier(let name) = current.kind else {
            throw MathError.syntax("Expected a variable after \(keyword)", current.span)
        }
        advance()
        try expect(.operation("="), "Expected = after a bound variable")
        arguments.values.append(.symbol(name))
        return .child(1, .binding(keyword, arguments, matrix))
    }

    private func finishList(_ elements: Elements, span: SourceSpan) throws -> Step {
        let ellipses = elements.ellipses, values = elements.values
        if ellipses.last == true, case .call("range", let bounds)? = values.last, bounds.count == 2 {
            guard !ellipses.dropLast().contains(true) else { throw MathError.syntax("Use join to combine separate ranges", span) }
            if values.count == 1 { return .value(values[0]) }
            return .value(.call("rangePattern", [.list(Array(values.dropLast()) + [bounds[0]]), bounds[1]]))
        }
        if ellipses.contains(true) {
            throw MathError.syntax("A range ellipsis must terminate its list; use join for additional values", span)
        }
        return .value(.list(values))
    }

    private mutating func selector(_ base: MathExpression, axis: Axis) throws -> Step {
        if current.kind == .semicolon || current.kind == .rightBracket {
            return try finishSelector(base, axis: axis, index: nil)
        }
        return .child(0, .selection(base, axis, Elements()), allowOpenRange: true)
    }

    private mutating func finishSelector(_ base: MathExpression, axis: Axis, index: MathExpression?) throws -> Step {
        switch axis {
        case .row:
            if current.kind == .semicolon {
                advance()
                return try selector(base, axis: .column(index))
            }
            guard let index else { throw MathError.syntax("A list index is required", current.span) }
            try expect(.rightBracket, "Expected ] after list index")
            if case .call("__openRange", let arguments) = index, let start = arguments.first {
                return .value(.call("slice", [base, start]))
            }
            return .value(.call("at", [base, index]))
        case .column(let row):
            try expect(.rightBracket, "Expected ] after matrix indices")
            if row?.isOpenRange == true || index?.isOpenRange == true {
                throw MathError.syntax("Use bounded ranges for matrix indices", current.span)
            }
            if let row, let index { return .value(selection("matrixAt", [base, row, index])) }
            if let row { return .value(selection("matrixRows", [base, row])) }
            if let index { return .value(selection("matrixColumns", [base, index])) }
            return .value(selection("matrix", [base]))
        }
    }

    // Bracket and radical syntax always selects the standard operation,
    // including when an ordinary function of the same name is overridden.
    private func selection(_ name: String, _ arguments: [MathExpression]) -> MathExpression {
        customFunctions.contains(name) ? .call("builtin", [.symbol(name)] + arguments) : .call(name, arguments)
    }

    private func hasTopLevelEllipsis(from start: Int, to end: Int) -> Bool {
        var nesting = 0
        for index in start..<end {
            switch tokens[index].kind {
            case .leftParen, .leftBracket, .leftBrace: nesting += 1
            case .rightParen, .rightBracket, .rightBrace: nesting -= 1
            case .operation("...") where nesting == 0: return true
            default: break
            }
        }
        return false
    }
}

private extension MathExpression {
    var isOpenRange: Bool { if case .call("__openRange", _) = self { return true }; return false }
}
