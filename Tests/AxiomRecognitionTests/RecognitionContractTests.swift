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
