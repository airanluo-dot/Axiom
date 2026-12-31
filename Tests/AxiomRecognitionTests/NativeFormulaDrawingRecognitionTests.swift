#if os(macOS) && arch(arm64)
import Foundation
import CoreGraphics
import ImageIO
import PencilKit
import Testing
import AxiomMath
@testable import AxiomRecognition

private func drawingFormulaDirectory(_ name: String) throws -> URL {
    let path = try #require(ProcessInfo.processInfo.environment[name], "Set \(name) using the pinned local model/fixture preparation.")
    return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
}

private func saveDrawingFormulaEvidence<T: Encodable>(_ value: T, at url: URL) throws {
    let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(value).write(to: url, options: .atomic)
}

private func checkOpaqueHandwritingPixels(_ data: Data, width: Int, height: Int,
    drawing: StrokeDrawing, raster: FormulaDrawingRasterization, output: URL) throws {
    RecognitionTrace.emit("test.drawing-pixel-readback", "begin")
    let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(image.width == width && image.height == height)
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: space,
        bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
    let storage = try #require(context.data)
    let bytes = storage.assumingMemoryBound(to: UInt8.self)
    var ink = 0, nonopaque = 0, nonwhiteBorder = 0
    for y in 0..<height {
        for x in 0..<width {
            let offset = y * context.bytesPerRow + x * 4
            if bytes[offset + 3] != 255 { nonopaque += 1 }
            if Int(bytes[offset]) + Int(bytes[offset + 1]) + Int(bytes[offset + 2]) < 600 { ink += 1 }
            if x == 0 || y == 0 || x == width - 1 || y == height - 1 {
                if bytes[offset] < 250 || bytes[offset + 1] < 250 || bytes[offset + 2] < 250 { nonwhiteBorder += 1 }
            }
        }
    }
    #expect(ink > 20 && ink < width * height)
    #expect(nonopaque == 0 && nonwhiteBorder == 0)

    // Register original pen locations against decoded PNG pixels. This uses
    // source geometry only, not the expected fraction or recognized text.
    // The Build55 image matched 27/27 reflected samples but only 20/27 original
    // samples (radius six pixels); merely counting non-white pixels did not detect the inversion.
    struct Sample: Encodable {
        var strokeID: UUID
        var pointIndex: Int
        var x: Double
        var y: Double
        var pixelX: Int
        var pixelY: Int
        var originalLocationHasInk: Bool
        var reflectedLocationHasInk: Bool
    }
    let scaleX = Double(width) / raster.renderBounds.width
    let scaleY = Double(height) / raster.renderBounds.height
    let radius = Int(ceil(1.25 * max(scaleX, scaleY))) + 1
    func hasInk(x: Int, y: Int) -> Bool {
        for row in max(0, y - radius)..<min(height, y + radius + 1) {
            for column in max(0, x - radius)..<min(width, x + radius + 1) {
                let offset = row * context.bytesPerRow + column * 4
                if Int(bytes[offset]) + Int(bytes[offset + 1]) + Int(bytes[offset + 2]) < 600 { return true }
            }
        }
        return false
    }
    var samples: [Sample] = []
    for stroke in drawing.strokes {
        for (index, point) in stroke.points.enumerated() {
            let x = Int(((point.x - raster.renderBounds.x) * scaleX).rounded())
            let y = Int(((point.y - raster.renderBounds.y) * scaleY).rounded())
            samples.append(Sample(strokeID: stroke.id, pointIndex: index, x: point.x, y: point.y,
                pixelX: x, pixelY: y, originalLocationHasInk: hasInk(x: x, y: y),
                reflectedLocationHasInk: hasInk(x: x, y: height - y)))
        }
    }
    try saveDrawingFormulaEvidence(samples, at: output)
    #expect(samples.allSatisfy { $0.originalLocationHasInk })
    #expect(raster.contextTransform == [1, 0, 0, 1, 0, 0])
    RecognitionTrace.emit("test.drawing-pixel-readback", "end")
}


/// This independent test ends after actual pen conversion and rasterization.
/// Its PNG and geometric checks survive a separate model-inference process trap.
@Test func nativeHandwritingRasterizationRetainsSourceCoordinateOrientation() async throws {
    let fixtures = try drawingFormulaDirectory("AXIOM_FORMULA_FIXTURE_DIRECTORY")
    let output = try drawingFormulaDirectory("AXIOM_FORMULA_RESULT_OUTPUT")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let raw = try Data(contentsOf: fixtures.appendingPathComponent("handwriting-fraction.strokes.json"))
    #expect(formulaDigest(raw) == "1d6d0394b290b6b5e860cea7f7425f8660e895dbd5059a88e54a4dd6ccfbeebf")
    let drawing = try JSONDecoder().decode(StrokeDrawing.self, from: raw).validated()
    let raster = try await rasterizeFormulaDrawing(drawing)
    try raster.png.write(to: output.appendingPathComponent("handwriting-raster-isolated.png"), options: .atomic)
    try raster.nativeDrawingData.write(to: output.appendingPathComponent("handwriting-raster-isolated.pkdrawing"), options: .atomic)
    try saveDrawingFormulaEvidence(raster.evidence, at: output.appendingPathComponent("handwriting-raster-isolated.json"))
    try checkOpaqueHandwritingPixels(raster.png, width: raster.evidence.pixelWidth, height: raster.evidence.pixelHeight,
        drawing: drawing, raster: raster.evidence,
        output: output.appendingPathComponent("handwriting-raster-isolated.pixel-registration.json"))
}

/// Seventh input in addition to, not a replacement for, the original six-image
/// test. Expected mathematics is used only after real model prediction.
@Test func nativeFormulaDrawingUsesArchivedStrokesAndKeepsRawModelEvidence() async throws {
    let model = try drawingFormulaDirectory("AXIOM_FORMULA_MODEL_DIRECTORY")
    let fixtures = try drawingFormulaDirectory("AXIOM_FORMULA_FIXTURE_DIRECTORY")
    let output = try drawingFormulaDirectory("AXIOM_FORMULA_RESULT_OUTPUT")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let raw = try Data(contentsOf: fixtures.appendingPathComponent("handwriting-fraction.strokes.json"))
    #expect(formulaDigest(raw) == "1d6d0394b290b6b5e860cea7f7425f8660e895dbd5059a88e54a4dd6ccfbeebf")
    let drawing = try JSONDecoder().decode(StrokeDrawing.self, from: raw).validated()
    let sourcePointCount = drawing.strokes.reduce(0) { $0 + $1.points.count }
    #expect(drawing.strokes.count == 3 && sourcePointCount == 27)
    let expectedIDs = (1...3).map { UUID(uuidString: "00000000-0000-4000-8000-00000000000\($0)")! }
    #expect(drawing.strokes.map(\.id) == expectedIDs)
    try raw.write(to: output.appendingPathComponent("handwriting-fraction.source.strokes.json"), options: .atomic)

    // This one renderer call creates the native archive, bounds, pixels and
    // hash record from one PKDrawing, before any mathematical reference is used.
    let raster = try await rasterizeFormulaDrawing(drawing)
    try raster.png.write(to: output.appendingPathComponent("handwriting-fraction-derived.png"), options: .atomic)
    try raster.nativeDrawingData.write(to: output.appendingPathComponent("handwriting-fraction.pkdrawing"), options: .atomic)
    try saveDrawingFormulaEvidence(raster.evidence, at: output.appendingPathComponent("handwriting-fraction.rasterization.json"))
    try saveDrawingFormulaEvidence([
        "sourceArchive": "Docs/Evidence/Build48-Native-CI.zip",
        "sourceArchiveSHA256": "ed5afc73a95947657319a66cfc7a15056b314a6250c3179fa8f93d55b782ff63",
        "sourceEntry": "artifacts/recognition/handwriting-fraction.strokes.json",
        "trackedSource": "Docs/ValidationCases/HandwritingFraction.strokes.json",
        "sourceSHA256": formulaDigest(raw), "derivedPNGSHA256": formulaDigest(raster.png),
        "scope": "Real native rendering of archived pen samples. Derived PNG is not an original archived screenshot. Native PKStrokeRecognizer results are not replaced."
    ], at: output.appendingPathComponent("handwriting-fraction.source.json"))

    RecognitionTrace.emit("test.drawing-archive-replay", "begin")
    let native = try PKDrawing(data: raster.nativeDrawingData)
    RecognitionTrace.emit("test.drawing-archive-replay", "end")
    #expect(native.strokes.map(\.id) == expectedIDs)
    #expect(raster.evidence.nativeDrawingByteCount == raster.nativeDrawingData.count)
    #expect(raster.evidence.nativeDrawingSHA256 == formulaDigest(raster.nativeDrawingData))
    #expect(raster.evidence.drawingBounds.x == Double(native.bounds.minX))
    #expect(raster.evidence.drawingBounds.y == Double(native.bounds.minY))
    #expect(raster.evidence.drawingBounds.width == Double(native.bounds.width))
    #expect(raster.evidence.drawingBounds.height == Double(native.bounds.height))
    #expect(raster.evidence.strokeCount == 3 && raster.evidence.pointCount == 27)
    #expect(raster.evidence.pixelWidth <= 2048 && raster.evidence.pixelHeight <= 2048)
    #expect(raster.evidence.colorSpace == "sRGB" && raster.evidence.darkUserInterfaceStyle == false)
    try checkOpaqueHandwritingPixels(raster.png, width: raster.evidence.pixelWidth, height: raster.evidence.pixelHeight,
        drawing: drawing, raster: raster.evidence,
        output: output.appendingPathComponent("handwriting-fraction.pixel-registration.json"))

    let result: RecognitionResult
    do {
        result = try await AxiomRecognitionEngine.recognizeFormulaDrawing(drawing, modelDirectory: model)
        try saveDrawingFormulaEvidence(result, at: output.appendingPathComponent("handwriting-fraction.formula-result.json"))
    } catch {
        let failure: RecognitionFailure
        if case RecognitionError.nativeFailure(let recorded) = error { failure = recorded }
        else { failure = RecognitionFailure(stage: "native.formula.drawing.fixture", engineVersion: FormulaModelIdentity.engineVersion, error: error) }
        try saveDrawingFormulaEvidence(failure, at: output.appendingPathComponent("handwriting-fraction.formula-failure.json"))
        throw error
    }
    let formula = try #require(result.formula)
    let recorded = try #require(result.formulaDrawing)
    #expect(result.source == "coreml-formula-drawing" && result.sourceDrawing == drawing)
    #expect(result.recognitionLevel == "formula" && result.requiresCorrection)
    #expect(result.text == formula.rawLaTeX)
    #expect(result.lines.allSatisfy { $0.confidence == nil })
    #expect(recorded.strokeIDs == expectedIDs && recorded.pointCount == 27)
    // If a native replay differs, keep its real evidence and fail this check;
    // do not label a different rendering as the image actually predicted.
    #expect(recorded.pngSHA256 == formula.imageSHA256)
    #expect(formula.imageSHA256 == formulaDigest(raster.png))
    #expect(recorded.pngByteCount == raster.png.count)
    #expect(formula.modelRevision == FormulaModelIdentity.revision && formula.modelLockSHA256 == FormulaModelIdentity.lockSHA256)
    #expect(formula.computeUnits == "cpuOnly" && formula.encoderCallAttempted && formula.encoderCallCompleted)
    #expect(formula.isComplete && formula.termination == .endToken && formula.rawUTF8Valid)
    #expect(formula.decoderCallsAttempted == formula.tokenIDs.count && formula.rawTokenStrings.count == formula.tokenIDs.count)
    #expect(formula.tokenIDs.last == 2 && formula.unexpectedSpecialTokenIDs.isEmpty && formula.nativeFailure == nil)
    #expect(!formula.requiresRegionSelection)
    let resources = try FormulaModelResources(directory: model)
    let prepared = try prepareFormulaImage(raster.png, configuration: resources.configuration.picture,
        preview: output.appendingPathComponent("handwriting-fraction-prepared.png"))
    #expect(prepared.evidence == formula.preprocessing)

    // Neither this AST nor this reference value enters rendering or inference.
    let engine = MathEngine()
    let expectedAST = MathExpression.binary("/", .number(2), .number(3))
    let expectedValue = MathValue.exact(try Rational(2, 3))
    #expect(try engine.parse(formula.rawLaTeX) == expectedAST)
    #expect(try engine.evaluate(formula.rawLaTeX) == expectedValue)

    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await AxiomRecognitionEngine.recognizeFormulaDrawing(drawing, modelDirectory: model)
    }
    do { _ = try await cancelled.value; Issue.record("A cancelled formula-drawing request returned a candidate.") }
    catch is CancellationError { /* It must not become an empty handwriting result. */ }
}
#endif
