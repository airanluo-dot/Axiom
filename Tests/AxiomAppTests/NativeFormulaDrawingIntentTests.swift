#if os(macOS)
import AppIntents
import Foundation
import Testing
import UniformTypeIdentifiers
import AxiomAutomation
import AxiomRecognition
@testable import AxiomApp

@MainActor
@Test func nativeFormulaDrawingIntentUsesSharedBudgetValidation() async throws {
    var intent = RecognizeAxiomFormulaDrawingIntent()
    // This is deliberately not a valid StrokeDrawing. An invalid budget must
    // be rejected by the shared dispatcher before decoding stroke fields.
    intent.input = IntentFile(data: Data("{}".utf8), filename: "invalid.strokes.json", type: .json)
    intent.maxSteps = 0
    intent.timeoutSeconds = 120
    do {
        _ = try await intent.perform()
        Issue.record("The App Intent must propagate the shared maxSteps bound")
    } catch AutomationError.invalidArgument(let message) {
        #expect(message.contains("maxSteps"))
    }
}

@MainActor
@Test func nativeFormulaDrawingIntentPreservesStrokeValidationBeforeModelAccess() async throws {
    var intent = RecognizeAxiomFormulaDrawingIntent()
    intent.input = IntentFile(data: try JSONEncoder().encode(StrokeDrawing()), filename: "empty.strokes.json", type: .json)
    intent.maxSteps = 1
    intent.timeoutSeconds = 0.001
    do {
        _ = try await intent.perform()
        Issue.record("An empty source drawing cannot become a model proposal")
    } catch RecognitionError.invalidDrawing(let message) {
        #expect(message.contains("no strokes"))
    }
}
#endif
