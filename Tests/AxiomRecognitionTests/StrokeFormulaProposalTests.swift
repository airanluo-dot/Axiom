import Foundation
import Testing
import AxiomMath
@testable import AxiomRecognition

/// Replay two separate native observations of the very same drawing. These
/// fixtures never go into a recognizer and cannot certify new model inference.
private func archivedObservation(_ name: String) throws -> RecognitionResult {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let file = root.appendingPathComponent("Fixtures/StrokeFormula/handwriting-fraction.\(name).json")
    return try JSONDecoder().decode(RecognitionResult.self, from: Data(contentsOf: file))
}

@Test func archivedPencilKitNilAndFormulaObservationKeepDistinctProvenance() async throws {
    let primary = try archivedObservation("result")
    let drawing = try #require(primary.sourceDrawing)
    let observed = try archivedObservation("formula-result")
    let layout = try #require(primary.strokeLayout)
    #expect(layout.wholeTextReturned == false)
    #expect(layout.groups.count == 3 && layout.groups.allSatisfy { $0.recognitionAttempted && $0.text == nil })
    let source = try StrokeLayoutRecognition.source(from: layout, engineVersion: primary.engineVersion)
    #expect(source.tokens.isEmpty && source.observations.isEmpty)
    #expect(try MathLayoutRecognition.candidates(from: source).isEmpty)
    #expect(StrokeFormulaProposal.hasUnresolvedStack(primary))

    let result = try await HandwritingFormulaRecovery.supplement(primary, drawing: drawing) { _ in observed }
    #expect(result.sourceDrawing == primary.sourceDrawing && result.text == primary.text && result.lines == primary.lines)
    #expect(result.layoutSource == primary.layoutSource && result.strokeLayout == primary.strokeLayout)
    #expect(result.formula == nil && result.formulaDrawing == nil && result.unadoptedStrokeFormula == nil)
    let candidate = try #require(result.layoutCandidates?.first)
    #expect(candidate.kind == "fraction" && candidate.requiresCorrection)
    #expect(candidate.sourceStrokeIDs == primary.sourceDrawing?.strokes.map(\.id))
    #expect(candidate.sourceTokenIDs.isEmpty && candidate.sourceObservationIndices.isEmpty)
    #expect(candidate.evidence.contains { $0.contains("horizontal stroke") })
    let evidence = try #require(candidate.formulaEvidence)
    #expect(evidence.formula == observed.formula && evidence.raster == observed.formulaDrawing)
    #expect(candidate.expression == observed.text && candidate.latex == evidence.formula.rawLaTeX)
    #expect(evidence.raster.pngSHA256 == evidence.formula.imageSHA256)
    #expect(!StrokeFormulaProposal.hasUnresolvedStack(result))
    let engine = MathEngine()
    #expect(try engine.evaluate(candidate.expression).description == "2/3")
    var edited = candidate.expression
    let denominator = try #require(edited.range(of: "3", options: .backwards))
    edited.replaceSubrange(denominator, with: "4")
    #expect(try engine.evaluate(edited).description == "1/2")
    let encoded = try JSONEncoder().encode(result)
    #expect(try JSONDecoder().decode(RecognitionResult.self, from: encoded) == result)
    #expect(result.layoutCandidates?.first?.expression == observed.text)
}

@Test func drawingProposalDeclinesUnrelatedInkInconsistentPixelsAndPartialOutput() async throws {
    let primary = try archivedObservation("result")
    let drawing = try #require(primary.sourceDrawing)
    let observed = try archivedObservation("formula-result")
    var different = observed
    different.sourceDrawing?.strokes[0].points[0].x += 1
    var wrongImage = observed
    wrongImage.formulaDrawing?.pngSHA256 = "mismatch"
    var wrongID = observed
    wrongID.formulaDrawing?.strokeIDs[0] = UUID()
    for invalid in [different, wrongImage, wrongID] {
        let result = try await HandwritingFormulaRecovery.supplement(primary, drawing: drawing) { _ in invalid }
        #expect(result.layoutCandidates?.isEmpty == true && result.unadoptedStrokeFormula == nil)
    }

    var partial = observed
    partial.formula?.termination = .maximumSteps
    partial.formula?.isComplete = false
    var multiple = observed
    multiple.formula?.requiresRegionSelection = true
    var timedOut = observed
    timedOut.formula?.withinTimeBudget = false
    for unverified in [partial, multiple, timedOut] {
        let result = try await HandwritingFormulaRecovery.supplement(primary, drawing: drawing) { _ in unverified }
        #expect(result.layoutCandidates?.isEmpty == true)
        #expect(result.unadoptedStrokeFormula?.formula == unverified.formula)
        #expect(result.text == primary.text && result.strokeLayout == primary.strokeLayout)
    }
    var beside = primary
    beside.strokeLayout?.groups[0].bounds.x += 80
    #expect(!StrokeFormulaProposal.hasUnresolvedStack(beside))
    var pending = primary
    pending.strokeLayout?.groups[1].recognitionAttempted = false
    #expect(!StrokeFormulaProposal.hasUnresolvedStack(pending))
}

@Test func onlyOneCompleteFractionEnvelopeCanDescribeStackedInk() {
    for expression in [#"\dfrac{x+1}{\sqrt{y}}"#, #"  \frac { 8 } { 11 } "#, #"\tfrac{\frac{a}{b}}{c}"#] {
        #expect(StrokeFormulaProposal.isSingleFraction(expression))
    }
    for expression in ["", "10", #"\frac{}{}"#, #"\frac{ }{x}"#, #"\frac{x}{1"#, #"\frac{x}{1}+5"#,
                       #"\frac{x}{1}\quad\frac{y}{2}"#, #"\frac{y}{x}{z}"#, #"\frac{\}}{2"#] {
        #expect(!StrokeFormulaProposal.isSingleFraction(expression))
    }
}

@Test func cancelledStrokeFormulaRequestCannotStartASecondRecognizer() async throws {
    let primary = try archivedObservation("result")
    let drawing = try #require(primary.sourceDrawing)
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await HandwritingFormulaRecovery.supplement(primary, drawing: drawing) { _ in throw RecognitionError.unsupportedPlatform }
    }
    do {
        _ = try await cancelled.value
        Issue.record("Cancelled auxiliary recognition produced a result")
    } catch is CancellationError {}
}
