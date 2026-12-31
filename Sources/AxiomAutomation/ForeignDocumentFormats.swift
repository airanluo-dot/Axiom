import Foundation
import AxiomMath
import AxiomDocument

extension DocumentTextFormats {
    /// Extract only unescaped display math outside Markdown's literal code
    /// regions. Inline math, prose and code retain their original note source.
    static func importForeignMarkdown(_ text: String) throws -> [MathBlock] {
        try Task.checkCancellation()
        let units = Array(text.utf16), code = MathNoteTokenizer.codeRanges(in: text)
        var blocks: [MathBlock] = []
        var cursor = 0, noteStart = 0, codeIndex = 0
        var opening: Int?
        func source(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }
        func escaped(at position: Int) -> Bool {
            var start = position
            while start > 0, units[start - 1] == 92 { start -= 1 }
            return (position - start) % 2 == 1
        }
        while cursor < units.count {
            if cursor & 1023 == 0 { try Task.checkCancellation() }
            if opening == nil {
                while codeIndex < code.count, NSMaxRange(code[codeIndex]) <= cursor { codeIndex += 1 }
                if codeIndex < code.count, code[codeIndex].location <= cursor {
                    cursor = NSMaxRange(code[codeIndex]); continue
                }
            }
            if units[cursor] == 36, cursor + 1 < units.count, units[cursor + 1] == 36, !escaped(at: cursor) {
                if let start = opening {
                    if noteStart < start { blocks.append(MathBlock(kind: .note, source: source(noteStart..<start))) }
                    if start + 2 < cursor { blocks.append(MathBlock(kind: .expression, source: source((start + 2)..<cursor))) }
                    opening = nil
                    noteStart = cursor + 2
                } else { opening = cursor }
                cursor += 2
            } else { cursor += 1 }
        }
        guard opening == nil else { throw AutomationError.invalidArgument("Unclosed display-math delimiter in Markdown") }
        if noteStart < units.count { blocks.append(MathBlock(kind: .note, source: source(noteStart..<units.count))) }
        try Task.checkCancellation()
        return blocks
    }

    /// Foreign TeX has no embedded document context. Collect declaration names
    /// before parsing all displays, then preserve declaration syntax when
    /// emitting editable source. Standard radical/matrix/absolute notation is
    /// explicitly builtin, even if a user definition appears later in the file.
    static func importForeignLaTeX(_ text: String, engine: MathEngine) throws -> [MathBlock] {
        try Task.checkCancellation()
        let regex = try NSRegularExpression(pattern: #"\\\[([\s\S]*?)\\\]|\$\$([\s\S]*?)\$\$"#)
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        let displays = matches.compactMap { match -> (full: Range<String.Index>, inner: Range<String.Index>)? in
            guard let full = Range(match.range, in: text),
                  let inner = Range(match.range(at: match.range(at: 1).location == NSNotFound ? 2 : 1), in: text) else { return nil }
            return (full, inner)
        }
        let sources = displays.isEmpty ? [text] : displays.map { String(text[$0.inner]) }
        // These names only tell the existing parser to preserve the explicit
        // builtin identity of notation. No executable function is installed.
        let notationNames: Set<String> = ["sqrt", "root", "matrix", "abs"]
        let initial = MathParser(knownFunctions: engine.functionNames,
                                 customFunctions: engine.customFunctionNames.union(notationNames))
        func parsed(_ source: String, using parser: MathParser) throws -> MathExpression? {
            do { return try parser.parse(source) }
            catch is CancellationError { throw CancellationError() }
            catch { return nil }
        }
        var declared = Set<String>()
        for source in sources {
            try Task.checkCancellation()
            // A valid declaration head remains useful even when its body is
            // unfinished. It reserves syntax without evaluating a placeholder.
            if let equal = source.firstIndex(of: "=") {
                do {
                    let lhs = try MathParser.normalizedInput(String(source[..<equal]), customFunctions: notationNames)
                    let rhs = String(source[source.index(after: equal)...])
                    if let name = WorkspaceEvaluator.declaredFunctionName(in: lhs + "=" + rhs), name != "builtin" {
                        declared.insert(name)
                    }
                } catch is CancellationError { throw CancellationError() }
                catch { /* The original display is preserved if it cannot be parsed. */ }
            }
            if let expression = try parsed(source, using: initial),
               let name = WorkspaceEvaluator.declaredFunctionName(in: importedSource(expression)) {
                declared.insert(name)
            }
        }
        let parser = MathParser(knownFunctions: engine.functionNames.union(declared),
                                customFunctions: engine.customFunctionNames.union(declared).union(notationNames))
        if displays.isEmpty {
            if let expression = try parsed(text, using: parser) {
                return [MathBlock(kind: .expression, source: importedSource(expression))]
            }
            return text.isEmpty ? [] : [MathBlock(kind: .note, title: "LaTeX source", source: text)]
        }
        var blocks: [MathBlock] = [], cursor = text.startIndex
        for display in displays {
            try Task.checkCancellation()
            if cursor < display.full.lowerBound { blocks.append(MathBlock(kind: .note, source: String(text[cursor..<display.full.lowerBound]))) }
            if let expression = try parsed(String(text[display.inner]), using: parser) {
                blocks.append(MathBlock(kind: .expression, source: importedSource(expression)))
            } else {
                blocks.append(MathBlock(kind: .note, title: "Unparsed LaTeX display source", source: String(text[display.full])))
            }
            cursor = display.full.upperBound
        }
        if cursor < text.endIndex { blocks.append(MathBlock(kind: .note, source: String(text[cursor...]))) }
        try Task.checkCancellation()
        return blocks
    }

    private static func importedSource(_ expression: MathExpression) -> String {
        if case .binary("=", let left, let right) = expression {
            // A standard radical on the left is an equation, not a declaration
            // of a fictitious builtin(sqrt, x) function. Coordinate equations
            // also keep WorkspaceEvaluator's existing graph/binding rules.
            if case .call("builtin", _) = left { return expression.description }
            let candidate = left.description + "=" + right.description
            if WorkspaceEvaluator.definition(MathBlock(source: candidate)) != nil { return candidate }
        }
        return expression.description
    }
}
