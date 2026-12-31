#if os(macOS)
import Foundation
import Testing
@testable import AxiomRecognition
import AxiomMath

/// These are deliberately drawn pen paths, not text rendered from a font and
/// not a supplied transcript. The native recognizer must read the numerals and
/// rule before the mathematical candidate can reach the shared engine.
private func handwrittenFraction() -> StrokeDrawing {
    let two: [(Double, Double)] = [(10, 8), (12, 3), (16, 1), (20, 1), (24, 3), (26, 6), (26, 10), (24, 14), (21, 18), (16, 23), (10, 28), (27, 28)]
    let three: [(Double, Double)] = [(8, 2), (14, 0), (21, 1), (25, 5), (25, 9), (22, 12), (17, 14), (22, 15), (26, 18), (26, 23), (22, 27), (15, 29), (8, 27)]
    func stroke(_ points: [(Double, Double)], x: Double, y: Double, sequence: Int) -> RecognitionStroke {
        RecognitionStroke(id: UUID(uuidString: "00000000-0000-4000-8000-00000000000\(sequence)")!,
            createdAt: Date(timeIntervalSince1970: 1_000 + Double(sequence)),
            points: points.enumerated().map { RecognitionPoint(x: $0.element.0 + x, y: $0.element.1 + y, time: Double($0.offset) * 0.025) })
    }
    return StrokeDrawing(strokes: [stroke(two, x: 100, y: 35, sequence: 1),
        stroke([(0, 0), (50, 0)], x: 98, y: 80, sequence: 2), stroke(three, x: 100, y: 94, sequence: 3)])
}

@Test func nativeHandwrittenFractionRetainsRealStrokeEvidenceThroughExplicitCorrection() async throws {
    let drawing = handwrittenFraction()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let directory: URL?
    if let path = ProcessInfo.processInfo.environment["AXIOM_RECOGNITION_FIXTURE_OUTPUT"], !path.isEmpty {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        directory = url
        try encoder.encode(drawing).write(to: url.appendingPathComponent("handwriting-fraction.strokes.json"), options: .atomic)
    } else { directory = nil }
    let result: RecognitionResult
    do {
        let modelPath = try #require(ProcessInfo.processInfo.environment["AXIOM_FORMULA_MODEL_DIRECTORY"])
        let model = URL(fileURLWithPath: modelPath, isDirectory: true)
        result = try await AxiomRecognitionEngine.recognizeStrokes(drawing, languages: ["en-US"], formulaModelDirectory: model)
        if let directory { try encoder.encode(result).write(to: directory.appendingPathComponent("handwriting-fraction.result.json"), options: .atomic) }
    } catch {
        if let directory {
            let failure = RecognitionFailure(stage: "native.stroke.fixture", engineVersion: "AxiomRecognitionEngine", error: error)
            try encoder.encode(failure).write(to: directory.appendingPathComponent("handwriting-fraction.failure.json"), options: .atomic)
        }
        throw error
    }
    #expect(result.sourceDrawing == drawing && result.source == "pencilkit-strokes")
    #expect(result.recognitionLevel == nil && result.lines.allSatisfy { $0.confidence == nil })
    let layout = try #require(result.strokeLayout)
    #expect(layout.groups.allSatisfy { $0.recognitionAttempted })
    #expect(Set(layout.groups.flatMap(\.strokeIDs)) == Set(drawing.strokes.map(\.id)))
    let source = try #require(result.layoutSource)
    #expect(source.recognitionLevel == "stroke-subsets")
    #expect(source.tokens.allSatisfy { $0.sourceStrokeIDs?.isEmpty == false })
    let candidate = try #require(result.layoutCandidates?.first { $0.kind == "fraction" })
    #expect(candidate.requiresCorrection && candidate.sourceStrokeIDs?.count == 3)
    if candidate.source == "coreml-formula-drawing" {
        let supplement = try #require(result.handwritingFormula)
        let formula = try #require(supplement.formula)
        let raster = try #require(supplement.rasterization)
        #expect(supplement.status == .candidate && supplement.candidateIDs == [candidate.id])
        #expect(formula.isComplete && formula.termination == .endToken && !formula.requiresRegionSelection)
        #expect(raster.strokeIDs == drawing.strokes.map(\.id) && raster.pointCount == 27)
        #expect(raster.pngSHA256 == formula.imageSHA256 && candidate.latex == formula.rawLaTeX)
        #expect(candidate.engineVersion == supplement.engineVersion)
        #expect(candidate.sourceTokenIDs.isEmpty && candidate.sourceObservationIndices.isEmpty)
        #expect(result.formula == nil && result.formulaDrawing == nil)
        let evidence = try #require(candidate.formulaEvidence)
        #expect(evidence.formula == formula && evidence.raster == raster)
        #expect(formula.encoderCallCompleted && formula.nativeFailure == nil)
        #expect(candidate.expression == formula.rawLaTeX)
    } else {
        #expect(!candidate.sourceTokenIDs.isEmpty && !candidate.sourceObservationIndices.isEmpty)
    }
    let engine = MathEngine()
    let before = try engine.evaluate(candidate.expression)
    #expect(before.description == "2/3")
    // Simulate the explicit text edit made in the shared correction editor.
    // The numerator and structure must already come from native recognition;
    // the edited denominator is a user's change, not a replacement transcript.
    var corrected = candidate.expression
    let range = try #require(corrected.range(of: "3", options: .backwards))
    corrected.replaceSubrange(range, with: "4")
    let after = try engine.evaluate(corrected)
    #expect(after.description == "1/2")
    #expect(result.layoutCandidates?.first { $0.id == candidate.id }?.expression == candidate.expression)
    if let directory {
        let correction = ["recognizedCandidate": candidate.expression, "editedExpression": corrected,
            "originalCalculatedValue": before.description, "editedCalculatedValue": after.description,
            "validationScope": "Native recognition, unverified layout proposal, explicit simulated user correction, shared MathEngine evaluation; not physical handwriting UI acceptance."]
        try encoder.encode(correction).write(to: directory.appendingPathComponent("handwriting-fraction.correction.json"), options: .atomic)
    }
}
#endif
