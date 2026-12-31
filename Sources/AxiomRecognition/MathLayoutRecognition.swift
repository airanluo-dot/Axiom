import Foundation

/// A rectangle linked to an exact range of the recognizer's own text. Image
/// tokens use native character rectangles. Stroke tokens use the actual union
/// of a queried stroke group's rendered ink and retain its identifiers.
/// The range uses UTF-16 code units in `observations[observationIndex].text`.
public struct RecognitionLayoutToken: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var text: String
    public var observationIndex: Int
    public var rangeLocation: Int
    public var rangeLength: Int
    public var bounds: RecognitionBounds
    public var sourceStrokeIDs: [UUID]?
    public init(id: String, text: String, observationIndex: Int, rangeLocation: Int, rangeLength: Int, bounds: RecognitionBounds, sourceStrokeIDs: [UUID]? = nil) {
        self.id = id; self.text = text; self.observationIndex = observationIndex
        self.rangeLocation = rangeLocation; self.rangeLength = rangeLength; self.bounds = bounds
        self.sourceStrokeIDs = sourceStrokeIDs
    }
}

/// Auxiliary image or stroke-subset evidence is retained separately from the
/// primary text. Its tokens never silently replace that primary transcript.
public struct RecognitionLayoutSource: Codable, Equatable, Sendable {
    public var engineVersion: String
    public var recognitionLevel: String
    public var observations: [RecognitionLine]
    public var tokens: [RecognitionLayoutToken]
    public var notes: [String]
    public var coordinateFrame: RecognitionBounds?
    public var sourceStrokeIDs: [UUID]?
    public init(engineVersion: String, recognitionLevel: String, observations: [RecognitionLine], tokens: [RecognitionLayoutToken], notes: [String] = [], coordinateFrame: RecognitionBounds? = nil, sourceStrokeIDs: [UUID]? = nil) {
        self.engineVersion = engineVersion; self.recognitionLevel = recognitionLevel
        self.observations = observations; self.tokens = tokens; self.notes = notes
        self.coordinateFrame = coordinateFrame; self.sourceStrokeIDs = sourceStrokeIDs
    }
}

/// A reviewable hypothesis about a region of an image or drawing, not a verified
/// transcription. No numerical confidence is invented for geometric rules.
public struct RecognitionLayoutCandidate: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: String
    public var expression: String
    public var latex: String
    public var bounds: RecognitionBounds
    public var sourceTokenIDs: [String]
    public var sourceObservationIndices: [Int]
    public var sourceStrokeIDs: [UUID]?
    public var evidence: [String]
    public var limitations: [String]
    public var requiresCorrection: Bool
    public var heuristicVersion: String
    /// Present only for a separate, whole-drawing Core ML observation.
    /// Such a candidate does not claim any PencilKit transcript ranges.
    public var formulaEvidence: StrokeFormulaEvidence?
    /// Nil for legacy geometric candidates. A supplementary formula candidate
    /// explicitly identifies the model path instead of claiming PencilKit text.
    public var source: String?
    public var engineVersion: String?
    public init(id: String, kind: String, expression: String, latex: String, bounds: RecognitionBounds,
                sourceTokenIDs: [String], sourceObservationIndices: [Int], evidence: [String], limitations: [String], sourceStrokeIDs: [UUID]? = nil,
                source: String? = nil, engineVersion: String? = nil, heuristicVersion: String = "geometry-2") {
        self.id = id; self.kind = kind; self.expression = expression; self.latex = latex; self.bounds = bounds
        self.sourceTokenIDs = sourceTokenIDs; self.sourceObservationIndices = sourceObservationIndices
        self.sourceStrokeIDs = sourceStrokeIDs
        self.evidence = evidence; self.limitations = limitations; requiresCorrection = true
        self.heuristicVersion = heuristicVersion; self.source = source; self.engineVersion = engineVersion
    }
}

/// Deterministic, conservative layout proposals from observed glyph geometry.
/// Only explicit bars, roots and brackets can supply those structures. Missing
/// strokes are not invented. Candidates may cover only part of a larger formula.
public enum MathLayoutRecognition {
    public static func candidates(from source: RecognitionLayoutSource) throws -> [RecognitionLayoutCandidate] {
        try Task.checkCancellation()
        guard source.tokens.count <= 2_048 else { throw RecognitionError.resourceLimit("Layout proposals are limited to 2048 observed glyphs") }
        guard Set(source.tokens.map(\.id)).count == source.tokens.count else { throw RecognitionError.invalidLayout("Layout token identifiers must be unique") }
        let strokeInventory = source.sourceStrokeIDs.map { Set($0) }
        if let frame = source.coordinateFrame {
            guard frame.unit == "points", frame.origin == "topLeft", frame.width > 0, frame.height > 0,
                  [frame.x, frame.y, frame.width, frame.height].allSatisfy(\.isFinite), strokeInventory != nil else {
                throw RecognitionError.invalidLayout("A stroke layout coordinate frame needs its real stroke inventory and finite drawing-point bounds")
            }
        }
        for token in source.tokens {
            if let ids = token.sourceStrokeIDs {
                guard !ids.isEmpty, Set(ids).count == ids.count, let strokeInventory,
                      Set(ids).isSubset(of: strokeInventory), source.coordinateFrame != nil else {
                    throw RecognitionError.invalidLayout("A stroke layout token refers to missing or duplicate input strokes")
                }
            }
            guard source.observations.indices.contains(token.observationIndex) else { throw RecognitionError.invalidLayout("A layout token refers to a missing text observation") }
            let originalText = source.observations[token.observationIndex].text
            let original = originalText as NSString
            guard token.rangeLocation >= 0, token.rangeLength > 0,
                  token.rangeLocation <= original.length, token.rangeLength <= original.length - token.rangeLocation,
                  let range = Range(NSRange(location: token.rangeLocation, length: token.rangeLength), in: originalText),
                  String(originalText[range]) == token.text else {
                throw RecognitionError.invalidLayout("A layout token must retain an exact UTF-16 range in the recognizer's text")
            }
            let b = token.bounds
            guard b.unit == "normalized", b.origin == "bottomLeft", [b.x, b.y, b.width, b.height].allSatisfy(\.isFinite),
                  b.width > 0, b.height > 0, b.x >= -1, b.y >= -1, b.x + b.width <= 2, b.y + b.height <= 2 else {
                throw RecognitionError.invalidLayout("Layout rectangles must be finite normalized bottom-left image coordinates")
            }
        }
        let tokens = source.tokens.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !tokens.isEmpty else { return [] }
        var proposer = LayoutProposer(tokens: tokens)
        return try proposer.run()
    }
}

private struct LayoutProposer {
    let tokens: [RecognitionLayoutToken]
    var results: [RecognitionLayoutCandidate] = []
    var seen: Set<String> = []
    private var height: Double { median(tokens.filter { !$0.isRule && !["[", "]", "(", ")", "⎡", "⎣", "⎢", "⎤", "⎦", "⎥", "√"].contains($0.text) }.map { $0.bounds.height }) }

    mutating func run() throws -> [RecognitionLayoutCandidate] {
        try fractions()
        try scripts()
        try radicals()
        try matrices()
        try piecewise()
        return results
    }

    private mutating func add(kind: String, expression: String, latex: String, using items: [RecognitionLayoutToken], evidence: [String], limitations: [String] = []) {
        guard results.count < 32, !items.isEmpty, expression.utf8.count <= 16_384 else { return }
        let unique = Dictionary(grouping: items, by: \.id).compactMap { $0.value.first }.sorted(by: ordered)
        let key = kind + "|" + expression + "|" + unique.map(\.id).sorted().joined(separator: ";")
        guard seen.insert(key).inserted else { return }
        let minX = unique.map(\.minX).min()!, maxX = unique.map(\.maxX).max()!
        let minY = unique.map(\.minY).min()!, maxY = unique.map(\.maxY).max()!
        let strokeIDs = Array(Set(unique.flatMap { $0.sourceStrokeIDs ?? [] })).sorted { $0.uuidString < $1.uuidString }
        results.append(RecognitionLayoutCandidate(id: "layout-\(results.count + 1)", kind: kind, expression: expression, latex: latex,
            bounds: RecognitionBounds(x: minX, y: minY, width: maxX - minX, height: maxY - minY, unit: "normalized", origin: "bottomLeft"),
            sourceTokenIDs: unique.map(\.id), sourceObservationIndices: Array(Set(unique.map(\.observationIndex))).sorted(),
            evidence: evidence, limitations: ["This is a geometric hypothesis for the highlighted region, not a verified transcription.",
                "Recognition errors and approximate glyph or stroke-group boundaries can change the mathematical meaning."] + limitations,
            sourceStrokeIDs: strokeIDs.isEmpty ? nil : strokeIDs))
    }

    private mutating func fractions() throws {
        let reference = height
        for bar in tokens where bar.isRule && bar.bounds.width >= reference * 0.8 {
            try Task.checkCancellation()
            let aligned = tokens.filter { $0.id != bar.id && !$0.isRule && $0.midX >= bar.minX - reference * 0.12 && $0.midX <= bar.maxX + reference * 0.12 }
            let above = aligned.filter { $0.minY >= bar.midY + reference * 0.03 && $0.minY - bar.midY <= reference * 2.2 }
            let below = aligned.filter { $0.maxY <= bar.midY - reference * 0.03 && bar.midY - $0.maxY <= reference * 2.2 }
            guard let top = rows(above).min(by: { $0.minY < $1.minY }),
                  let bottom = rows(below).max(by: { $0.maxY < $1.maxY }), !top.items.isEmpty, !bottom.items.isEmpty else { continue }
            let numerator = linear(top.items), denominator = linear(bottom.items)
            guard !numerator.isEmpty, !denominator.isEmpty else { continue }
            add(kind: "fraction", expression: "(\(numerator))/(\(denominator))", latex: "\\frac{\(numerator)}{\(denominator)}",
                using: top.items + [bar] + bottom.items,
                evidence: ["An explicit horizontal-rule character was recognized.", "A text row lies above the rule and another below it within its horizontal extent."],
                limitations: ["An observed minus sign can resemble a fraction bar; verify both the bar and the selected numerator and denominator."])
        }
    }

    private mutating func scripts() throws {
        for base in tokens where base.isIdentifierPart {
            try Task.checkCancellation()
            let nearby = tokens.filter { item in
                item.id != base.id && item.bounds.height <= base.bounds.height * 0.82 && item.bounds.height >= base.bounds.height * 0.28 &&
                item.minX >= base.maxX - base.bounds.height * 0.12 && item.minX <= base.maxX + base.bounds.height * 0.65
            }
            let baseItems = identifierEnding(at: base)
            let baseText = linear(baseItems)
            for upper in [true, false] {
                let possible = nearby.filter { upper ? $0.midY >= base.midY + base.bounds.height * 0.27 && $0.minY <= base.maxY + base.bounds.height * 0.5 :
                    $0.midY <= base.midY - base.bounds.height * 0.27 && $0.maxY >= base.minY - base.bounds.height * 0.5 }
                guard let first = possible.min(by: { $0.minX < $1.minX }) else { continue }
                guard !tokens.contains(where: { $0.id != base.id && $0.id != first.id && $0.bounds.height >= base.bounds.height * 0.8 &&
                    abs($0.midY - base.midY) <= base.bounds.height * 0.2 && $0.minX >= base.maxX - base.bounds.height * 0.06 &&
                    $0.maxX <= first.minX + base.bounds.height * 0.04 }) else { continue }
                let tail = scriptRun(startingAt: first, base: base, upper: upper)
                let script = linear(tail)
                guard !script.isEmpty else { continue }
                if upper {
                    add(kind: "superscript", expression: "(\(baseText))^(\(script))", latex: "{\(baseText)}^{\(script)}", using: baseItems + tail,
                        evidence: ["Smaller recognized glyphs lie above and immediately to the right of a baseline token."],
                        limitations: ["A superscript can also be a footnote or a label. Function powers and longer base expressions require manual review."])
                } else if isIdentifier(baseText), script.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) {
                    add(kind: "subscript", expression: "\(baseText)_{\(script)}", latex: "\(baseText)_{\(script)}", using: baseItems + tail,
                        evidence: ["Smaller recognized glyphs lie below and immediately to the right of an identifier."],
                        limitations: ["This proposal names a subscripted variable. Dynamic list indexing uses L[index] and must be selected explicitly."])
                }
            }
        }
    }

    private mutating func radicals() throws {
        for root in tokens where root.text == "√" {
            try Task.checkCancellation()
            let aligned = tokens.filter { $0.id != root.id && $0.minX >= root.maxX - root.bounds.height * 0.15 &&
                abs($0.midY - root.midY) <= max(root.bounds.height, $0.bounds.height) * 0.45 }
            let ordered = aligned.sorted(by: horizontal)
            guard let first = ordered.first, first.minX - root.maxX <= root.bounds.height * 0.8 else { continue }
            var run = [first]
            for item in ordered.dropFirst() {
                guard let previous = run.last, item.minX - previous.maxX <= max(previous.bounds.height, item.bounds.height) * 0.65 else { break }
                if ["=", "<", ">", "≤", "≥"].contains(item.text) { break }
                run.append(item)
            }
            let single = run.prefix { !["+", "−", "-", "=", ",", ";"].contains($0.text) }
            let choices: [[RecognitionLayoutToken]] = single.isEmpty ? [run] : [Array(single), run]
            for choice in choices {
                let radicand = linear(choice)
                guard !radicand.isEmpty else { continue }
                add(kind: "radical", expression: "sqrt(\(radicand))", latex: "\\sqrt{\(radicand)}", using: [root] + choice,
                    evidence: ["A square-root glyph was recognized, followed by a nearby aligned text run."],
                    limitations: ["Recognized glyph or stroke-group rectangles do not establish the radical overbar's endpoint. Alternative radicand extents are hypotheses; verify which terms lie under the bar."])
            }
        }
    }

    private mutating func matrices() throws {
        let reference = height
        for left in tokens where ["[", "(", "⎡", "⎣", "⎢"].contains(left.text) {
            try Task.checkCancellation()
            guard left.bounds.height >= reference * 1.45 else { continue }
            let candidates = tokens.filter { right in
                ["]", ")", "⎤", "⎦", "⎥"].contains(right.text) && right.minX > left.maxX &&
                right.bounds.height >= reference * 1.45 && min(left.maxY, right.maxY) - max(left.minY, right.minY) >= min(left.bounds.height, right.bounds.height) * 0.65
            }.sorted(by: horizontal)
            for right in candidates.prefix(2) {
                let interior = tokens.filter { $0.id != left.id && $0.id != right.id && $0.midX > left.maxX && $0.midX < right.minX &&
                    $0.midY >= max(left.minY, right.minY) - reference * 0.2 && $0.midY <= min(left.maxY, right.maxY) + reference * 0.2 }
                let grouped = rows(interior)
                guard (2...16).contains(grouped.count) else { continue }
                let cells = grouped.map { row in splitCells(row.items, scale: reference) }
                guard let count = cells.first?.count, (1...16).contains(count), cells.allSatisfy({ $0.count == count }) else { continue }
                let centers = cells[0].map { ($0.first!.minX + $0.last!.maxX) / 2 }
                guard cells.dropFirst().allSatisfy({ row in zip(row, centers).allSatisfy { cell, center in
                    abs((cell.first!.minX + cell.last!.maxX) / 2 - center) <= reference * 0.7
                } }) else { continue }
                let entries = cells.map { $0.map(linear) }
                let expression = "matrix([" + entries.map { "[" + $0.joined(separator: ",") + "]" }.joined(separator: ",") + "])"
                let latex = "\\begin{bmatrix}" + entries.map { $0.joined(separator: " & ") }.joined(separator: " \\\\ ") + "\\end{bmatrix}"
                add(kind: "matrix", expression: expression, latex: latex, using: [left, right] + interior,
                    evidence: ["Tall recognized brackets enclose at least two text rows.", "Rows contain equally sized cell groups with aligned column centers."],
                    limitations: ["Column boundaries are inferred from whitespace. Multi-term entries, determinants, cases, and split bracket strokes may need manual correction."])
                break
            }
        }
    }

    private mutating func piecewise() throws {
        let reference = height
        for brace in tokens where ["{", "⎧", "⎨", "⎩"].contains(brace.text) && brace.bounds.height >= reference * 1.45 {
            try Task.checkCancellation()
            let interior = tokens.filter { $0.id != brace.id && $0.minX >= brace.maxX - reference * 0.1 &&
                $0.midY >= brace.minY - reference * 0.2 && $0.midY <= brace.maxY + reference * 0.2 }
            let grouped = rows(interior)
            guard (2...16).contains(grouped.count) else { continue }
            var branches: [String] = [], latexRows: [String] = [], valid = true
            for (index, row) in grouped.enumerated() {
                let cells = splitCells(row.items, scale: reference)
                guard cells.count == 2 else { valid = false; break }
                let value = linear(cells[0]), condition = linear(cells[1])
                guard !value.isEmpty, !condition.isEmpty else { valid = false; break }
                let fallback = ["otherwise", "else", "其他", "其它"].contains(condition.lowercased())
                if fallback {
                    guard index == grouped.count - 1 else { valid = false; break }
                    branches.append(value)
                } else {
                    // A condition must actually contain a recognized comparison;
                    // a second column of arbitrary values is not promoted to one.
                    guard condition.contains(where: { "<>=≤≥≠".contains($0) }) else { valid = false; break }
                    branches.append("\(condition):\(value)")
                }
                latexRows.append("\(value) & \(condition)")
            }
            guard valid, branches.count == grouped.count else { continue }
            add(kind: "piecewise", expression: "{" + branches.joined(separator: ",") + "}",
                latex: "\\begin{cases}" + latexRows.joined(separator: " \\\\ ") + "\\end{cases}", using: [brace] + interior,
                evidence: ["A tall left brace was recognized beside multiple rows.", "Each row has a value column and an explicitly recognized comparison or final otherwise label."],
                limitations: ["Whitespace determines the two columns; verify every comparison, row order and endpoint.",
                    "Overlapping conditions and missing branches are not repaired or filled automatically."])
        }
    }

    private func identifierEnding(at base: RecognitionLayoutToken) -> [RecognitionLayoutToken] {
        var run = [base]
        let left = tokens.filter { $0.id != base.id && $0.isIdentifierPart && $0.maxX <= base.minX + base.bounds.height * 0.06 &&
            abs($0.midY - base.midY) <= base.bounds.height * 0.18 && $0.bounds.height >= base.bounds.height * 0.8 && $0.bounds.height <= base.bounds.height * 1.2 }.sorted { $0.maxX > $1.maxX }
        for item in left {
            guard let current = run.first, current.minX - item.maxX <= base.bounds.height * 0.25 else { break }
            run.insert(item, at: 0)
        }
        return run
    }

    private func scriptRun(startingAt first: RecognitionLayoutToken, base: RecognitionLayoutToken, upper: Bool) -> [RecognitionLayoutToken] {
        let available = tokens.filter { $0.id != base.id && $0.id != first.id && $0.minX >= first.maxX - first.bounds.height * 0.1 &&
            $0.bounds.height <= base.bounds.height * 0.82 && abs($0.midY - first.midY) <= max($0.bounds.height, first.bounds.height) * 0.35 &&
            (upper ? $0.midY > base.midY : $0.midY < base.midY) }.sorted(by: horizontal)
        var run = [first]
        for item in available {
            guard let previous = run.last, item.minX - previous.maxX <= max(first.bounds.height, item.bounds.height) * 0.55 else { break }
            if ["=", ";", ","].contains(item.text) { break }
            run.append(item)
        }
        return run
    }

    private func splitCells(_ items: [RecognitionLayoutToken], scale: Double) -> [[RecognitionLayoutToken]] {
        var result: [[RecognitionLayoutToken]] = []
        for item in items.sorted(by: horizontal) {
            if item.text == "," { if result.last?.isEmpty == false { result.append([]) }; continue }
            if let previous = result.last?.last, item.minX - previous.maxX <= scale * 0.55 { result[result.count - 1].append(item) }
            else if result.last?.isEmpty == true { result[result.count - 1].append(item) }
            else { result.append([item]) }
        }
        return result.filter { !$0.isEmpty }
    }
}

private struct LayoutRow {
    var items: [RecognitionLayoutToken]
    var midY: Double { median(items.map(\.midY)) }
    var height: Double { median(items.map { $0.bounds.height }) }
    var minY: Double { items.map(\.minY).min() ?? 0 }
    var maxY: Double { items.map(\.maxY).max() ?? 0 }
}

private func rows(_ tokens: [RecognitionLayoutToken]) -> [LayoutRow] {
    var result: [LayoutRow] = []
    for token in tokens.sorted(by: ordered) {
        if let index = result.indices.min(by: { abs(result[$0].midY - token.midY) < abs(result[$1].midY - token.midY) }),
           abs(result[index].midY - token.midY) <= max(result[index].height, token.bounds.height) * 0.38 {
            result[index].items.append(token)
        } else { result.append(LayoutRow(items: [token])) }
    }
    return result.sorted { $0.midY > $1.midY }
}

private func linear(_ tokens: [RecognitionLayoutToken]) -> String { tokens.sorted(by: horizontal).map(\.text).joined() }
private func median(_ values: [Double]) -> Double { let values = values.sorted(); return values.isEmpty ? 0.05 : values[values.count / 2] }
private func isIdentifier(_ value: String) -> Bool {
    guard let first = value.first, first.isLetter || first == "_" else { return false }
    return value.dropFirst().allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
}
private func horizontal(_ a: RecognitionLayoutToken, _ b: RecognitionLayoutToken) -> Bool {
    if a.minX != b.minX { return a.minX < b.minX }
    if a.observationIndex != b.observationIndex { return a.observationIndex < b.observationIndex }
    return a.rangeLocation < b.rangeLocation
}
private func ordered(_ a: RecognitionLayoutToken, _ b: RecognitionLayoutToken) -> Bool {
    if a.midY != b.midY { return a.midY > b.midY }
    return horizontal(a, b)
}
private extension RecognitionLayoutToken {
    var minX: Double { bounds.x }
    var maxX: Double { bounds.x + bounds.width }
    var minY: Double { bounds.y }
    var maxY: Double { bounds.y + bounds.height }
    var midX: Double { bounds.x + bounds.width / 2 }
    var midY: Double { bounds.y + bounds.height / 2 }
    var isRule: Bool { !text.isEmpty && text.allSatisfy { "−-—–_¯―".contains($0) } && bounds.width >= bounds.height * 1.8 }
    var isIdentifierPart: Bool { !text.isEmpty && text.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" } }
}
