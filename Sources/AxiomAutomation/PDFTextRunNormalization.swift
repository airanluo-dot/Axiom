import Foundation

extension PDFLogicalText {
    /// Widths of a generated, single-byte Type 1 or TrueType font, in the PDF
    /// font's thousandths of an em. The embedded outline and encoding remain
    /// unchanged; these are the same advances a PDF reader uses for Tj/TJ.
    struct FontMetrics {
        let firstCharacter: Int
        let widths: [Double]

        func width(_ code: UInt8) -> Double? {
            let index = Int(code) - firstCharacter
            guard widths.indices.contains(index), widths[index].isFinite else { return nil }
            return widths[index]
        }
    }

    /// Repack consecutive compatible glyphs into one real TJ operation. Quartz
    /// emits isolated text objects around some variable-font underscores; the
    /// new operation keeps their font, order, and individual positions intact.
    /// No glyph is added, hidden, moved to another line, or rasterized.
    ///
    /// Only explicit-Tm text objects are eligible. A later Td/T*/quote operator
    /// depends on the original text-line matrix, so that entire object remains
    /// untouched. Likewise, clipping text, composite fonts, and unrecognised
    /// state are not rewritten. Native per-glyph marked-content boundaries are
    /// barriers, preserving their Unicode replacement text exactly.
    static func normalizeTextRuns(in data: Data, sourceIDs: Set<Int>, fonts: [String: FontMetrics]) throws -> Data {
        if sourceIDs.isEmpty || fonts.isEmpty { return data }
        let operations = try ContentOperation.parse(data)
        let unsafeObjects = unsafeTextObjects(operations)
        var state = TextGraphicsState()
        var saved: [TextGraphicsState] = []
        var matrix: TextMatrix? = .identity
        var scopes: [Int?] = []
        var objectNumber = 0
        var insideText = false
        var styleSerial = 0
        var glyphCount = 0
        var group: [GlyphOperation] = []
        var edits: [(range: Range<Int>, bytes: [UInt8])] = []

        func flush() throws {
            guard group.count > 1 else { group.removeAll(keepingCapacity: true); return }
            let first = group[0]
            var fragments: [String] = []
            var bytes = Data()
            var previous: (code: UInt8, position: Double)?
            for item in group {
                for glyph in item.glyphs {
                    let position = item.offset + glyph.position
                    if let previous {
                        guard let width = first.metrics.width(previous.code) else { throw failure("A generated glyph has no font width") }
                        let word = previous.code == 32 ? first.state.wordSpacing : 0
                        let advance = (width * 0.001 * first.state.fontSize + first.state.characterSpacing + word) * first.state.horizontalScale
                        let adjustment = (previous.position + advance - position) * 1000 / (first.state.fontSize * first.state.horizontalScale)
                        if adjustment != 0 {
                            if !bytes.isEmpty { fragments.append(hexString(bytes)); bytes.removeAll(keepingCapacity: true) }
                            fragments.append(try number(adjustment))
                        }
                    }
                    bytes.append(glyph.code)
                    previous = (glyph.code, position)
                }
            }
            if !bytes.isEmpty { fragments.append(hexString(bytes)) }
            // Preserve the position left by each original showing operator.
            // Tm also changes Tlm, which is why the preflight excludes every
            // object that subsequently uses relative/line-based positioning.
            let replacement = "[ " + fragments.joined(separator: " ") + " ] TJ\n" + (try first.after.source()) + " Tm"
            edits.append((first.range, Array(replacement.utf8)))
            for item in group.dropFirst() {
                edits.append((item.range, Array((try item.after.source() + " Tm").utf8)))
            }
            group.removeAll(keepingCapacity: true)
        }

        for (index, operation) in operations.enumerated() {
            if index & 255 == 0 { try Task.checkCancellation() }
            switch operation.name {
            case "BDC", "BMC":
                try flush()
                let inherited: Int? = scopes.last.flatMap { $0 }
                let identifier = operation.markedContentID
                scopes.append(identifier.flatMap { sourceIDs.contains($0) ? $0 : nil } ?? inherited)
            case "EMC":
                try flush()
                guard !scopes.isEmpty else { throw failure("Unbalanced generated marked content") }
                scopes.removeLast()
            case "q": saved.append(state)
            case "Q":
                guard let restored = saved.popLast() else { throw failure("Unbalanced generated graphics-state stack") }
                state = restored
            case "cm":
                state.transform = try TextMatrix(operation.numbers(count: 6)).followed(by: state.transform)
            case "BT":
                objectNumber += 1; insideText = true; matrix = .identity
            case "ET": insideText = false
            case "Tm": matrix = try TextMatrix(operation.numbers(count: 6))
            case "Tf":
                guard operation.arguments.count == 2, case .name(let font) = operation.arguments[0].kind,
                      let size = operation.arguments[1].number else { throw failure("Invalid generated font selection") }
                state.font = font; state.fontSize = size
            case "Tc": state.characterSpacing = try operation.numbers(count: 1)[0]
            case "Tw": state.wordSpacing = try operation.numbers(count: 1)[0]
            case "Tz": state.horizontalScale = try operation.numbers(count: 1)[0] / 100
            case "Ts": state.rise = try operation.numbers(count: 1)[0]
            case "Tr": state.renderingMode = try operation.numbers(count: 1)[0]
            case "TL": break // No eligible object uses text leading.
            case "Tj", "TJ":
                guard insideText, let before = matrix, let font = state.font, let metrics = fonts[font],
                      let show = try operation.glyphs(metrics: metrics, state: state) else {
                    try flush(); matrix = nil; continue
                }
                let after = before.advanced(by: show.advance)
                matrix = after
                glyphCount += show.glyphs.count
                guard glyphCount <= 4_000_000 else { throw failure("Generated PDF text exceeds its glyph-normalization budget") }
                let active: Int? = scopes.last.flatMap { $0 }
                guard active != nil, !unsafeObjects.contains(objectNumber), state.fontSize > 0,
                      state.horizontalScale != 0, (0.0...2.0).contains(state.renderingMode), after.isFinite else {
                    try flush(); continue
                }
                if show.glyphs.isEmpty { continue }
                let effective = before.followed(by: state.transform)
                var offset: Double = 0
                if let first = group.first {
                    if let translation = first.translation(to: effective, state: state) { offset = translation }
                    else { try flush() }
                }
                group.append(.init(range: operation.range, glyphs: show.glyphs, after: after,
                                   effective: effective, state: state, metrics: metrics, offset: offset))
            case "Td", "TD", "T*", "'", "\"":
                // Relative text-positioning objects are deliberately untouched.
                // A later explicit Tm may make their position known again, but
                // the preflight still keeps the entire original object intact.
                try flush(); matrix = nil
            default:
                try flush()
                // Be conservative about every drawing/colour/ExtGState change.
                // q/Q save and restore this identity together with the CTM and
                // text state, so compatible fragments need identical styles.
                styleSerial += 1; state.style = styleSerial
                if operation.name == "gs" { state.font = nil }
            }
        }
        try flush()
        guard scopes.isEmpty, saved.isEmpty else { throw failure("Unterminated generated PDF graphics state") }
        return try apply(edits: edits, to: Array(data))
    }

    private static func unsafeTextObjects(_ operations: [ContentOperation]) -> Set<Int> {
        var result = Set<Int>(), number = 0
        var inside = false
        for operation in operations {
            if operation.name == "BT" { number += 1; inside = true }
            else if operation.name == "ET" { inside = false }
            else if inside && ["Td", "TD", "T*", "'", "\"", "q", "Q", "cm"].contains(operation.name) { result.insert(number) }
        }
        return result
    }

    private struct TextGraphicsState {
        var transform = TextMatrix.identity
        var font: String?
        var fontSize: Double = 0
        var characterSpacing: Double = 0
        var wordSpacing: Double = 0
        var horizontalScale: Double = 1
        var rise: Double = 0
        var renderingMode: Double = 0
        var style: Int = 0
    }

    private struct TextMatrix {
        let a: Double, b: Double, c: Double, d: Double, e: Double, f: Double
        static let identity = TextMatrix([1, 0, 0, 1, 0, 0])
        init(_ numbers: [Double]) {
            a = numbers[0]; b = numbers[1]; c = numbers[2]
            d = numbers[3]; e = numbers[4]; f = numbers[5]
        }
        var isFinite: Bool { [a, b, c, d, e, f].allSatisfy(\.isFinite) }
        func followed(by outer: TextMatrix) -> TextMatrix {
            let aa = a * outer.a + b * outer.c
            let bb = a * outer.b + b * outer.d
            let cc = c * outer.a + d * outer.c
            let dd = c * outer.b + d * outer.d
            let ee = e * outer.a + f * outer.c + outer.e
            let ff = e * outer.b + f * outer.d + outer.f
            return .init([aa, bb, cc, dd, ee, ff])
        }
        func advanced(by amount: Double) -> TextMatrix { .init([a, b, c, d, e + a * amount, f + b * amount]) }
        func source() throws -> String { try [a, b, c, d, e, f].map(PDFLogicalText.number).joined(separator: " ") }
    }

    private struct GlyphPosition {
        let code: UInt8
        let position: Double
    }

    private struct GlyphOperation {
        let range: Range<Int>
        let glyphs: [GlyphPosition]
        let after: TextMatrix
        let effective: TextMatrix
        let state: TextGraphicsState
        let metrics: FontMetrics
        let offset: Double

        func translation(to other: TextMatrix, state candidate: TextGraphicsState) -> Double? {
            guard candidate.font == state.font, candidate.fontSize == state.fontSize,
                  candidate.horizontalScale == state.horizontalScale, candidate.rise == state.rise,
                  candidate.renderingMode == state.renderingMode, candidate.style == state.style,
                  other.a == effective.a, other.b == effective.b, other.c == effective.c, other.d == effective.d else { return nil }
            let determinant = effective.a * effective.d - effective.b * effective.c
            guard determinant.isFinite, determinant != 0 else { return nil }
            let dx = other.e - effective.e, dy = other.f - effective.f
            let perpendicular = -effective.b * dx + effective.a * dy
            // An exactly shared baseline is required; distinct lines/scripts
            // are never merged based on their visual proximity.
            guard perpendicular == 0 else { return nil }
            let offset = (effective.d * dx - effective.c * dy) / determinant
            return offset.isFinite ? offset : nil
        }
    }

    private struct ContentOperation {
        let name: String
        let arguments: [ContentToken]
        let range: Range<Int>

        static func parse(_ data: Data) throws -> [ContentOperation] {
            var parser = ContentParser(bytes: Array(data))
            var arguments: [ContentToken] = []
            var result: [ContentOperation] = []
            while let token = try parser.next() {
                if case .word(let word) = token.kind, token.number == nil, !["true", "false", "null"].contains(word) {
                    guard word != "BI" else { throw failure("Unexpected inline image in generated text") }
                    let start = arguments.first?.range.lowerBound ?? token.range.lowerBound
                    result.append(.init(name: word, arguments: arguments, range: start..<token.range.upperBound))
                    arguments.removeAll(keepingCapacity: true)
                } else { arguments.append(token) }
            }
            guard arguments.isEmpty else { throw failure("Generated PDF operators have trailing operands") }
            return result
        }

        var markedContentID: Int? {
            guard name == "BDC", arguments.count == 2, case .dictionary(let values) = arguments[1].kind else { return nil }
            var index = 0
            while index + 1 < values.count {
                if case .name("MCID") = values[index].kind, case .word(let source) = values[index + 1].kind { return Int(source) }
                index += 2
            }
            return nil
        }

        func numbers(count: Int) throws -> [Double] {
            let result = arguments.compactMap(\.number)
            guard arguments.count == count, result.count == count else { throw failure("Invalid operands for generated PDF " + name) }
            return result
        }

        func glyphs(metrics: FontMetrics, state: TextGraphicsState) throws -> (glyphs: [GlyphPosition], advance: Double)? {
            guard arguments.count == 1 else { throw failure("Invalid generated text-showing operator") }
            let pieces: [ContentToken]
            if name == "TJ" {
                guard case .array(let elements) = arguments[0].kind else { throw failure("Generated TJ has no array") }
                pieces = elements
            } else { pieces = arguments }
            var result: [GlyphPosition] = [], position: Double = 0
            for piece in pieces {
                if case .string(let data) = piece.kind {
                    for code in data {
                        guard let width = metrics.width(code) else { return nil }
                        result.append(.init(code: code, position: position))
                        let word = code == 32 ? state.wordSpacing : 0
                        let amount = width * 0.001 * state.fontSize + state.characterSpacing + word
                        position += amount * state.horizontalScale
                    }
                } else if name == "TJ", let adjustment = piece.number {
                    position -= adjustment * 0.001 * state.fontSize * state.horizontalScale
                } else { throw failure("Invalid generated glyph string") }
            }
            guard position.isFinite else { return nil }
            return (result, position)
        }
    }
}

extension PDFLogicalText.ContentToken {
    fileprivate var number: Double? {
        guard case .word(let source) = kind, let value = Double(source), value.isFinite else { return nil }
        return value
    }
}
