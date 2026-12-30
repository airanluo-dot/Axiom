import Foundation
import Testing
import AxiomRecognition

@Test func portableStrokeSourcePreservesSamplesAndUsesUnixDates() throws {
    let drawing = StrokeDrawing(strokes: [RecognitionStroke(createdAt: Date(timeIntervalSince1970: 1234.5), points: [
        RecognitionPoint(x: 12.25, y: 35.5),
        RecognitionPoint(x: 14, y: 40, time: 0.125, force: 0.4, azimuth: 0.6, altitude: 1.2)
    ])])
    let data = try JSONEncoder().encode(drawing.validated())
    let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let stroke = try #require((json["strokes"] as? [[String: Any]])?.first)
    #expect((stroke["createdAt"] as? NSNumber)?.doubleValue == 1234.5)
    #expect(try JSONDecoder().decode(StrokeDrawing.self, from: data) == drawing)
    #expect(drawing.strokes[0].points[0].force == nil)
}

@Test func malformedDrawingCannotReachTheRecognizer() throws {
    #expect(throws: (any Error).self) { try StrokeDrawing().validated() }
    let id = UUID()
    let valid = RecognitionStroke(id: id, points: [RecognitionPoint(x: 0, y: 0)])
    #expect(throws: (any Error).self) { try StrokeDrawing(strokes: [valid, valid]).validated() }
    #expect(throws: (any Error).self) { try StrokeDrawing(origin: "bottomLeft", strokes: [valid]).validated() }
    #expect(throws: (any Error).self) { try StrokeDrawing(strokes: [RecognitionStroke(points: [RecognitionPoint(x: .nan, y: 0)])]).validated() }
    #expect(throws: (any Error).self) {
        try StrokeDrawing(strokes: [RecognitionStroke(points: [RecognitionPoint(x: 0, y: 0, time: 1), RecognitionPoint(x: 1, y: 1, time: 0.5)])]).validated()
    }
    #expect(throws: (any Error).self) {
        try StrokeDrawing(strokes: [RecognitionStroke(points: [RecognitionPoint(x: 0, y: 0, force: -1)])]).validated()
    }
}

@Test func recognitionResultDoesNotInventConfidence() throws {
    let source = StrokeDrawing(strokes: [RecognitionStroke(points: [RecognitionPoint(x: 3, y: 4)])])
    let result = RecognitionResult(text: "candidate", lines: [RecognitionLine(text: "candidate")], source: "test-contract",
                                   engineVersion: "test-contract", languageHints: [], sourceDrawing: source)
    let decoded = try JSONDecoder().decode(RecognitionResult.self, from: JSONEncoder().encode(result))
    #expect(decoded == result)
    #expect(decoded.requiresCorrection)
    #expect(decoded.lines[0].confidence == nil)
    #expect(decoded.sourceDrawing == source)
}

@Test func nativeRecognitionFailureRetainsStageAndUnderlyingErrorIdentity() throws {
    let underlying = NSError(domain: "fixture.device", code: 47, userInfo: [NSLocalizedDescriptionKey: "Fixture device unavailable"])
    let original = NSError(domain: "fixture.request", code: 23,
        userInfo: [NSLocalizedDescriptionKey: "Fixture request failed", NSUnderlyingErrorKey: underlying])
    let failure = RecognitionFailure(stage: "accurate.perform", engineVersion: "fixture revision 9", error: original,
        availableComputeDevices: ["cpu"])
    #expect(failure.domain == "fixture.request" && failure.code == 23)
    #expect(failure.stage == "accurate.perform" && failure.engineVersion == "fixture revision 9")
    #expect(failure.underlyingErrors.count == 1 && failure.underlyingErrors[0].contains("fixture.device (47)"))
    #expect(failure.availableComputeDevices == ["cpu"])
    #expect(!failure.rawError.isEmpty && !failure.osVersion.isEmpty)
    let decoded = try JSONDecoder().decode(RecognitionFailure.self, from: JSONEncoder().encode(failure))
    #expect(decoded == failure)
    #expect(RecognitionError.nativeFailure(failure).localizedDescription.contains("accurate.perform"))
}

@Test func recognitionRetriesPreserveBothFailuresAndSeparateCapabilitiesFromAssignments() throws {
    let initial = RecognitionFailure(stage: "accurate.perform", engineVersion: "fixture revision 3",
        error: NSError(domain: "fixture.automatic", code: 11), availableComputeDevices: ["gpu", "cpu"])
    var retry = RecognitionFailure(stage: "accurate.cpu.perform", engineVersion: "fixture revision 3",
        error: NSError(domain: "fixture.cpu", code: 12), availableComputeDevices: ["gpu", "cpu"])
    retry.supportedComputeDevices = ["main": ["gpu", "cpu"]]
    retry.requestedComputeDevices = ["main": "cpu"]
    retry.previousAttempts = [initial]
    let encoded = try JSONEncoder().encode(retry)
    let decoded = try JSONDecoder().decode(RecognitionFailure.self, from: encoded)
    #expect(decoded == retry)
    #expect(decoded.previousAttempts?.first?.domain == "fixture.automatic")
    #expect(decoded.requestedComputeDevices == ["main": "cpu"])
    #expect(decoded.availableComputeDevices == ["gpu", "cpu"])
    let result = RecognitionResult(text: "", lines: [], source: "fixture", engineVersion: "fixture revision 3",
        languageHints: [], nativeFailures: [initial])
    let decodedResult = try JSONDecoder().decode(RecognitionResult.self, from: JSONEncoder().encode(result))
    #expect(decodedResult.nativeFailures == [initial])
    #expect(decodedResult.text.isEmpty && decodedResult.lines.isEmpty && decodedResult.requiresCorrection)
}

@Test func recognitionKeepsCompletionErrorsAndActualAPIQualityAcrossRecovery() throws {
    let callback = RecognitionFailure(stage: "accurate.completion", engineVersion: "Vision.VNRecognizeTextRequest revision 3",
        error: NSError(domain: "fixture.model", code: 19, userInfo: [NSLocalizedDescriptionKey: "Fixture model unavailable"]))
    var original = RecognitionFailure(stage: "accurate.perform", engineVersion: callback.engineVersion,
        error: NSError(domain: "fixture.bridge", code: 0))
    original.requestCompletionCount = 1
    original.requestCompletionErrors = [callback]
    var failedRecovery = RecognitionFailure(stage: "swift.accurate.perform", engineVersion: "Vision.RecognizeTextRequest revision3",
        error: NSError(domain: "fixture.swift", code: 23))
    failedRecovery.previousAttempts = [original]
    let decodedFailure = try JSONDecoder().decode(RecognitionFailure.self, from: JSONEncoder().encode(failedRecovery))
    #expect(decodedFailure == failedRecovery)
    #expect(decodedFailure.previousAttempts?.first?.requestCompletionErrors?.first?.domain == "fixture.model")
    let result = RecognitionResult(text: "verified fixture text", lines: [], source: "fixture",
        engineVersion: failedRecovery.engineVersion, languageHints: ["en"], nativeFailures: [original], recognitionLevel: "accurate")
    let encoded = try JSONEncoder().encode(result)
    let decodedResult = try JSONDecoder().decode(RecognitionResult.self, from: encoded)
    #expect(decodedResult.recognitionLevel == "accurate" && decodedResult.engineVersion == failedRecovery.engineVersion)
    var legacy = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    legacy.removeValue(forKey: "recognitionLevel")
    let legacyResult = try JSONDecoder().decode(RecognitionResult.self, from: JSONSerialization.data(withJSONObject: legacy))
    #expect(legacyResult.recognitionLevel == nil && legacyResult.requiresCorrection)
}

#if os(macOS)
@Test func invalidImageIsRejectedBeforeRecognition() async throws {
    do {
        _ = try await AxiomRecognitionEngine.recognizeImage(Data("not an image".utf8))
        Issue.record("Invalid image data was accepted")
    } catch RecognitionError.invalidImage { }
}

@Test func alreadyCancelledStrokeRequestDoesNotStartRecognition() async throws {
    let drawing = StrokeDrawing(strokes: [RecognitionStroke(points: [RecognitionPoint(x: 3, y: 4)])])
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await AxiomRecognitionEngine.recognizeStrokes(drawing)
    }
    do {
        _ = try await task.value
        Issue.record("Cancelled recognition returned a result")
    } catch is CancellationError { }
}

@Test func alreadyCancelledImageRequestDoesNotDecodeOrStartRecognition() async throws {
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await AxiomRecognitionEngine.recognizeImage(Data("not an image".utf8))
    }
    do {
        _ = try await task.value
        Issue.record("Cancelled image recognition returned a result")
    } catch is CancellationError { }
}
#else
@Test func unsupportedPlatformsReportUnavailableWithoutFabricatedResults() async throws {
    #expect(!AxiomRecognitionEngine.isAvailable)
    do {
        _ = try await AxiomRecognitionEngine.recognizeImage(Data([0]))
        Issue.record("Unsupported platform returned recognition data")
    } catch RecognitionError.unsupportedPlatform { }
    do {
        _ = try await AxiomRecognitionEngine.recognizeStrokes(StrokeDrawing())
        Issue.record("Unsupported platform returned handwriting data")
    } catch RecognitionError.unsupportedPlatform { }
}
#endif
