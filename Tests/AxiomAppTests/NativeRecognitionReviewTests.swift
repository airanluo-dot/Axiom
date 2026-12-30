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
