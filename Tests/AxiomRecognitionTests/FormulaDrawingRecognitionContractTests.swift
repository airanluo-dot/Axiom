import Foundation
import Testing
@testable import AxiomRecognition

@Test func formulaDrawingPreservesLegacyRecognitionResultsAndRejectsInvalidInput() async throws {
    let legacy = #"{"text":"","lines":[],"source":"pencilkit-strokes","engineVersion":"historical-native-result","languageHints":[],"requiresCorrection":true,"notes":[]}"#
    let decoded = try JSONDecoder().decode(RecognitionResult.self, from: Data(legacy.utf8))
    #expect(decoded.formulaDrawing == nil && decoded.formula == nil)
    #expect(decoded.source == "pencilkit-strokes" && decoded.text.isEmpty)
    do {
        _ = try await AxiomRecognitionEngine.recognizeFormulaDrawing(StrokeDrawing())
        Issue.record("An empty stroke drawing entered formula recognition.")
    } catch RecognitionError.invalidDrawing { /* Validation precedes native model use. */ }
    let source = StrokeDrawing(strokes: [.init(points: [.init(x: 1, y: 1)])])
    do {
        _ = try await AxiomRecognitionEngine.recognizeFormulaDrawing(source, options: .init(maxSteps: 0))
        Issue.record("Invalid formula limits were accepted.")
    } catch RecognitionError.resourceLimit { /* Same limits as formula-image recognition. */ }
}
