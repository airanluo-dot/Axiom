#if os(macOS)
import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
import Testing
import AxiomRecognition

private func recognitionFixture(twoDimensional: Bool) throws -> Data {
    let context = try #require(CGContext(data: nil, width: 1_240, height: 420, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 1_240, height: 420))
    func text(_ value: String, x: CGFloat, y: CGFloat, size: CGFloat) {
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: 0, alpha: 1)] as CFDictionary
        let attributed = CFAttributedStringCreate(nil, value as CFString, attributes)!
        context.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(CTLineCreateWithAttributedString(attributed), context)
    }
    if twoDimensional {
        text("x + 1", x: 90, y: 280, size: 70)
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.setLineWidth(4)
        context.move(to: CGPoint(x: 75, y: 255))
        context.addLine(to: CGPoint(x: 285, y: 255))
        context.strokePath()
        text("2", x: 155, y: 155, size: 70)
        text("x", x: 505, y: 185, size: 100)
        text("2", x: 563, y: 270, size: 50)
        text("√", x: 800, y: 180, size: 110)
        text("x + 1", x: 875, y: 210, size: 60)
    } else {
        text("Axiom 12345", x: 70, y: 175, size: 100)
    }
    let image = try #require(context.makeImage())
    let encoded = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(encoded, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return encoded as Data
}

private func fixtureOutputDirectory() throws -> URL? {
    guard let path = ProcessInfo.processInfo.environment["AXIOM_RECOGNITION_FIXTURE_OUTPUT"], !path.isEmpty else { return nil }
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

private func recognizeFixture(_ name: String, image: Data) async throws -> RecognitionResult {
    let directory = try fixtureOutputDirectory()
    // Retain the exact input even when the first operating-system request fails.
    if let directory { try image.write(to: directory.appendingPathComponent(name + ".png"), options: .atomic) }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    do {
        let result = try await AxiomRecognitionEngine.recognizeImage(image, languages: ["en-US"])
        if let directory {
            try encoder.encode(result).write(to: directory.appendingPathComponent(name + ".json"), options: .atomic)
        }
        return result
    } catch {
        let failure: RecognitionFailure
        if case RecognitionError.nativeFailure(let detail) = error { failure = detail }
        else { failure = RecognitionFailure(stage: "fixture", engineVersion: "AxiomRecognitionEngine", error: error) }
        if let directory {
            do {
                try encoder.encode(failure).write(to: directory.appendingPathComponent(name + ".failure.json"), options: .atomic)
            } catch {
                Issue.record("Could not retain native recognition failure evidence: \(error)")
            }
        }
        throw error
    }
}

/// Read the actual returned quality and its own observations. An honest fast
/// recovery is allowed only with preserved accurate failures, never by
/// relabeling the response or weakening character/layout provenance checks.
private func verifyNativePrimaryProvenance(_ result: RecognitionResult) throws {
    let configuration = try #require(result.requestConfiguration)
    let quality = try #require(result.recognitionLevel)
    #expect(quality == "accurate" || quality == "fast")
    #expect(configuration.recognitionLevel == quality)
    #expect(configuration.languageHints == ["en-US"])
    #expect(!configuration.automaticallyDetectsLanguage && !configuration.usesLanguageCorrection)
    #expect(!configuration.recognitionLanguages.isEmpty && configuration.supportedRecognitionLanguages?.isEmpty == false)
    #expect(configuration.supportedRevisions.contains { result.engineVersion.hasSuffix($0) })
    guard quality == "fast" else { return }
    let failures = try #require(result.nativeFailures)
    func attempts(_ failure: RecognitionFailure) -> [RecognitionFailure] {
        (failure.previousAttempts ?? []).flatMap(attempts) + [failure]
    }
    let retained = failures.flatMap(attempts)
    #expect(retained.contains { $0.stage.hasPrefix("accurate.") && $0.requestConfiguration?.recognitionLevel == "accurate" })
    #expect(retained.contains { $0.stage.hasPrefix("swift.accurate.") && $0.requestConfiguration?.recognitionLevel == "accurate" })
    #expect(retained.allSatisfy { !$0.rawError.isEmpty && !$0.domain.isEmpty && !$0.engineVersion.isEmpty })
    let layout = try #require(result.layoutSource)
    #expect(layout.recognitionLevel == "fast" && layout.engineVersion == result.engineVersion)
    #expect(layout.observations == result.lines)
    #expect(result.text == layout.observations.map(\.text).joined(separator: "\n"))
    #expect(result.requiresCorrection)
}

@Test func nativeImageRecognitionPreservesItsActualTextAndCharacterProvenance() async throws {
    let image = try recognitionFixture(twoDimensional: false)
    let result = try await recognizeFixture("printed-text", image: image)
    #expect(result.text.contains("12345"))
    #expect(result.text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") == "Axiom 12345")
    #expect(result.text == result.lines.map(\.text).joined(separator: "\n"))
    #expect(result.source == "vision-image" && result.requiresCorrection)
    try verifyNativePrimaryProvenance(result)
    #expect(result.imageByteCount == image.count)
    #expect(result.lines.allSatisfy { $0.confidence.map { (0...1).contains($0) } ?? false })
    let layout = try #require(result.layoutSource)
    #expect(layout.recognitionLevel == "fast" && !layout.tokens.isEmpty)
    // The same validator checks exact text ranges and real coordinate conventions.
    _ = try MathLayoutRecognition.candidates(from: layout)
    #expect(result.layoutCandidates?.allSatisfy(\.requiresCorrection) == true)
}

@Test func nativeTwoDimensionalFixtureRetainsUnverifiedLayoutEvidence() async throws {
    let image = try recognitionFixture(twoDimensional: true)
    let result = try await recognizeFixture("printed-two-dimensional", image: image)
    #expect(!result.text.isEmpty)
    try verifyNativePrimaryProvenance(result)
    let source = try #require(result.layoutSource)
    #expect(!source.tokens.isEmpty)
    _ = try MathLayoutRecognition.candidates(from: source)
    let known = Set(source.tokens.map(\.id))
    for candidate in result.layoutCandidates ?? [] {
        #expect(candidate.requiresCorrection)
        #expect(!candidate.evidence.isEmpty && !candidate.limitations.isEmpty)
        #expect(Set(candidate.sourceTokenIDs).isSubset(of: known))
    }
    // Full image-to-formula accuracy is an independent acceptance gate. A
    // missing candidate is recorded in this fixture's JSON, never counted here
    // as successful fraction/root/handwriting recognition.
}
#endif
