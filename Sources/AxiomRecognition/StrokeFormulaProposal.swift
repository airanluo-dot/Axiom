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
    static func needsObservation(_ result: RecognitionResult) -> Bool {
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

    /// Check only the extent of the two groups. The shared parser and evaluator
    /// handle their mathematical contents after the user selects the candidate.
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

    static func addingObservation(_ observed: RecognitionResult, to primary: RecognitionResult) -> RecognitionResult {
        var result = primary
        guard needsObservation(primary), let drawing = primary.sourceDrawing, let layout = primary.strokeLayout,
              observed.source == "coreml-formula-drawing", observed.sourceDrawing == drawing,
              let formula = observed.formula, let raster = observed.formulaDrawing,
              observed.text == formula.rawLaTeX, observed.imageByteCount == raster.pngByteCount,
              raster.strokeIDs == drawing.strokes.map(\.id), raster.strokeCount == drawing.strokes.count,
              raster.pointCount == drawing.strokes.reduce(0, { $0 + $1.points.count }),
              !raster.pngSHA256.isEmpty, raster.pngSHA256 == formula.imageSHA256 else {
            result.notes.append("No additional layout candidate could be linked to the original pen samples and rendered image.")
            return result
        }
        let evidence = StrokeFormulaEvidence(formula: formula, raster: raster)
        guard formula.isComplete, formula.termination == .endToken, formula.rawUTF8Valid,
              formula.withinTimeBudget, formula.unexpectedSpecialTokenIDs.isEmpty, formula.nativeFailure == nil,
              formula.encoderCallCompleted, !formula.tokenIDs.isEmpty,
              formula.decoderCallsAttempted == formula.tokenIDs.count, formula.rawTokenStrings.count == formula.tokenIDs.count,
              !formula.requiresRegionSelection, formula.regionSelectionReasons.isEmpty,
              FormulaImageReviewPolicy.regionSelectionReasons(in: formula.rawLaTeX).isEmpty,
              isSingleFraction(formula.rawLaTeX) else {
            result.unadoptedStrokeFormula = evidence
            if let failure = formula.nativeFailure { result.nativeFailures = (result.nativeFailures ?? []) + [failure] }
            result.notes.append("The separate formula observation did not provide one complete fraction. Its raw output is retained for review.")
            return result
        }
        let frame = layout.coordinateFrame
        let boxes = layout.groups.map(\.bounds)
        guard frame.width > 0, frame.height > 0,
              let left = boxes.map(\.x).min(), let top = boxes.map(\.y).min(),
              let right = boxes.map({ $0.x + $0.width }).max(),
              let bottom = boxes.map({ $0.y + $0.height }).max() else { return result }
        let bounds = RecognitionBounds(x: (left - frame.x) / frame.width, y: 1 - (bottom - frame.y) / frame.height,
            width: (right - left) / frame.width, height: (bottom - top) / frame.height, unit: "normalized", origin: "bottomLeft")
        var candidate = RecognitionLayoutCandidate(id: "formula-drawing-" + raster.pngSHA256, kind: "fraction",
            expression: formula.rawLaTeX, latex: formula.rawLaTeX, bounds: bounds,
            sourceTokenIDs: [], sourceObservationIndices: [],
            evidence: ["The original strokes form two regions separated by a horizontal stroke.",
                       "The offline Core ML formula model returned this LaTeX for the whole rendered drawing."],
            limitations: ["Check the whole drawing against the proposal. The model supplies no per-stroke token alignment or confidence."],
            sourceStrokeIDs: raster.strokeIDs)
        candidate.formulaEvidence = evidence
        candidate.heuristicVersion = "coreml-formula-drawing-1"
        result.layoutCandidates = (primary.layoutCandidates ?? []) + [candidate]
        result.notes.append("A separate local formula observation supplied a review candidate. PencilKit's text and every subset response are unchanged.")
        return result
    }

    static func augment(_ primary: RecognitionResult, modelDirectory: URL?) async throws -> RecognitionResult {
        try Task.checkCancellation()
        guard needsObservation(primary), let drawing = primary.sourceDrawing else { return primary }
        RecognitionTrace.emit("strokes.formula-proposal", "begin")
        do {
            let observed = try await AxiomRecognitionEngine.recognizeFormulaDrawing(drawing, modelDirectory: modelDirectory)
            try Task.checkCancellation()
            let result = addingObservation(observed, to: primary)
            RecognitionTrace.emit("strokes.formula-proposal", "end",
                details: ["candidateAdded": String(result.layoutCandidates?.contains { $0.formulaEvidence != nil } == true)])
            return result
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw error }
            var result = primary
            let failure: RecognitionFailure
            if case RecognitionError.nativeFailure(let native) = error { failure = native }
            else { failure = RecognitionFailure(stage: "strokes.formula-proposal", engineVersion: "Core ML formula drawing", error: error) }
            RecognitionTrace.emit("strokes.formula-proposal", "failed", details: ["stage": failure.stage])
            result.nativeFailures = (result.nativeFailures ?? []) + [failure]
            result.notes.append("The optional local formula observation failed. Original PencilKit observations and pen samples are still available.")
            return result
        }
    }
}
