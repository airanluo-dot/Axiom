import Foundation

/// The independent model observation and its input. These are not transcripts
/// or character rectangles returned by PKStrokeRecognizer.
public struct StrokeFormulaEvidence: Codable, Equatable, Sendable {
    public let formula: FormulaRecognitionResult
    public let raster: FormulaDrawingRasterization
}

/// Keep PencilKit's observations verbatim. A drawing that looks like two rows
/// of ink separated by a rule may warrant a second, *whole-drawing* observation.
/// Geometry alone never assigns a glyph, value, or mathematical expression.
enum StrokeFormulaProposal {
    static func hasUnresolvedStack(_ result: RecognitionResult) -> Bool {
        guard result.source == "pencilkit-strokes", let drawing = result.sourceDrawing,
              let layout = result.strokeLayout, layout.groups.count >= 3,
              layout.groups.allSatisfy(\.recognitionAttempted),
              let source = result.layoutSource, source.recognitionLevel == "stroke-subsets",
              source.coordinateFrame == layout.coordinateFrame,
              result.layoutCandidates?.contains(where: { $0.kind == "fraction" }) != true,
              source.tokens.count < layout.groups.count else { return false }
        let groups = layout.groups
        let ids = groups.flatMap(\.strokeIDs)
        guard ids.count == drawing.strokes.count, Set(ids) == Set(drawing.strokes.map(\.id)) else { return false }
        for group in groups {
            let bar = group.bounds
            guard group.strokeIDs.count == 1, bar.width >= 4 * bar.height else { continue }
            // Only consider a single stacked region. A marginal annotation or
            // neighboring formula must not be silently included with the fraction.
            var above = false, below = false, isolated = true
            for other in groups where other.id != group.id {
                let box = other.bounds
                let middle = box.x + box.width / 2
                guard middle >= bar.x && middle <= bar.x + bar.width else { isolated = false; break }
                if box.y + box.height <= bar.y { above = true }
                else if box.y >= bar.y + bar.height { below = true }
                else { isolated = false; break }
            }
            if above && below && isolated { return true }
        }
        return false
    }

    /// Check the extent of the two groups as additional layout evidence.
    /// The shared math parser handles their mathematical contents.
    static func isSingleFraction(_ latex: String) -> Bool {
        guard latex.utf8.count <= 16_384 else { return false }
        var input = latex[...]
        func spaces() {
            while input.first?.isWhitespace == true { input.removeFirst() }
        }
        func argument() -> Bool {
            spaces()
            guard input.first == "{" else { return false }
            input.removeFirst()
            var depth = 1, hasContent = false
            while let c = input.popFirst() {
                switch c {
                case "\\":
                    guard input.popFirst() != nil else { return false }
                    hasContent = true
                case "{": depth += 1
                case "}":
                    depth -= 1
                    if depth == 0 { return hasContent }
                default:
                    if !c.isWhitespace { hasContent = true }
                }
            }
            return false
        }
        spaces()
        guard let name = ["\\frac", "\\tfrac", "\\dfrac"].first(where: { input.hasPrefix($0) }) else { return false }
        input.removeFirst(name.count)
        guard argument(), argument() else { return false }
        spaces()
        return input.isEmpty
    }
}
