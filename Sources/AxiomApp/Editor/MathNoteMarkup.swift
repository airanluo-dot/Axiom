#if os(macOS)
import Foundation

enum MathNoteTokenKind: String, Sendable {
    case inlineFormula, displayedFormula, value
    func encode(_ expression: String) -> String {
        switch self {
        case .inlineFormula: return "$" + expression + "$"
        case .displayedFormula: return "$$" + expression + "$$"
        case .value: return "{{" + expression + "}}"
        }
    }
}

struct MathNoteRun: Sendable {
    var range: NSRange
    var original: String
    var kind: MathNoteTokenKind?
    var expression: String
}

/// A reversible presentation of ordinary note text. Escaped dollar signs remain text.
enum MathNoteMarkup {
    static func runs(_ source: String) -> [MathNoteRun] {
        let text = source as NSString
        guard let pattern = try? NSRegularExpression(pattern: #"(?s)(?<!\\)(\$\$(.*?)\$\$|\$([^\n$]*?)\$|\{\{(.*?)\}\})"#) else {
            return [MathNoteRun(range: NSRange(location: 0, length: text.length), original: source, expression: "")]
        }
        var result: [MathNoteRun] = [], cursor = 0
        let codePattern = try? NSRegularExpression(pattern: #"(?s)(`+)(.*?)\1|~~~.*?~~~"#)
        let codeRanges = codePattern?.matches(in: source, range: NSRange(location: 0, length: text.length)).map(\.range) ?? []
        for match in pattern.matches(in: source, range: NSRange(location: 0, length: text.length)) {
            if codeRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) { continue }
            if match.range.location > cursor {
                let range = NSRange(location: cursor, length: match.range.location - cursor)
                result.append(MathNoteRun(range: range, original: text.substring(with: range), expression: ""))
            }
            let kind: MathNoteTokenKind, content: NSRange
            if match.range(at: 2).location != NSNotFound { kind = .displayedFormula; content = match.range(at: 2) }
            else if match.range(at: 3).location != NSNotFound { kind = .inlineFormula; content = match.range(at: 3) }
            else { kind = .value; content = match.range(at: 4) }
            result.append(MathNoteRun(range: match.range, original: text.substring(with: match.range),
                                      kind: kind, expression: text.substring(with: content)))
            cursor = NSMaxRange(match.range)
        }
        if cursor < text.length {
            let range = NSRange(location: cursor, length: text.length - cursor)
            result.append(MathNoteRun(range: range, original: text.substring(with: range), expression: ""))
        }
        return result
    }
}

struct MathNoteValue: Equatable, Sendable {
    var text: String
    var isError = false
    var notes: [String] = []
}

struct MathNoteEdit: Identifiable {
    let id = UUID()
    var range: NSRange
    var original: String
    var kind: MathNoteTokenKind
    var expression: String
}

struct MathNoteCommand {
    enum Kind { case insertFormula, insertValue, editSelection }
    let id = UUID()
    var kind: Kind
}
#endif
