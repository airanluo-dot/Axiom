import Foundation

/// Actual native rasterization of the original pen samples. This is not a
/// PencilKit handwriting transcript and contains no mathematical reference.
public struct FormulaDrawingRasterization: Codable, Equatable, Sendable {
    public var sourceDrawingCanonicalSHA256: String
    public var sourceDrawingCanonicalByteCount: Int
    public var sourceDrawingEncoding: String
    public var strokeIDs: [UUID]
    public var strokeCount: Int
    public var pointCount: Int
    public var nativeDrawingByteCount: Int
    public var nativeDrawingSHA256: String
    public var drawingBounds: RecognitionBounds
    public var renderBounds: RecognitionBounds
    public var paddingPoints: Double
    public var requestedScale: Double
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var maximumPixelSide: Int
    public var colorSpace: String
    public var background: String
    public var darkUserInterfaceStyle: Bool
    /// a, b, c, d, tx, ty applied to the otherwise identity bitmap context.
    public var contextTransform: [Double]
    public var pngByteCount: Int
    public var pngSHA256: String
    public var rgbaBytesSHA256: String
    public var nativeAPI: String
    public var elapsedMilliseconds: Double
}

public extension AxiomRecognitionEngine {
    /// Explicit handwriting-to-formula proposals: original strokes -> native
    /// PencilKit rasterization -> the same local Core ML image backend.
    /// recognizeStrokes keeps its native text evidence and can reuse this path
    /// for a separately sourced supplementary mathematical candidate.
    /// Formula options bound model inference; rasterization time is recorded
    /// separately. No expected formula, OCR transcript, or network is involved.
    static func recognizeFormulaDrawing(_ drawing: StrokeDrawing,
        options: FormulaRecognitionOptions = .init(), modelDirectory: URL? = nil) async throws -> RecognitionResult {
        try Task.checkCancellation()
        RecognitionTrace.emit("drawing.validate", "begin")
        let source = try drawing.validated()
        RecognitionTrace.emit("drawing.validate", "end", details: ["strokes": String(source.strokes.count)])
        let options = try options.validated()
        #if os(macOS) && arch(arm64)
        guard #available(macOS 27.0, *) else { throw RecognitionError.unsupportedPlatform }
        let raster: FormulaDrawingRaster
        do {
            RecognitionTrace.emit("drawing.rasterization", "begin")
            raster = try await rasterizeFormulaDrawing(source)
            RecognitionTrace.emit("drawing.rasterization", "end")
        }
        catch {
            try Task.checkCancellation()
            if let recognized = error as? RecognitionError { throw recognized }
            throw RecognitionError.nativeFailure(RecognitionFailure(stage: "formula.drawing-rasterization",
                engineVersion: "PencilKit native drawing renderer", error: error))
        }
        try Task.checkCancellation()
        RecognitionTrace.emit("drawing.inference", "begin", details: ["imageBytes": String(raster.png.count)])
        var result = try await recognizeFormulaImage(raster.png, options: options, modelDirectory: modelDirectory)
        RecognitionTrace.emit("drawing.inference", "end")
        try Task.checkCancellation()
        result.source = "coreml-formula-drawing"
        result.sourceDrawing = source
        result.formulaDrawing = raster.evidence
        result.notes.append("The original pen samples were rasterized by PencilKit and proposed as LaTeX by the explicit Core ML formula backend. PKStrokeRecognizer was not called on this path. Review and correct the raw proposal before insertion or calculation.")
        return result
        #elseif os(Windows)
        return try await WindowsRecognition.shared.read(drawing: source, options: options)
        #else
        throw RecognitionError.unsupportedPlatform
        #endif
    }
}

#if os(macOS) && arch(arm64)
import AppKit
import CoreGraphics
import PencilKit
import ImageIO
import UniformTypeIdentifiers

struct FormulaDrawingRaster: Sendable {
    let png: Data
    let nativeDrawingData: Data
    let evidence: FormulaDrawingRasterization
}

/// The only context is local to this call. PencilKit's nonisolated(nonsending)
/// async draw inherits this actor while it uses the context; it is never shared
/// with another raster request. Core ML inference happens on its existing actor.
@available(macOS 27.0, *)
@MainActor
func rasterizeFormulaDrawing(_ drawing: StrokeDrawing) async throws -> FormulaDrawingRaster {
    let source = try drawing.validated()
    try Task.checkCancellation()
    let began = ProcessInfo.processInfo.systemUptime
    RecognitionTrace.emit("drawing.native", "begin")
    let native = try makeNativeStrokeDrawing(source)
    RecognitionTrace.emit("drawing.native", "end")
    RecognitionTrace.emit("drawing.archive", "begin")
    let archived = native.dataRepresentation()
    RecognitionTrace.emit("drawing.archive", "end", details: ["bytes": String(archived.count)])
    RecognitionTrace.emit("drawing.bounds", "begin")
    let bounds = native.bounds
    RecognitionTrace.emit("drawing.bounds", "end")
    guard !bounds.isNull, !bounds.isInfinite, bounds.width > 0, bounds.height > 0,
          [bounds.minX, bounds.minY, bounds.width, bounds.height].allSatisfy(\.isFinite) else {
        throw RecognitionError.invalidDrawing("PencilKit did not produce finite, visible drawing bounds.")
    }
    let padding: CGFloat = 12
    let rectangle = bounds.insetBy(dx: -padding, dy: -padding).integral
    let maximumSide = 2048
    let scale = min(4, CGFloat(maximumSide) / max(rectangle.width, rectangle.height))
    let width = min(maximumSide, max(1, Int((rectangle.width * scale).rounded(.up))))
    let height = min(maximumSide, max(1, Int((rectangle.height * scale).rounded(.up))))
    RecognitionTrace.emit("drawing.bitmap", "begin", details: ["width": String(width), "height": String(height)])
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: space,
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw FormulaRecognitionEngineError("Cannot allocate the bounded sRGB handwriting bitmap.")
    }
    RecognitionTrace.emit("drawing.bitmap", "end")
    let frame = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(frame)
    // PKDrawing.draw maps its drawing coordinates into the destination frame.
    // Keep the bitmap CTM unchanged: an additional caller-side vertical flip
    // inverted the archived Build55 handwriting PNG. Native tests compare pen
    // sample positions with actual PNG ink, independently of recognition text.
    let transform = context.ctm
    try Task.checkCancellation()
    RecognitionTrace.emit("drawing.render", "begin")
    await native.draw(in: context, frame: frame, from: rectangle, darkUserInterfaceStyle: false)
    RecognitionTrace.emit("drawing.render", "end")
    try Task.checkCancellation()
    guard let bitmap = context.makeImage(), let pixels = context.data else {
        throw FormulaRecognitionEngineError("PencilKit did not produce a readable native bitmap.")
    }
    RecognitionTrace.emit("drawing.png", "begin")
    let encoded = NSMutableData()
    guard let writer = CGImageDestinationCreateWithData(encoded, UTType.png.identifier as CFString, 1, nil) else {
        throw FormulaRecognitionEngineError("Cannot create the handwriting PNG encoder.")
    }
    CGImageDestinationAddImage(writer, bitmap, [kCGImagePropertyOrientation: 1] as CFDictionary)
    guard CGImageDestinationFinalize(writer) else {
        throw FormulaRecognitionEngineError("Cannot encode the native handwriting PNG.")
    }
    try Task.checkCancellation()
    let png = encoded as Data
    RecognitionTrace.emit("drawing.png", "end", details: ["bytes": String(png.count)])
    RecognitionTrace.emit("drawing.canonical-source", "begin")
    let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
    let canonical = try encoder.encode(source)
    RecognitionTrace.emit("drawing.canonical-source", "end")
    func recorded(_ rect: CGRect) -> RecognitionBounds {
        .init(x: Double(rect.minX), y: Double(rect.minY), width: Double(rect.width), height: Double(rect.height),
              unit: "points", origin: "topLeft")
    }
    let evidence = FormulaDrawingRasterization(
        sourceDrawingCanonicalSHA256: formulaDigest(canonical), sourceDrawingCanonicalByteCount: canonical.count,
        sourceDrawingEncoding: "Foundation JSONEncoder sortedKeys; not a hash of original imported file bytes",
        strokeIDs: source.strokes.map(\.id), strokeCount: source.strokes.count,
        pointCount: source.strokes.reduce(0) { $0 + $1.points.count },
        nativeDrawingByteCount: archived.count, nativeDrawingSHA256: formulaDigest(archived),
        drawingBounds: recorded(bounds), renderBounds: recorded(rectangle), paddingPoints: Double(padding),
        requestedScale: Double(scale), pixelWidth: width, pixelHeight: height, maximumPixelSide: maximumSide,
        colorSpace: "sRGB", background: "opaque white RGBA(255,255,255,255)", darkUserInterfaceStyle: false,
        contextTransform: [Double(transform.a), Double(transform.b), Double(transform.c), Double(transform.d), Double(transform.tx), Double(transform.ty)],
        pngByteCount: png.count, pngSHA256: formulaDigest(png),
        rgbaBytesSHA256: formulaDigest(Data(bytes: pixels, count: height * context.bytesPerRow)),
        nativeAPI: "PKDrawing.draw(in:frame:from:darkUserInterfaceStyle:)",
        elapsedMilliseconds: (ProcessInfo.processInfo.systemUptime - began) * 1000)
    return .init(png: png, nativeDrawingData: archived, evidence: evidence)
}
#endif
