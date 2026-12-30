#if os(macOS)
import Foundation
import Vision
import CoreML
import ImageIO

/// A real, offline recovery path through Vision's Swift API. It is attempted
/// only after an operating-system failure in the Objective-C accurate path.
/// Fast observations remain auxiliary layout evidence, never primary text.
@available(macOS 27.0, *)
enum ModernImageRecognition {
    static func recognize(_ data: Data, languages: [String], previousFailure: RecognitionFailure) async throws -> RecognitionResult {
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            throw RecognitionError.invalidImage
        }
        let orientationValue = (properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        let orientation = CGImagePropertyOrientation(rawValue: orientationValue) ?? .up
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = languages.isEmpty
        let version = engineVersion(request)
        let selected: [Locale.Language]
        do {
            selected = try selectLanguages(languages, supported: request.supportedRecognitionLanguages)
        } catch {
            throw nativeFailure(error, stage: "swift.accurate.configure", version: version, previous: [previousFailure],
                configuration: configuration(request, hints: languages))
        }
        if !selected.isEmpty { request.recognitionLanguages = selected }
        let observations: [RecognizedTextObservation]
        do {
            observations = try await request.perform(on: data, orientation: orientation)
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw error }
            throw nativeFailure(error, stage: "swift.accurate.perform", version: version, previous: [previousFailure],
                configuration: configuration(request, hints: languages))
        }
        try Task.checkCancellation()
        let lines = ordered(observations).compactMap(line)
        var notes = [
            "The legacy Vision accurate path failed; its actual attempted operations remain in nativeFailures.",
            "Primary text was returned by Vision.RecognizeTextRequest at accurate recognition level with language correction disabled.",
            "The actual Swift API revision is recorded in engineVersion. No model download or external recognition service is used.",
            "Bounds are normalized image coordinates with a bottomLeft origin. Recognition still requires user correction."
        ]
        var failures = [previousFailure]
        var layoutSource: RecognitionLayoutSource?
        var candidates: [RecognitionLayoutCandidate]?
        do {
            let layout = try await recognizeLayout(data, orientation: orientation, languages: selected)
            layoutSource = layout
            candidates = try MathLayoutRecognition.candidates(from: layout)
            notes.append("An independent Swift Vision fast pass supplies approximate character rectangles for optional layout proposals; it does not replace the accurate transcript.")
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw error }
            notes.append("The accurate transcript was retained, but optional character-layout proposals are unavailable: \(error.localizedDescription)")
            if case RecognitionError.nativeFailure(let failure) = error { failures.append(failure) }
        }
        try Task.checkCancellation()
        return RecognitionResult(text: lines.map(\.text).joined(separator: "\n"), lines: lines,
            source: "vision-image", engineVersion: version, languageHints: selected.map(\.minimalIdentifier), notes: notes,
            imageByteCount: data.count, layoutSource: layoutSource, layoutCandidates: candidates,
            nativeFailures: failures, recognitionLevel: "accurate", requestConfiguration: configuration(request, hints: languages))
    }

    private static func recognizeLayout(_ data: Data, orientation: CGImagePropertyOrientation,
                                        languages: [Locale.Language]) async throws -> RecognitionLayoutSource {
        try Task.checkCancellation()
        var request = RecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        // Vision only offers automatic language identification in accurate mode.
        request.automaticallyDetectsLanguage = false
        let version = engineVersion(request)
        let supported = request.supportedRecognitionLanguages
        for language in languages where !supported.contains(where: { $0.isEquivalent(to: language) }) {
            throw RecognitionError.unsupportedLanguage("\(language.minimalIdentifier) in Swift Vision's fast character-layout pass")
        }
        if !languages.isEmpty { request.recognitionLanguages = languages }
        let observations: [RecognizedTextObservation]
        do {
            observations = try await request.perform(on: data, orientation: orientation)
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw error }
            throw nativeFailure(error, stage: "swift.fast.perform", version: version,
                configuration: configuration(request, hints: languages.map(\.minimalIdentifier)))
        }
        try Task.checkCancellation()
        var lines: [RecognitionLine] = []
        var tokens: [RecognitionLayoutToken] = []
        var omitted = 0, unavailable = 0
        for observation in ordered(observations) {
            try Task.checkCancellation()
            guard let first = observation.topCandidates(1).first, let recognized = line(observation) else { continue }
            let lineIndex = lines.count
            lines.append(recognized)
            let text = first.string
            for index in text.indices where !text[index].isWhitespace {
                guard tokens.count < 2_048 else { omitted += 1; continue }
                let range = index..<text.index(after: index)
                guard let rectangle = first.boundingBox(for: range) else { unavailable += 1; continue }
                let box = rectangle.boundingBox.cgRect
                guard box.width > 0, box.height > 0 else { unavailable += 1; continue }
                let utf16 = NSRange(range, in: text)
                tokens.append(RecognitionLayoutToken(id: "swift-fast-\(lineIndex)-\(utf16.location)",
                    text: String(text[range]), observationIndex: lineIndex,
                    rangeLocation: utf16.location, rangeLength: utf16.length, bounds: bounds(box)))
            }
        }
        var notes = [
            "All token rectangles were returned by Swift Vision RecognizedText.boundingBox(for:) at fast recognition level.",
            "No character box is fabricated from a word rectangle; unavailable glyph geometry remains unavailable.",
            "Vision's character rectangles are approximate and only support reviewable geometric proposals, not certified mathematical transcription.",
            "Confidence describes complete OCR observations, not individual glyphs or the correctness of a layout candidate.",
            "Only recognized rule, root, or bracket glyphs can supply those structures; unrecognized strokes are not inferred from image pixels."
        ]
        notes.append("The fast layout request uses languages \(request.recognitionLanguages.map(\.minimalIdentifier).joined(separator: ", ")); it does not perform automatic language detection.")
        if omitted > 0 { notes.append("\(omitted) glyphs exceeded the 2048-token layout budget. Complete OCR observations remain available.") }
        if unavailable > 0 { notes.append("Vision supplied no usable character rectangle for \(unavailable) glyphs; they remain in the observations.") }
        return RecognitionLayoutSource(engineVersion: version, recognitionLevel: "fast", observations: lines, tokens: tokens, notes: notes)
    }

    private static func ordered(_ observations: [RecognizedTextObservation]) -> [RecognizedTextObservation] {
        observations.sorted {
            let first = $0.boundingBox.cgRect, second = $1.boundingBox.cgRect
            if first.midY != second.midY { return first.midY > second.midY }
            return first.minX < second.minX
        }
    }

    private static func line(_ observation: RecognizedTextObservation) -> RecognitionLine? {
        let candidates = observation.topCandidates(3)
        guard let first = candidates.first else { return nil }
        return RecognitionLine(text: first.string, confidence: Double(first.confidence),
            bounds: bounds(observation.boundingBox.cgRect), alternatives: candidates.dropFirst().map(\.string))
    }

    private static func bounds(_ box: CGRect) -> RecognitionBounds {
        RecognitionBounds(x: Double(box.minX), y: Double(box.minY), width: Double(box.width), height: Double(box.height),
            unit: "normalized", origin: "bottomLeft")
    }

    private static func selectLanguages(_ hints: [String], supported: [Locale.Language]) throws -> [Locale.Language] {
        try hints.map { hint in
            let language = Locale.Language(identifier: hint)
            if let exact = supported.first(where: { $0.isEquivalent(to: language) }) { return exact }
            if let code = language.languageCode,
               let compatible = supported.first(where: { $0.languageCode == code && (language.script == nil || $0.script == language.script) }) {
                return compatible
            }
            throw RecognitionError.unsupportedLanguage(hint)
        }
    }

    private static func engineVersion(_ request: RecognizeTextRequest) -> String {
        "Vision.RecognizeTextRequest \(String(describing: request.revision))"
    }

    private static func configuration(_ request: RecognizeTextRequest, hints: [String]) -> RecognitionRequestConfiguration {
        RecognitionRequestConfiguration(recognitionLevel: request.recognitionLevel == .accurate ? "accurate" : "fast",
            supportedRevisions: RecognizeTextRequest.supportedRevisions.map { String(describing: $0) },
            languageHints: hints, recognitionLanguages: request.recognitionLanguages.map(\.minimalIdentifier),
            supportedRecognitionLanguages: request.supportedRecognitionLanguages.map(\.minimalIdentifier),
            automaticallyDetectsLanguage: request.automaticallyDetectsLanguage,
            usesLanguageCorrection: request.usesLanguageCorrection)
    }

    private static func nativeFailure(_ error: any Error, stage: String, version: String,
                                      previous: [RecognitionFailure] = [], configuration: RecognitionRequestConfiguration? = nil) -> RecognitionError {
        let devices = MLComputeDevice.allComputeDevices.map { device -> String in
            switch device {
            case .cpu: return "cpu"
            case .gpu: return "gpu"
            case .neuralEngine: return "neuralEngine"
            @unknown default: return "unknown"
            }
        }
        var failure = RecognitionFailure(stage: stage, engineVersion: version, error: error, availableComputeDevices: devices)
        failure.previousAttempts = previous.isEmpty ? nil : previous
        failure.requestConfiguration = configuration
        return .nativeFailure(failure)
    }
}
#endif
