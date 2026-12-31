import Foundation
import Testing
@testable import AxiomApp
@testable import AxiomRecognition

@Test func formulaReviewNeverSeedsIncompleteOrMultipleRegionOutput() {
    for complete in [false, true] {
        for multiple in [false, true] {
            let raw = multiple ? #"\frac{1}{2}\quad x^2"# : #"\frac{1}{2}"#
            let proposal = FormulaRecognitionResult(rawLaTeX: raw, tokenIDs: [], rawTokenStrings: [],
                rawUTF8Valid: true, unexpectedSpecialTokenIDs: [],
                termination: complete ? .endToken : .maximumSteps, isComplete: complete,
                requiresRegionSelection: multiple, regionSelectionReasons: multiple ? ["test-region-separator"] : [],
                modelName: "review-state-test", modelRevision: "review-state-test", modelLockSHA256: "review-state-test",
                computeUnits: "review-state-test", imageSHA256: "review-state-test", preprocessing: nil,
                elapsedMilliseconds: 0, modelLoadMilliseconds: 0, withinTimeBudget: true,
                preprocessingMilliseconds: nil, encoderMilliseconds: nil,
                encoderCallAttempted: false, encoderCallCompleted: false, decoderCallsAttempted: 0,
                decoderStepMilliseconds: [], repetitionPeriod: nil, nativeFailure: nil)
            let result = RecognitionResult(text: raw, lines: [.init(text: raw)], source: "coreml-formula-image",
                engineVersion: "review-state-test", languageHints: [], requiresCorrection: true, formula: proposal)
            #expect(NativeRecognitionReview.canAdoptWholeResult(result) == (complete && !multiple))
            #expect(NativeRecognitionReview.initialExpression(result) == (complete && !multiple ? raw : ""))
            #expect(result.text == raw && result.formula?.rawLaTeX == raw && result.requiresCorrection)
            #expect(!NativeRecognitionReview.formulaNotice(proposal).isEmpty)
        }
    }
}

@Test func formulaReviewPreservesExistingTextAndStrokeCandidates() {
    for source in ["vision-image", "pencilkit-strokes"] {
        let result = RecognitionResult(text: "x + 1", lines: [.init(text: "x + 1")], source: source,
            engineVersion: "review-state-test", languageHints: ["en-US"], requiresCorrection: true)
        #expect(NativeRecognitionReview.canAdoptWholeResult(result))
        #expect(NativeRecognitionReview.initialExpression(result) == result.text)
        #expect(result.formula == nil && result.requiresCorrection)
    }
}

@Test func selectionRejectsDetachedCandidateAndKeepsTheSameArchivedInkOnCorrection() async throws {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/StrokeFormula")
    func read(_ name: String) throws -> RecognitionResult {
        let url = folder.appendingPathComponent("handwriting-fraction." + name + ".json")
        return try JSONDecoder().decode(RecognitionResult.self, from: Data(contentsOf: url))
    }
    let primary = try read("result"), proposal = try read("formula-result")
    let drawing = try #require(primary.sourceDrawing)
    let result = try await HandwritingFormulaRecovery.supplement(primary, drawing: drawing) { _ in proposal }
    let candidate = try #require(result.layoutCandidates?.first)
    let selection = NativeRecognitionProposal.layoutCandidate(id: candidate.id)
    #expect(selection.text(in: result) == proposal.formula?.rawLaTeX)
    #expect(NativeRecognitionReview.initialExpression(result) == primary.text)
    let correction = try #require(NativeRecognitionCorrection(recognition: result, proposal: selection,
        correctedSource: "2/4", destination: .expression))
    let reopened = try JSONDecoder().decode(NativeRecognitionCorrection.self, from: JSONEncoder().encode(correction))
    #expect(reopened.proposalText == proposal.text && reopened.correctedSource == "2/4")
    #expect(reopened.recognition.sourceDrawing == drawing && reopened.recognition.text == primary.text)
    #expect(reopened.recognition.strokeLayout == primary.strokeLayout)

    var altered = result
    altered.layoutCandidates?[0].source = nil
    #expect(selection.text(in: altered) == nil)
    altered = result
    altered.handwritingFormula?.rasterization?.pngSHA256 = "mismatch"
    #expect(selection.text(in: altered) == nil)
    altered = result
    altered.layoutCandidates?[0].expression = "9/10"
    #expect(selection.text(in: altered) == nil)
    altered = result
    altered.sourceDrawing?.strokes[0].id = UUID()
    #expect(selection.text(in: altered) == nil)
    altered = result
    altered.handwritingFormula?.status = .reviewRequired
    #expect(selection.text(in: altered) == nil)
    #expect(NativeRecognitionCorrection(recognition: altered, proposal: selection,
        correctedSource: "2/4", destination: .expression) == nil)
}
