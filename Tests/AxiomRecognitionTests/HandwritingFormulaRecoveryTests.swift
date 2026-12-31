import Foundation
import Testing
import AxiomMath
@testable import AxiomRecognition

/// These are unmodified Build58 outputs, not new native inference. Product
/// calls never load the archive or receive a reference transcription. Tests
/// below exercise composition and rejection rules separately from the original
/// native fraction test, which still performs real PencilKit/Core ML work.
private func archivedHandwritingResults() throws -> (primary: RecognitionResult, proposal: RecognitionResult, drawing: StrokeDrawing) {
    let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Docs/ValidationCases/HandwritingFormulaBuild58", isDirectory: true)
    let primary = try JSONDecoder().decode(RecognitionResult.self,
        from: Data(contentsOf: directory.appendingPathComponent("PencilKitResult.json")))
    let proposal = try JSONDecoder().decode(RecognitionResult.self,
        from: Data(contentsOf: directory.appendingPathComponent("CoreMLDrawingResult.json")))
    return (primary, proposal, try #require(primary.sourceDrawing).validated())
}

@Test func archivedNativeFormulaSupplementKeepsPencilKitNilAndRealModelProvenance() async throws {
    let fixture = try archivedHandwritingResults()
    #expect(fixture.primary.text.isEmpty && fixture.primary.layoutCandidates == [])
    #expect(fixture.primary.handwritingFormula == nil)
    let result = try await HandwritingFormulaRecovery.supplement(fixture.primary, drawing: fixture.drawing) { drawing in
        #expect(drawing == fixture.drawing)
        return fixture.proposal
    }
    #expect(result.text == fixture.primary.text && result.lines == fixture.primary.lines)
    #expect(result.source == fixture.primary.source && result.engineVersion == fixture.primary.engineVersion)
    #expect(result.sourceDrawing == fixture.drawing && result.strokeLayout == fixture.primary.strokeLayout)
    #expect(result.layoutSource == fixture.primary.layoutSource && result.nativeFailures == fixture.primary.nativeFailures)
    #expect(result.formula == nil && result.formulaDrawing == nil)
    let supplement = try #require(result.handwritingFormula)
    #expect(supplement.formula == fixture.proposal.formula && supplement.rasterization == fixture.proposal.formulaDrawing)
    #expect(supplement.status == .candidate && supplement.source == "coreml-formula-drawing")
    let candidate = try #require(result.layoutCandidates?.first)
    #expect(candidate.kind == "fraction" && candidate.requiresCorrection && result.requiresCorrection)
    #expect(candidate.source == supplement.source && candidate.engineVersion == supplement.engineVersion)
    #expect(candidate.sourceStrokeIDs == fixture.drawing.strokes.map(\.id))
    #expect(candidate.sourceTokenIDs.isEmpty && candidate.sourceObservationIndices.isEmpty)
    #expect(candidate.latex == fixture.proposal.formula?.rawLaTeX)
    #expect(candidate.expression == fixture.proposal.formula?.rawLaTeX)
    #expect(try MathEngine().evaluate(candidate.expression).description == "2/3")
    let preserved = try JSONDecoder().decode(RecognitionResult.self, from: JSONEncoder().encode(result))
    #expect(preserved == result)
}

@Test func handwritingCandidatePreservesSourceForTheAdoptingFunctionContext() async throws {
    let fixture = try archivedHandwritingResults()
    var engine = MathEngine()
    try engine.define(name: "sqrt", parameters: ["x"], expression: "x+10")
    try engine.define(name: "a", parameters: ["x"], expression: "x+10")
    engine.setVariable(name: "a", value: .integer(3))
    // Synthetic composition controls, not native recognition claims. Rewriting
    // a default AST into source would turn explicit TeX sqrt into the user's
    // override, or a single-letter user function into implicit multiplication.
    for (raw, expected) in [(#"\sqrt{4}"#, 2.0), ("a(4)", 14.0)] {
        var proposal = fixture.proposal
        proposal.text = raw; proposal.formula?.rawLaTeX = raw
        let control = proposal
        let result = try await HandwritingFormulaRecovery.supplement(fixture.primary, drawing: fixture.drawing) { _ in control }
        let candidate = try #require(result.layoutCandidates?.first)
        #expect(candidate.expression == raw && candidate.latex == raw)
        #expect(try engine.evaluateReal(candidate.expression) == expected)
    }
    #expect(try engine.evaluateReal("sqrt(4)") == 14)
    #expect(try engine.evaluateReal("a*4") == 12)
}

@Test func usableNativeMathematicsDoesNotInvokeSupplementaryModel() async throws {
    let fixture = try archivedHandwritingResults()
    var textControl = fixture.primary
    // Synthetic policy control only; this is not a claimed native transcript.
    textControl.text = "x+2"
    textControl.lines = [RecognitionLine(text: textControl.text)]
    let textResult = try await HandwritingFormulaRecovery.supplement(textControl, drawing: fixture.drawing) { _ in
        Issue.record("Usable primary mathematics unnecessarily called the formula model.")
        throw RecognitionError.invalidLayout("unreachable test control")
    }
    #expect(textResult == textControl)
    var candidateControl = fixture.primary
    candidateControl.layoutCandidates = [RecognitionLayoutCandidate(id: "policy-control", kind: "fraction",
        expression: "(5)/(7)", latex: #"\frac{5}{7}"#,
        bounds: .init(x: 0, y: 0, width: 1, height: 1, unit: "normalized", origin: "bottomLeft"),
        sourceTokenIDs: [], sourceObservationIndices: [], evidence: ["Synthetic precedence control; not native evidence."], limitations: [])]
    let candidateResult = try await HandwritingFormulaRecovery.supplement(candidateControl, drawing: fixture.drawing) { _ in
        Issue.record("An existing usable layout candidate unnecessarily called the formula model.")
        throw RecognitionError.invalidLayout("unreachable test control")
    }
    #expect(candidateResult == candidateControl && candidateResult.layoutCandidates?.first?.heuristicVersion == "geometry-2")
}

@Test func incompleteOrSeparatedFormulaOutputRemainsRawWithoutAMathCandidate() async throws {
    let fixture = try archivedHandwritingResults()
    // Deliberately altered controls test rejection, not model performance.
    var controls: [RecognitionResult] = []
    var truncated = fixture.proposal
    truncated.formula?.termination = .maximumSteps; truncated.formula?.isComplete = false
    controls.append(truncated)
    var invalidUTF8 = fixture.proposal; invalidUTF8.formula?.rawUTF8Valid = false
    controls.append(invalidUTF8)
    var specialToken = fixture.proposal; specialToken.formula?.unexpectedSpecialTokenIDs = [0]
    controls.append(specialToken)
    var regions = fixture.proposal; regions.formula?.requiresRegionSelection = true
    regions.formula?.regionSelectionReasons = ["top-level-spacing-or-region-separator"]
    controls.append(regions)
    var deadline = fixture.proposal; deadline.formula?.withinTimeBudget = false
    controls.append(deadline)
    var missingEncoder = fixture.proposal; missingEncoder.formula?.encoderCallCompleted = false
    controls.append(missingEncoder)
    var missingToken = fixture.proposal; missingToken.formula?.rawTokenStrings.removeLast()
    controls.append(missingToken)
    var inconsistentCalls = fixture.proposal; inconsistentCalls.formula?.decoderCallsAttempted = 0
    controls.append(inconsistentCalls)
    for control in controls {
        let result = try await HandwritingFormulaRecovery.supplement(fixture.primary, drawing: fixture.drawing) { _ in control }
        #expect(result.layoutCandidates == fixture.primary.layoutCandidates && result.text.isEmpty)
        #expect(result.handwritingFormula?.status == .reviewRequired)
        #expect(result.handwritingFormula?.formula == control.formula)
        #expect(result.sourceDrawing == fixture.drawing && result.strokeLayout == fixture.primary.strokeLayout)
    }
}

@Test func malformedLaTeXAndMismatchedDrawingCannotBecomeHandwritingCandidates() async throws {
    let fixture = try archivedHandwritingResults()
    var unparseable = fixture.proposal
    unparseable.text = #"\frac { 2 } {"#
    unparseable.formula?.rawLaTeX = unparseable.text
    let parseControl = unparseable
    let rejected = try await HandwritingFormulaRecovery.supplement(fixture.primary, drawing: fixture.drawing) { _ in parseControl }
    #expect(rejected.layoutCandidates == [] && rejected.handwritingFormula?.status == .reviewRequired)
    #expect(rejected.handwritingFormula?.formula == unparseable.formula)
    #expect(rejected.handwritingFormula?.parsingError != nil && rejected.handwritingFormula?.failure == nil)
    var differentDrawing = fixture.proposal
    differentDrawing.sourceDrawing?.strokes[0].points[0].x += 1
    let provenanceControl = differentDrawing
    let mismatch = try await HandwritingFormulaRecovery.supplement(fixture.primary, drawing: fixture.drawing) { _ in provenanceControl }
    #expect(mismatch.layoutCandidates == [] && mismatch.handwritingFormula?.candidateIDs == [])
    #expect(mismatch.handwritingFormula?.status == .reviewRequired && mismatch.sourceDrawing == fixture.drawing)
}

@Test func formulaSupplementRetainsRealErrorIdentityAndDoesNotInventOutput() async throws {
    let fixture = try archivedHandwritingResults()
    let missing = FileManager.default.temporaryDirectory.appendingPathComponent("axiom-missing-control-" + UUID().uuidString)
    let failure: RecognitionFailure
    do {
        _ = try Data(contentsOf: missing)
        Issue.record("The unique missing-file policy control unexpectedly exists.")
        return
    } catch {
        failure = RecognitionFailure(stage: "test.read-missing-file", engineVersion: "Foundation policy control", error: error)
    }
    let result = try await HandwritingFormulaRecovery.supplement(fixture.primary, drawing: fixture.drawing) { _ in
        throw RecognitionError.nativeFailure(failure)
    }
    #expect(result.handwritingFormula?.status == .failed && result.handwritingFormula?.failure == failure)
    #expect(result.handwritingFormula?.formula == nil && result.handwritingFormula?.candidateIDs == [])
    #expect(result.text.isEmpty && result.layoutCandidates == [] && result.sourceDrawing == fixture.drawing)
    #expect(result.strokeLayout == fixture.primary.strokeLayout && result.layoutSource == fixture.primary.layoutSource)
}

@Test func formulaSupplementPropagatesCancellationBeforeAndDuringInference() async throws {
    let fixture = try archivedHandwritingResults()
    do {
        _ = try await HandwritingFormulaRecovery.supplement(fixture.primary, drawing: fixture.drawing) { _ in throw CancellationError() }
        Issue.record("Inference cancellation was converted into an unavailable-model result.")
    } catch is CancellationError { }
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await HandwritingFormulaRecovery.supplement(fixture.primary, drawing: fixture.drawing) { _ in
            Issue.record("Already cancelled recovery invoked inference.")
            return fixture.proposal
        }
    }
    do {
        _ = try await task.value
        Issue.record("Already cancelled recovery returned a candidate.")
    } catch is CancellationError { }
}

#if os(macOS) && arch(arm64)
@Test func nativeMissingFormulaModelPreservesCorrectablePencilKitEvidence() async throws {
    let fixture = try archivedHandwritingResults()
    let missing = FileManager.default.temporaryDirectory.appendingPathComponent("axiom-no-model-" + UUID().uuidString, isDirectory: true)
    // Actual native rasterization and model lookup, paired with archived nil
    // PencilKit evidence. This is an installation-error test, not an accuracy test.
    let result = try await HandwritingFormulaRecovery.supplement(fixture.primary, drawing: fixture.drawing) { drawing in
        try await AxiomRecognitionEngine.recognizeFormulaDrawing(drawing, modelDirectory: missing)
    }
    let supplement = try #require(result.handwritingFormula)
    #expect(supplement.status == .failed && supplement.failure?.stage == "formula.load-local-model")
    #expect(supplement.formula == nil && result.layoutCandidates == [])
    #expect(result.sourceDrawing == fixture.drawing && result.strokeLayout == fixture.primary.strokeLayout)
    if let output = ProcessInfo.processInfo.environment["AXIOM_RECOGNITION_FIXTURE_OUTPUT"] {
        let directory = URL(fileURLWithPath: output, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(result).write(to: directory.appendingPathComponent("handwriting-missing-model.result.json"), options: .atomic)
    }
}
#endif
