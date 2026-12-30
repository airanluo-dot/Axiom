import Foundation

public enum MathNoteTokenKind: String, Codable, Sendable {
    case inlineFormula, displayedFormula, value

    public func encode(_ expression: String) -> String {
        switch self {
        case .inlineFormula: return "$" + expression + "$"
        case .displayedFormula: return "$$" + expression + "$$"
        case .value: return "{{" + expression + "}}"
        }
    }
}

/// A lossless source span. `range` uses UTF-16 offsets, as in NSString and NSTextView.
public struct MathNoteToken: Equatable, Sendable {
    public var range: NSRange
    public var original: String
    public var kind: MathNoteTokenKind?
    public var expression: String

    public init(range: NSRange, original: String, kind: MathNoteTokenKind? = nil, expression: String = "") {
        self.range = range; self.original = original; self.kind = kind; self.expression = expression
    }
}

/// The shared source grammar for native editing and portable document rendering.
/// Unfinished tokens, escaped dollar signs and code spans remain ordinary source.
public enum MathNoteTokenizer {
    public static func tokens(in source: String) -> [MathNoteToken] {
        let text = source as NSString
        guard let pattern = try? NSRegularExpression(pattern: #"(?s)(?<!\\)(\$\$(.*?)\$\$|\$([^\n$]*?)\$|\{\{(.*?)\}\})"#) else {
            return [MathNoteToken(range: NSRange(location: 0, length: text.length), original: source)]
        }
        var result: [MathNoteToken] = [], cursor = 0
        let codePattern = try? NSRegularExpression(pattern: #"(?s)(`+)(.*?)\1|~~~.*?~~~"#)
        let codeRanges = codePattern?.matches(in: source, range: NSRange(location: 0, length: text.length)).map(\.range) ?? []
        for match in pattern.matches(in: source, range: NSRange(location: 0, length: text.length)) {
            if codeRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) { continue }
            if match.range.location > cursor {
                let range = NSRange(location: cursor, length: match.range.location - cursor)
                result.append(MathNoteToken(range: range, original: text.substring(with: range)))
            }
            let kind: MathNoteTokenKind, content: NSRange
            if match.range(at: 2).location != NSNotFound { kind = .displayedFormula; content = match.range(at: 2) }
            else if match.range(at: 3).location != NSNotFound { kind = .inlineFormula; content = match.range(at: 3) }
            else { kind = .value; content = match.range(at: 4) }
            result.append(MathNoteToken(range: match.range, original: text.substring(with: match.range),
                                        kind: kind, expression: text.substring(with: content)))
            cursor = NSMaxRange(match.range)
        }
        if cursor < text.length {
            let range = NSRange(location: cursor, length: text.length - cursor)
            result.append(MathNoteToken(range: range, original: text.substring(with: range)))
        }
        return result
    }
}
