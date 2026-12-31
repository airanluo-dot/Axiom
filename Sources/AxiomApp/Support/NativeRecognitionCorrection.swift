import Foundation
import AxiomRecognition

/// The source of the most recent draft replacement. Highlighting an area
/// alone must never mark its proposal as used.
enum NativeRecognitionProposal: Codable, Equatable, Sendable {
    case wholeResult
    case line(index: Int)
    case alternative(line: Int, index: Int)
    case layoutCandidate(id: String)
    case strokeGroup(id: String)

    func text(in result: RecognitionResult) -> String? {
        switch self {
        case .wholeResult:
            let text = NativeRecognitionReview.initialExpression(result)
            return text.isEmpty ? nil : text
        case .line(let index):
            guard NativeRecognitionReview.canAdoptWholeResult(result),
                  result.lines.indices.contains(index) else { return nil }
            return result.lines[index].text
        case .alternative(let line, let index):
            guard NativeRecognitionReview.canAdoptWholeResult(result),
                  result.lines.indices.contains(line), result.lines[line].alternatives.indices.contains(index) else { return nil }
            return result.lines[line].alternatives[index]
        case .layoutCandidate(let id):
            guard let candidate = result.layoutCandidates?.first(where: { $0.id == id }) else { return nil }
            if candidate.source == "coreml-formula-drawing" {
                guard let supplement = result.handwritingFormula, supplement.status == .candidate,
                      supplement.candidateIDs.contains(id), supplement.source == candidate.source,
                      supplement.engineVersion == candidate.engineVersion,
                      let formula = supplement.formula, let raster = supplement.rasterization,
                      formula.rawLaTeX == candidate.expression, formula.rawLaTeX == candidate.latex,
                      candidate.formulaEvidence?.formula == formula,
                      candidate.formulaEvidence?.raster == raster else { return nil }
            }
            // Preserve the selected raw source. Normalization is deferred to
            // the adopting workspace, whose user functions may differ.
            return candidate.expression
        case .strokeGroup(let id):
            return result.strokeLayout?.groups.first { $0.id == id && $0.recognitionAttempted }?.text
        }
    }
}

/// Exported only when explicitly requested. The editable document receives
/// the corrected source, never the recognition payload or image bytes.
struct NativeRecognitionCorrection: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let recognition: RecognitionResult
    let proposal: NativeRecognitionProposal?
    let proposalText: String?
    let correctedSource: String
    let destination: NativeFormulaDestination

    init?(recognition: RecognitionResult, proposal: NativeRecognitionProposal?,
          correctedSource: String, destination: NativeFormulaDestination) {
        guard !correctedSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let original = proposal?.text(in: recognition)
        guard proposal == nil || original != nil else { return nil }
        self.schemaVersion = 1
        self.recognition = recognition
        self.proposal = proposal
        self.proposalText = original
        self.correctedSource = correctedSource
        self.destination = destination
    }
}
