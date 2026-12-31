import Foundation
import AxiomMath

public enum HandwritingFormulaStatus: String, Codable, Equatable, Sendable {
    case candidate
    case reviewRequired = "review-required"
    case failed
}

/// Actual supplementary model evidence, separate from PencilKit's transcript
/// and stroke-subset queries. An unavailable model or unparseable proposal is
/// still a correctable recognition result, never a fabricated transcription.
public struct HandwritingFormulaSupplement: Codable, Equatable, Sendable {
    public var source: String
    public var engineVersion: String
    public var trigger: String
    public var status: HandwritingFormulaStatus
    public var formula: FormulaRecognitionResult?
    public var rasterization: FormulaDrawingRasterization?
    public var candidateIDs: [String]
    public var failure: RecognitionFailure?
    /// The shared parser's actual error, not an operating-system OCR failure.
    public var parsingError: String?
    public var notes: [String]
}

/// The inference closure is internal: production supplies only the existing
/// native drawing/formula implementation. Portable tests may replay archived
/// native output to check composition, but cannot establish model accuracy.
enum HandwritingFormulaRecovery {
    static func supplement(_ primary: RecognitionResult, drawing: StrokeDrawing,
        recognize: @Sendable (StrokeDrawing) async throws -> RecognitionResult) async throws -> RecognitionResult {
        try Task.checkCancellation()
        guard primary.source == "pencilkit-strokes", primary.handwritingFormula == nil,
              try !hasUsableMathematics(primary) else { return primary }
        RecognitionTrace.emit("strokes.formula-supplement", "begin",
            details: ["reason": "no-usable-pencilkit-math-candidate"])
        var result = primary
        let proposal: RecognitionResult
        do {
            proposal = try await recognize(drawing)
            try Task.checkCancellation()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            let failure: RecognitionFailure
            if case RecognitionError.nativeFailure(let native) = error { failure = native }
            else {
                failure = RecognitionFailure(stage: "strokes.formula-supplement",
                    engineVersion: "AxiomRecognitionEngine.recognizeFormulaDrawing", error: error)
            }
            result.handwritingFormula = HandwritingFormulaSupplement(source: "coreml-formula-drawing",
                engineVersion: failure.engineVersion, trigger: "no-usable-pencilkit-math-candidate",
                status: .failed, formula: nil, rasterization: nil, candidateIDs: [], failure: failure,
                parsingError: nil, notes: ["The supplementary drawing formula request failed before returning model output. No transcript or candidate was invented."])
            result.notes.append("The optional local mathematical handwriting proposal was unavailable. The actual failure is retained in handwritingFormula.failure; original PencilKit text and pen samples remain available for manual correction.")
            RecognitionTrace.emit("strokes.formula-supplement", "end", details: ["status": "failed", "stage": failure.stage])
            return result
        }
        var supplement = HandwritingFormulaSupplement(source: proposal.source,
            engineVersion: proposal.engineVersion, trigger: "no-usable-pencilkit-math-candidate",
            status: .reviewRequired, formula: proposal.formula, rasterization: proposal.formulaDrawing,
            candidateIDs: [], failure: proposal.formula?.nativeFailure, parsingError: nil, notes: proposal.notes)
        defer {
            RecognitionTrace.emit("strokes.formula-supplement", "end",
                details: ["status": supplement.status.rawValue, "candidates": String(supplement.candidateIDs.count)])
        }
        result.notes.append("PencilKit supplied no usable mathematical candidate. handwritingFormula retains a separate local Core ML proposal from the original pen samples; this does not change the PencilKit transcript or its nil stroke-group results. Every mathematical candidate requires explicit review and correction.")

        // Keep all raw model output, including incomplete, invalid, separated
        // or unsupported LaTeX. Only a complete single-region parse becomes a
        // selectable mathematical candidate, and nothing is evaluated here.
        guard proposal.source == "coreml-formula-drawing", proposal.sourceDrawing == drawing,
              primary.sourceDrawing == drawing, let formula = proposal.formula,
              let raster = proposal.formulaDrawing,
              raster.strokeIDs == drawing.strokes.map(\.id), raster.strokeCount == drawing.strokes.count,
              raster.pointCount == drawing.strokes.reduce(0, { $0 + $1.points.count }),
              !raster.pngSHA256.isEmpty, raster.pngSHA256 == formula.imageSHA256,
              proposal.imageByteCount == raster.pngByteCount, proposal.text == formula.rawLaTeX,
              let frame = primary.layoutSource?.coordinateFrame, valid(frame), valid(raster.drawingBounds) else {
            supplement.notes.append("The formula proposal did not retain a matching original drawing, raster image, or layout coordinate frame. Its raw evidence remains available, but no candidate was added.")
            result.handwritingFormula = supplement
            return result
        }
        let evidence = StrokeFormulaEvidence(formula: formula, raster: raster)
        guard formula.encoderCallAttempted, formula.encoderCallCompleted, !formula.tokenIDs.isEmpty,
              formula.tokenIDs.count == formula.decoderCallsAttempted,
              formula.tokenIDs.count == formula.rawTokenStrings.count,
              formula.regionSelectionReasons.isEmpty, formula.isComplete, formula.termination == .endToken, formula.rawUTF8Valid,
              formula.unexpectedSpecialTokenIDs.isEmpty, formula.withinTimeBudget,
              formula.nativeFailure == nil, !formula.requiresRegionSelection,
              FormulaImageReviewPolicy.regionSelectionReasons(in: formula.rawLaTeX).isEmpty else {
            result.unadoptedStrokeFormula = evidence
            supplement.notes.append("The model proposal requires review of completion, token validity, region selection or its recorded native error. No mathematical candidate was added from this output.")
            result.handwritingFormula = supplement
            return result
        }
        let expression: MathExpression
        do {
            expression = try MathParser().parse(formula.rawLaTeX)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            result.unadoptedStrokeFormula = evidence
            supplement.parsingError = String(reflecting: error)
            supplement.notes.append("The shared mathematical parser rejected the raw LaTeX: " + error.localizedDescription)
            result.handwritingFormula = supplement
            return result
        }
        let ink = raster.drawingBounds
        let bounds = RecognitionBounds(x: (ink.x - frame.x) / frame.width,
            y: 1 - (ink.y + ink.height - frame.y) / frame.height,
            width: ink.width / frame.width, height: ink.height / frame.height,
            unit: "normalized", origin: "bottomLeft")
        var candidate = RecognitionLayoutCandidate(id: "formula-drawing-" + formula.imageSHA256,
            kind: kind(of: expression), expression: formula.rawLaTeX, latex: formula.rawLaTeX,
            bounds: bounds, sourceTokenIDs: [], sourceObservationIndices: [],
            evidence: ["The original pen samples were natively rasterized; the recorded PNG was read by the verified local Core ML mathematical model.",
                "The shared mathematical parser checks the complete raw LaTeX and supplies a structural hint, without evaluation. The selectable expression keeps the raw source for the adopting workspace's function context.",
                "This whole-drawing candidate refers to the original stroke IDs and native ink bounds in layoutSource.coordinateFrame. It does not claim PencilKit character rectangles or text."],
            limitations: ["Core ML output is an unverified mathematical proposal. Parsing cannot establish that it matches the pen samples.",
                "The whole drawing is highlighted; per-character locations and confidence are not supplied by this model.",
                "Review and correct the candidate before insertion or calculation. PencilKit's original text and unsuccessful subgroup queries remain unchanged."],
            sourceStrokeIDs: drawing.strokes.map(\.id), source: proposal.source,
            engineVersion: proposal.engineVersion, heuristicVersion: "coreml-formula-ast-1")
        // Keep the self-contained candidate contract for clients extracting a
        // single candidate. Both views refer to this one original observation.
        candidate.formulaEvidence = evidence
        if candidate.kind == "fraction", StrokeFormulaProposal.hasUnresolvedStack(primary),
           StrokeFormulaProposal.isSingleFraction(formula.rawLaTeX) {
            candidate.evidence.append("The measured pen groups also form upper and lower regions separated by one horizontal stroke.")
        }
        result.layoutCandidates = (primary.layoutCandidates ?? []) + [candidate]
        result.requiresCorrection = true
        supplement.status = .candidate
        supplement.candidateIDs = [candidate.id]
        result.handwritingFormula = supplement
        return result
    }

    private static func hasUsableMathematics(_ result: RecognitionResult) throws -> Bool {
        // Existing usable native text or layout candidates take priority. Do
        // not replace one with a model guess or rerun a completed supplement.
        for source in [result.text] + (result.layoutCandidates ?? []).map(\.expression) {
            guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            do { _ = try MathParser().parse(source); return true }
            catch is CancellationError { throw CancellationError() }
            catch { try Task.checkCancellation() }
        }
        return false
    }

    private static func valid(_ bounds: RecognitionBounds) -> Bool {
        bounds.unit == "points" && bounds.origin == "topLeft" && bounds.width > 0 && bounds.height > 0 &&
            [bounds.x, bounds.y, bounds.width, bounds.height].allSatisfy(\.isFinite)
    }

    private static func kind(of expression: MathExpression) -> String {
        switch expression {
        case .binary("/", _, _): return "fraction"
        case .binary("^", _, _): return "superscript"
        case .call("sqrt", _), .call("root", _): return "radical"
        case .call("matrix", _): return "matrix"
        case .piecewise: return "piecewise"
        default: return "formula"
        }
    }
}
