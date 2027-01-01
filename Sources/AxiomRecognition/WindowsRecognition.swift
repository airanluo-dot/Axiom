#if os(Windows)
import Foundation
import AxiomMath
import CWindowsRecognition

/// One native CPU model session for this process. Input validation, decoding
/// byte tokens, region review and AST classification are shared with macOS.
actor WindowsRecognition {
    static let shared = WindowsRecognition()
    static var available: Bool { axiom_win_vision_installed() != 0 }

    private struct Observation: Decodable {
        var error: String?
        var text: String?
        var language: String?
        var formula: Prediction?
        var drawing: FormulaDrawingRasterization?
    }

    private struct Prediction: Decodable {
        var tokenIDs: [Int]
        var rawTokenStrings: [String]
        var termination: FormulaRecognitionTermination
        var modelName: String
        var modelRevision: String
        var modelLockSHA256: String
        var runtime: String
        var imageSHA256: String
        var preprocessing: FormulaImagePreprocessing
        var elapsedMilliseconds: Double
        var modelLoadMilliseconds: Double
        var preprocessingMilliseconds: Double
        var encoderMilliseconds: Double?
        var decoderStepMilliseconds: [Double]
        var repetitionPeriod: Int?
        var failure: String?
        var encoderCallAttempted: Bool
        var encoderCallCompleted: Bool

        func result(timeout: Double) throws -> FormulaRecognitionResult {
            guard tokenIDs.count == rawTokenStrings.count, tokenIDs.allSatisfy({ (0..<50_000).contains($0) }) else {
                throw FormulaRecognitionEngineError("Invalid decoder token vector.")
            }
            let ordinary = zip(tokenIDs, rawTokenStrings).compactMap { id, token in id >= 23 ? token : nil }
            let decoded = try FormulaByteTokenizer.decodeByteTokens(ordinary)
            let unexpected = tokenIDs.filter { $0 < 23 && $0 != 2 }
            var regions = FormulaImageReviewPolicy.regionSelectionReasons(in: decoded.text)
            if let boxes = preprocessing.separatedRegions, boxes.count >= 2 {
                regions.append("separated-ink-regions")
            }
            let within = elapsedMilliseconds < timeout * 1000
            let complete = termination == .endToken && tokenIDs.last == 2 && decoded.validUTF8 && !decoded.text.isEmpty &&
                within && unexpected.isEmpty && failure == nil && encoderCallCompleted
            let native = failure.map { RecognitionFailure(stage: "windows.formula", engineVersion: runtime,
                                                          error: FormulaRecognitionEngineError($0)) }
            return FormulaRecognitionResult(rawLaTeX: decoded.text, tokenIDs: tokenIDs, rawTokenStrings: rawTokenStrings,
                rawUTF8Valid: decoded.validUTF8, unexpectedSpecialTokenIDs: unexpected, termination: termination,
                isComplete: complete, requiresRegionSelection: !regions.isEmpty, regionSelectionReasons: regions,
                modelName: modelName, modelRevision: modelRevision, modelLockSHA256: modelLockSHA256, computeUnits: "cpuOnly",
                imageSHA256: imageSHA256, preprocessing: preprocessing, elapsedMilliseconds: elapsedMilliseconds,
                modelLoadMilliseconds: modelLoadMilliseconds, withinTimeBudget: within, preprocessingMilliseconds: preprocessingMilliseconds,
                encoderMilliseconds: encoderMilliseconds, encoderCallAttempted: encoderCallAttempted,
                encoderCallCompleted: encoderCallCompleted, decoderCallsAttempted: decoderStepMilliseconds.count,
                decoderStepMilliseconds: decoderStepMilliseconds, repetitionPeriod: repetitionPeriod, nativeFailure: native)
        }
    }

    func read(image: Data? = nil, drawing: StrokeDrawing? = nil, languages: [String] = [],
              options: FormulaRecognitionOptions? = nil) throws -> RecognitionResult {
        try Task.checkCancellation()
        guard Self.available else { throw RecognitionError.unsupportedPlatform }
        let data: Data
        if let drawing {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys,.withoutEscapingSlashes]
            data = try encoder.encode(drawing.validated())
        } else if let image { data = image }
        else { throw RecognitionError.invalidImage }
        guard !data.isEmpty, data.count <= 64 * 1024 * 1024 else { throw RecognitionError.invalidImage }
        let hints = String(decoding: try JSONEncoder().encode(languages), as: UTF8.self)
        let limit = try (options ?? .init()).validated()
        let result = data.withUnsafeBytes { bytes in
            hints.withCString { values in
                axiom_win_recognize(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count, drawing == nil ? 0 : 1,
                                    options == nil ? 0 : 1, Int32(limit.maxSteps), limit.timeoutSeconds, values)
            }
        }
        guard let result else { throw RecognitionError.unsupportedPlatform }
        defer { axiom_win_release_result(result) }
        try Task.checkCancellation()
        let output = try JSONDecoder().decode(Observation.self, from: Data(String(cString: result).utf8))
        if let problem = output.error { throw FormulaRecognitionEngineError(problem) }
        guard let options else {
            guard let text = output.text else { throw RecognitionError.invalidImage }
            let lines = text.split(separator: "\n").map { RecognitionLine(text: String($0)) }
            return .init(text: text, lines: lines, source: "windows-ocr", engineVersion: "Windows.Media.Ocr",
                         languageHints: languages, notes: ["Windows OCR · " + (output.language ?? "automatic") +
                             ". Plain text only. Check the transcription before using it."], imageByteCount: data.count,
                         recognitionLevel: "text")
        }
        guard let raw = output.formula else { throw FormulaRecognitionEngineError("No Windows model result.") }
        let prediction = try raw.result(timeout: options.timeoutSeconds)
        let source = drawing == nil ? "onnx-formula-image" : "onnx-formula-drawing"
        var notes = ["Review the original input and correct the proposal before insertion. This is local CPU inference.",
                     "The LaTeX is the unmodified byte-decoded proposal. A successful parse does not establish recognition accuracy."]
        if !prediction.isComplete { notes.append("Incomplete model output. Do not automatically adopt it.") }
        if prediction.requiresRegionSelection { notes.append("Select or correct a single mathematical region.") }
        if !languages.isEmpty { notes.append("The formula model does not apply text language hints.") }
        var candidates: [RecognitionLayoutCandidate] = []
        if prediction.isComplete, !prediction.requiresRegionSelection, let parsed = try? MathParser().parse(prediction.rawLaTeX) {
            var candidate = RecognitionLayoutCandidate(id: source + "-" + prediction.imageSHA256,
                kind: HandwritingFormulaRecovery.kind(of: parsed), expression: prediction.rawLaTeX, latex: prediction.rawLaTeX,
                bounds: .init(x: 0, y: 0, width: 1, height: 1, unit: "normalized", origin: "bottomLeft"),
                sourceTokenIDs: [], sourceObservationIndices: [],
                evidence: ["Complete single-region model output accepted by the shared expression parser."],
                limitations: ["Whole input only. No per-symbol location or confidence is available."],
                sourceStrokeIDs: drawing?.strokes.map(\.id), source: source, engineVersion: raw.runtime, heuristicVersion: "onnx-formula-ast-1")
            if let render = output.drawing { candidate.formulaEvidence = .init(formula: prediction, raster: render) }
            candidates.append(candidate)
        }
        return .init(text: prediction.rawLaTeX, lines: prediction.rawLaTeX.isEmpty ? [] : [.init(text: prediction.rawLaTeX)],
            source: source, engineVersion: raw.runtime, languageHints: languages, notes: notes, sourceDrawing: drawing,
            imageByteCount: output.drawing?.pngByteCount ?? data.count, layoutCandidates: candidates,
            recognitionLevel: "formula", formula: prediction, formulaDrawing: output.drawing)
    }
}
#endif
