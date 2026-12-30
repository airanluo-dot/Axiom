import Foundation
#if os(macOS)
import AppKit
import Vision
import CoreML
import PencilKit
import ImageIO
#endif

public enum AxiomRecognitionEngine {
    public static var isAvailable: Bool {
        #if os(macOS)
        if #available(macOS 27.0, *) { return true }
        #endif
        return false
    }

    public static func recognizeImage(_ data: Data, languages: [String] = []) async throws -> RecognitionResult {
        #if os(macOS)
        guard #available(macOS 27.0, *) else { throw RecognitionError.unsupportedPlatform }
        guard !data.isEmpty else { throw RecognitionError.invalidImage }
        guard data.count <= 64 * 1024 * 1024 else { throw RecognitionError.resourceLimit("Recognition images must be at most 64 MiB") }
        let operation = ImageRecognitionOperation(data: data, languages: languages)
        let worker = Task.detached(priority: .userInitiated) {
            try autoreleasepool { try operation.perform() }
        }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            do {
                let result = try await worker.value
                try Task.checkCancellation()
                return result
            } catch {
                try Task.checkCancellation()
                guard case RecognitionError.nativeFailure(let failure) = error else { throw error }
                // Try the current Swift-native Vision interface only after the
                // legacy accurate request and its supported CPU retry fail.
                // It retains its own actual revision, quality and observations.
                do {
                    return try await ModernImageRecognition.recognize(data, languages: languages, previousFailure: failure)
                } catch {
                    try Task.checkCancellation()
                    guard case RecognitionError.nativeFailure(let modernFailure) = error else { throw error }
                    let recovery = Task.detached(priority: .userInitiated) {
                        try autoreleasepool { try operation.recover(previousFailure: modernFailure) }
                    }
                    return try await withTaskCancellationHandler {
                        let result = try await recovery.value
                        try Task.checkCancellation()
                        return result
                    } onCancel: {
                        operation.cancel()
                        recovery.cancel()
                    }
                }
            }
        } onCancel: {
            operation.cancel()
            worker.cancel()
        }
        #else
        throw RecognitionError.unsupportedPlatform
        #endif
    }

    public static func recognizeStrokes(_ drawing: StrokeDrawing, languages: [String] = []) async throws -> RecognitionResult {
        #if os(macOS)
        guard #available(macOS 27.0, *) else { throw RecognitionError.unsupportedPlatform }
        let source = try drawing.validated()
        try Task.checkCancellation()
        let available = PKStrokeRecognizer.supportedLanguages
        let hints = languages.map { Locale.Language(identifier: $0) }
        for (index, hint) in hints.enumerated() {
            guard available.contains(hint) || available.contains(where: { $0.languageCode == hint.languageCode }) else {
                throw RecognitionError.unsupportedLanguage(languages[index])
            }
        }
        let recognizer = PKStrokeRecognizer(preferredLanguages: hints.isEmpty ? nil : hints)
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let native = makeDrawing(source)
            await recognizer.updateDrawing(native)
            try Task.checkCancellation()
            let text = await recognizer.recognizedText(strokeIDs: nil) ?? ""
            try Task.checkCancellation()
            let points = source.strokes.flatMap(\.points)
            let xMin = points.map(\.x).min() ?? 0, xMax = points.map(\.x).max() ?? 0
            let yMin = points.map(\.y).min() ?? 0, yMax = points.map(\.y).max() ?? 0
            let bounds = RecognitionBounds(x: xMin, y: yMin, width: xMax - xMin, height: yMax - yMin, unit: "points", origin: "topLeft")
            let lines = text.isEmpty ? [] : [RecognitionLine(text: text, bounds: bounds)]
            return RecognitionResult(text: text, lines: lines, source: "pencilkit-strokes",
                                     engineVersion: "PencilKit.PKStrokeRecognizer \(PKStrokeRecognizer.recognitionVersion)",
                                     languageHints: languages, notes: [
                                        "On-device handwriting text recognition; no mathematical layout correctness is certified.",
                                        "PencilKit exposes one most-likely text interpretation, not character confidence or line geometry.",
                                        "The original point samples are retained in sourceDrawing. Ink width and unmeasured stylus properties use rendering defaults."
                                     ], sourceDrawing: source)
        }
        return try await withTaskCancellationHandler {
            let result = try await worker.value
            try Task.checkCancellation()
            return result
        } onCancel: { worker.cancel() }
        #else
        throw RecognitionError.unsupportedPlatform
        #endif
    }
}

#if os(macOS)
@available(macOS 27.0, *)
private func makeDrawing(_ drawing: StrokeDrawing) -> PKDrawing {
    let ink = PKInk(.pen, color: .black)
    return PKDrawing(strokes: drawing.strokes.map { source in
        let points = source.points
        func nativePoint(_ location: CGPoint, time: Double, sample: RecognitionPoint) -> PKStrokePoint {
            PKStrokePoint(location: location, timeOffset: time, size: CGSize(width: 2.5, height: 2.5),
                          opacity: 1, force: CGFloat(sample.force ?? 1), azimuth: CGFloat(sample.azimuth ?? 0),
                          altitude: CGFloat(sample.altitude ?? .pi / 2))
        }
        let createdAt = source.createdAt ?? Date(timeIntervalSince1970: 0)
        let path: PKStrokePath
        if points.count == 1, let point = points.first {
            path = PKStrokePath(controlPoints: [nativePoint(CGPoint(x: point.x, y: point.y), time: point.time, sample: point)], creationDate: createdAt)
        } else {
            let bezier = CGMutablePath()
            bezier.move(to: CGPoint(x: points[0].x, y: points[0].y))
            for point in points.dropFirst() { bezier.addLine(to: CGPoint(x: point.x, y: point.y)) }
            path = PKStrokePath(bezierPath: bezier, creationDate: createdAt) { converted in
                let sample = points[min(points.count - 1, max(0, converted.bezierSegmentIndex))]
                let fraction = Double(converted.index) / Double(max(1, converted.pointCount - 1))
                let time = points[0].time + fraction * ((points.last?.time ?? 0) - points[0].time)
                return nativePoint(converted.location, time: time, sample: sample)
            }
        }
        return PKStroke(ink: ink, path: path, transform: .identity, mask: nil, randomSeed: 0,
                        id: source.id, renderGroupID: nil, renderState: nil)
    })
}

/// VNRequest is confined to one worker except for its documented cancel method.
private final class ImageRecognitionOperation: @unchecked Sendable {
    private let data: Data
    private let languages: [String]
    private let lock = NSLock()
    private var cancelled = false
    private var request: VNRecognizeTextRequest?
    // The dictionary belongs to the single request worker. Each record has its
    // own lock because Vision invokes completion on a framework-owned queue.
    private var completionRecords: [ObjectIdentifier: NativeRequestCompletion] = [:]
    private var supportedLanguages: [ObjectIdentifier: [String]] = [:]
    private struct ImageInput {
        let image: CGImage
        let orientation: CGImagePropertyOrientation
    }
    // The initial worker finishes before a recovery worker starts. The same
    // decoded pixels and original EXIF orientation survive both workers.
    private var input: ImageInput?
    private var initialRevision: Int?
    init(data: Data, languages: [String]) { self.data = data; self.languages = languages }

    func cancel() {
        lock.lock()
        cancelled = true
        let active = request
        lock.unlock()
        active?.cancel()
    }

    private func checkCancellation() throws {
        lock.lock()
        let value = cancelled
        lock.unlock()
        if value { throw CancellationError() }
        try Task.checkCancellation()
    }

    func perform() throws -> RecognitionResult {
        try checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
              width.doubleValue > 0, height.doubleValue > 0 else { throw RecognitionError.invalidImage }
        guard width.doubleValue <= 32_768, height.doubleValue <= 32_768,
              width.doubleValue * height.doubleValue <= 80_000_000 else {
            throw RecognitionError.resourceLimit("Recognition images must be at most 80 megapixels with each side at most 32768 pixels")
        }
        let orientationValue = (properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        let orientation = CGImagePropertyOrientation(rawValue: orientationValue) ?? .up
        // Decode once after validating the pixel budget, and give both Vision
        // passes the same concrete image and original EXIF orientation.
        guard let image = CGImageSourceCreateImageAtIndex(source, 0,
            [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { throw RecognitionError.invalidImage }
        let input = ImageInput(image: image, orientation: orientation)
        self.input = input
        try checkCancellation()
        return try recognize(input, revision: nil)
    }

    /// A model execution failure may leave an older accurate algorithm usable.
    /// Only runtime-advertised revisions are eligible, at most two. A skipped
    /// language configuration remains a diagnostic, never a fabricated native
    /// failure or a transcript from an unrequested language.
    func recover(previousFailure: RecognitionFailure) throws -> RecognitionResult {
        try checkCancellation()
        guard let input, let initialRevision else { throw RecognitionError.nativeFailure(previousFailure) }
        let supported = Array(VNRecognizeTextRequest.supportedRevisions)
        let alternatives = RecognitionRecoveryPolicy.alternativeRevisions(supported: supported, failedRevision: initialRevision)
        var failure = previousFailure
        var notes = ["Vision advertises request revisions: \(supported.map { String($0) }.joined(separator: ", ")). Recovery is limited to two earlier supported revisions and retains accurate recognition level."]
        if alternatives.isEmpty { notes.append("No earlier supported revision is available; no alternate model was executed.") }
        for revision in alternatives {
            try checkCancellation()
            do {
                return try recognize(input, revision: revision, previousFailures: [failure], recoveryNotes: notes)
            } catch RecognitionError.unsupportedLanguage(let language) {
                notes.append("Vision revision \(revision) was not executed: \(language). The requested languages were not replaced.")
                if let request, let available = supportedLanguages[ObjectIdentifier(request)] {
                    notes.append("Revision \(revision) reports these accurate languages: \(available.joined(separator: ", ")).")
                }
            } catch {
                try checkCancellation()
                guard case RecognitionError.nativeFailure(var next) = error else { throw error }
                next.previousAttempts = [failure] + (next.previousAttempts ?? [])
                failure = next
            }
        }
        try checkCancellation()
        failure.recoveryNotes = (failure.recoveryNotes ?? []) + notes
        throw RecognitionError.nativeFailure(failure)
    }

    private func recognize(_ input: ImageInput, revision: Int?, previousFailures: [RecognitionFailure] = [],
                           recoveryNotes: [String] = []) throws -> RecognitionResult {
        try checkCancellation()
        let stage = revision.map { "accurate.revision\($0)" } ?? "accurate"
        let operation = makeRequest(stage: stage)
        if let revision { operation.revision = revision }
        else { initialRevision = operation.revision }
        // Keeping the active request here also permits cancellation during a
        // capability query, before the image handler starts its work.
        try activate(operation)
        operation.recognitionLevel = .accurate
        operation.usesLanguageCorrection = false
        operation.automaticallyDetectsLanguage = languages.isEmpty && operation.revision >= VNRecognizeTextRequestRevision3
        let supported = try checked(stage: stage + ".supportedRecognitionLanguages", operation: operation) {
            try operation.supportedRecognitionLanguages()
        }
        supportedLanguages[ObjectIdentifier(operation)] = supported
        let selected = try RecognitionRecoveryPolicy.selectedLanguages(languages, supported: supported)
        try RecognitionRecoveryPolicy.validateLegacyLanguageGroup(selected, revision: operation.revision)
        if !selected.isEmpty { operation.recognitionLanguages = selected }
        let primary = try performPass(operation, image: input.image, orientation: input.orientation, stage: stage)
        try checkCancellation()
        // A strict ordering avoids inconsistent pairwise "same row" comparisons.
        // The original rectangles remain available for callers to review spatial layout.
        let observations = (primary.operation.results ?? []).sorted {
            if $0.boundingBox.midY != $1.boundingBox.midY { return $0.boundingBox.midY > $1.boundingBox.midY }
            return $0.boundingBox.minX < $1.boundingBox.minX
        }
        let lines = observations.compactMap { observation -> RecognitionLine? in
            let candidates = observation.topCandidates(3)
            guard let first = candidates.first else { return nil }
            let bounds = observation.boundingBox
            return RecognitionLine(text: first.string, confidence: Double(first.confidence),
                                   bounds: RecognitionBounds(x: Double(bounds.minX), y: Double(bounds.minY), width: Double(bounds.width), height: Double(bounds.height),
                                                             unit: "normalized", origin: "bottomLeft"),
                                   alternatives: candidates.dropFirst().map(\.string))
        }
        var notes = [
            "On-device text recognition with language correction disabled.",
            "The primary text and its word-level rectangles come from Vision's accurate pass.",
            "Bounds are normalized image coordinates with a bottomLeft origin."
        ] + recoveryNotes + primary.notes
        if revision != nil {
            let languageMode = primary.operation.automaticallyDetectsLanguage ? "automatic language identification" : "explicit languages \(selected.joined(separator: ", "))"
            notes.append("A previous accurate model failed. The completed accurate request uses the earlier runtime-supported revision \(primary.operation.revision), with \(languageMode). Its output is not presented as revision \(initialRevision ?? primary.operation.revision) recognition.")
        }
        var nativeFailures = previousFailures + primary.failures
        var layoutSource: RecognitionLayoutSource?
        var layoutCandidates: [RecognitionLayoutCandidate]?
        do {
            let auxiliary = try recognizeLayout(image: input.image, orientation: input.orientation,
                selectedLanguages: selected, revision: primary.operation.revision)
            layoutSource = auxiliary.source
            nativeFailures += auxiliary.failures
            layoutCandidates = try MathLayoutRecognition.candidates(from: auxiliary.source)
            notes.append("An independent fast pass supplies approximate character rectangles for optional geometric layout proposals. Its text never replaces the primary text automatically.")
        } catch {
            try checkCancellation()
            notes.append("The primary text was retained, but optional layout proposals are unavailable: \(error.localizedDescription)")
            if case RecognitionError.nativeFailure(let failure) = error { nativeFailures.append(failure) }
        }
        try checkCancellation()
        return RecognitionResult(text: lines.map(\.text).joined(separator: "\n"), lines: lines, source: "vision-image",
                                 engineVersion: "Vision.VNRecognizeTextRequest revision \(primary.operation.revision)",
                                 languageHints: selected, notes: notes, imageByteCount: data.count,
                                 layoutSource: layoutSource, layoutCandidates: layoutCandidates,
                                 nativeFailures: nativeFailures.isEmpty ? nil : nativeFailures,
                                 recognitionLevel: "accurate", requestConfiguration: configuration(for: primary.operation))
    }

    private struct TextPass {
        let operation: VNRecognizeTextRequest
        let failures: [RecognitionFailure]
        let notes: [String]
    }

    /// Retry the same model/revision and recognition level only after a real
    /// operating-system execution failure. CPU is assigned only when Vision
    /// advertises it for every stage of this request; no unavailable device or
    /// lower-accuracy model is substituted. Each attempt uses a fresh handler.
    private func performPass(_ operation: VNRecognizeTextRequest, image: CGImage,
                             orientation: CGImagePropertyOrientation, stage: String) throws -> TextPass {
        try activate(operation)
        do {
            let handler = VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:])
            try checked(stage: stage + ".perform", operation: operation) { try handler.perform([operation]) }
            try checkCompletion(operation)
            try checkCancellation()
            return TextPass(operation: operation, failures: [], notes: [])
        } catch {
            try checkCancellation()
            guard case RecognitionError.nativeFailure(var initial) = error else { throw error }
            let retry = makeRequest(stage: stage + ".cpu")
            retry.revision = operation.revision
            retry.recognitionLevel = operation.recognitionLevel
            retry.recognitionLanguages = operation.recognitionLanguages
            retry.automaticallyDetectsLanguage = operation.automaticallyDetectsLanguage
            retry.usesLanguageCorrection = operation.usesLanguageCorrection
            retry.customWords = operation.customWords
            retry.minimumTextHeight = operation.minimumTextHeight
            retry.regionOfInterest = operation.regionOfInterest
            retry.preferBackgroundProcessing = operation.preferBackgroundProcessing
            supportedLanguages[ObjectIdentifier(retry)] = supportedLanguages[ObjectIdentifier(operation)]

            let supported: [VNComputeStage: [MLComputeDevice]]
            do {
                supported = try checked(stage: stage + ".cpuConfiguration", operation: retry) {
                    try retry.supportedComputeStageDevices
                }
            } catch {
                try checkCancellation()
                if case RecognitionError.nativeFailure(var failure) = error {
                    failure.previousAttempts = [initial]
                    throw RecognitionError.nativeFailure(failure)
                }
                throw error
            }
            let capabilities = Dictionary(uniqueKeysWithValues: supported.map { entry in
                (entry.key.rawValue, entry.value.map(Self.deviceName))
            })
            initial.supportedComputeDevices = capabilities
            var assignments: [VNComputeStage: MLComputeDevice] = [:]
            for (computeStage, devices) in supported {
                if let cpu = devices.first(where: { if case .cpu = $0 { return true }; return false }) {
                    assignments[computeStage] = cpu
                }
            }
            guard !supported.isEmpty, assignments.count == supported.count else {
                initial.recoveryNotes = ["No retry was performed because Vision did not advertise a CPU device for every request stage."]
                throw RecognitionError.nativeFailure(initial)
            }
            try checkCancellation()
            for (computeStage, device) in assignments { retry.setComputeDevice(device, for: computeStage) }
            let requested = Dictionary(uniqueKeysWithValues: assignments.keys.map { ($0.rawValue, "cpu") })
            try activate(retry)
            do {
                let handler = VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:])
                try checked(stage: stage + ".cpu.perform", operation: retry) { try handler.perform([retry]) }
                try checkCompletion(retry)
                try checkCancellation()
                let stages = requested.keys.sorted().joined(separator: ", ")
                return TextPass(operation: retry, failures: [initial], notes: [
                    "The Vision request with automatic compute selection failed during \(stage).perform; that actual failure is retained in nativeFailures.",
                    "The same Vision revision and \(configuration(for: retry).recognitionLevel) recognition level completed after explicit CPU assignment to supported stages: \(stages)."
                ])
            } catch {
                try checkCancellation()
                if case RecognitionError.nativeFailure(var failure) = error {
                    failure.supportedComputeDevices = capabilities
                    failure.requestedComputeDevices = requested
                    failure.previousAttempts = [initial]
                    throw RecognitionError.nativeFailure(failure)
                }
                throw error
            }
        }
    }

    private func activate(_ operation: VNRecognizeTextRequest) throws {
        lock.lock()
        request = operation
        let alreadyCancelled = cancelled
        lock.unlock()
        if alreadyCancelled { operation.cancel(); throw CancellationError() }
        try checkCancellation()
    }

    private func checked<T>(stage: String, operation: VNRecognizeTextRequest, _ action: () throws -> T) throws -> T {
        do { return try action() }
        catch {
            // Cancellation must retain its cancellation semantics instead of
            // turning into an engine failure after VNRequest.cancel().
            try checkCancellation()
            if error is CancellationError { throw error }
            let devices = MLComputeDevice.allComputeDevices.map(Self.deviceName)
            var failure = RecognitionFailure(stage: stage,
                engineVersion: "Vision.VNRecognizeTextRequest revision \(operation.revision)",
                error: error, availableComputeDevices: devices)
            failure.requestConfiguration = configuration(for: operation)
            if let record = completionRecords[ObjectIdentifier(operation)] {
                let snapshot = record.snapshot()
                failure.requestCompletionCount = snapshot.count
                failure.requestCompletionErrors = snapshot.errors.isEmpty ? nil : snapshot.errors
            }
            throw RecognitionError.nativeFailure(failure)
        }
    }

    private func makeRequest(stage: String) -> VNRecognizeTextRequest {
        let record = NativeRequestCompletion(stage: stage)
        let request = VNRecognizeTextRequest { completed, error in record.record(completed, error: error) }
        completionRecords[ObjectIdentifier(request)] = record
        supportedLanguages.removeValue(forKey: ObjectIdentifier(request))
        return request
    }

    private func checkCompletion(_ operation: VNRecognizeTextRequest) throws {
        try checkCancellation()
        guard let record = completionRecords[ObjectIdentifier(operation)] else { return }
        let snapshot = record.snapshot()
        if var failure = snapshot.errors.first {
            failure.requestCompletionCount = snapshot.count
            failure.requestConfiguration = configuration(for: operation)
            throw RecognitionError.nativeFailure(failure)
        }
    }

    private func configuration(for operation: VNRecognizeTextRequest) -> RecognitionRequestConfiguration {
        RecognitionRequestConfiguration(recognitionLevel: operation.recognitionLevel == .accurate ? "accurate" : "fast",
            supportedRevisions: VNRecognizeTextRequest.supportedRevisions.map { String($0) }, languageHints: languages,
            recognitionLanguages: operation.recognitionLanguages,
            supportedRecognitionLanguages: supportedLanguages[ObjectIdentifier(operation)],
            automaticallyDetectsLanguage: operation.automaticallyDetectsLanguage,
            usesLanguageCorrection: operation.usesLanguageCorrection)
    }

    private static func deviceName(_ device: MLComputeDevice) -> String {
        switch device {
        case .cpu: return "cpu"
        case .gpu: return "gpu"
        case .neuralEngine: return "neuralEngine"
        @unknown default: return "unknown"
        }
    }

    private func recognizeLayout(image: CGImage, orientation: CGImagePropertyOrientation,
                                 selectedLanguages: [String], revision: Int) throws -> (source: RecognitionLayoutSource, failures: [RecognitionFailure]) {
        try checkCancellation()
        let operation = makeRequest(stage: "fast")
        operation.revision = revision
        operation.recognitionLevel = .fast
        operation.usesLanguageCorrection = false
        // Automatic language identification is an accurate-only feature.
        operation.automaticallyDetectsLanguage = false
        let supported = try checked(stage: "fast.supportedRecognitionLanguages", operation: operation) {
            try operation.supportedRecognitionLanguages()
        }
        supportedLanguages[ObjectIdentifier(operation)] = supported
        for language in selectedLanguages where !supported.contains(where: { $0.caseInsensitiveCompare(language) == .orderedSame }) {
            throw RecognitionError.unsupportedLanguage("\(language) in Vision's fast character-layout pass")
        }
        if !selectedLanguages.isEmpty { operation.recognitionLanguages = selectedLanguages }
        let pass = try performPass(operation, image: image, orientation: orientation, stage: "fast")
        try checkCancellation()
        let observations = (pass.operation.results ?? []).sorted {
            if $0.boundingBox.midY != $1.boundingBox.midY { return $0.boundingBox.midY > $1.boundingBox.midY }
            return $0.boundingBox.minX < $1.boundingBox.minX
        }
        var lines: [RecognitionLine] = []
        var tokens: [RecognitionLayoutToken] = []
        var omitted = 0
        var unavailable = 0
        for observation in observations {
            try checkCancellation()
            let alternatives = observation.topCandidates(3)
            guard let first = alternatives.first else { continue }
            let lineIndex = lines.count
            let box = observation.boundingBox
            lines.append(RecognitionLine(text: first.string, confidence: Double(first.confidence),
                bounds: RecognitionBounds(x: Double(box.minX), y: Double(box.minY), width: Double(box.width), height: Double(box.height), unit: "normalized", origin: "bottomLeft"),
                alternatives: alternatives.dropFirst().map(\.string)))
            let text = first.string
            for index in text.indices where !text[index].isWhitespace {
                guard tokens.count < 2_048 else { omitted += 1; continue }
                let range = index..<text.index(after: index)
                let rectangle: VNRectangleObservation?
                do { rectangle = try first.boundingBox(for: range) }
                catch { unavailable += 1; continue }
                guard let rectangle, rectangle.boundingBox.width > 0, rectangle.boundingBox.height > 0 else { unavailable += 1; continue }
                let bounds = rectangle.boundingBox
                let utf16 = NSRange(range, in: text)
                tokens.append(RecognitionLayoutToken(id: "fast-\(lineIndex)-\(utf16.location)", text: String(text[range]),
                    observationIndex: lineIndex, rangeLocation: utf16.location, rangeLength: utf16.length,
                    bounds: RecognitionBounds(x: Double(bounds.minX), y: Double(bounds.minY), width: Double(bounds.width), height: Double(bounds.height), unit: "normalized", origin: "bottomLeft")))
            }
        }
        var notes = ["All token rectangles were returned by Vision.boundingBox(for:) at fast recognition level; no rectangle was fabricated by splitting a word box.",
                     "Vision character rectangles are approximate. They are used only to propose reviewable relationships, never to assert correct mathematical transcription.",
                     "Confidence values belong to complete OCR observations, not individual glyphs or layout candidates.",
                     "Only recognized rule, root, or bracket glyphs can supply those structures; unrecognized strokes are not inferred from the image pixels."]
        notes.append("The fast layout pass used revision \(pass.operation.revision) with languages \(pass.operation.recognitionLanguages.joined(separator: ", ")); it does not perform automatic language detection.")
        notes += pass.notes
        if omitted > 0 { notes.append("\(omitted) glyphs exceeded the 2048-token layout budget. The complete OCR observations are retained; proposals cover only retained tokens.") }
        if unavailable > 0 { notes.append("Vision supplied no usable character rectangle for \(unavailable) glyphs; they remain in the source observations but cannot participate in layout proposals.") }
        let source = RecognitionLayoutSource(engineVersion: "Vision.VNRecognizeTextRequest revision \(pass.operation.revision)", recognitionLevel: "fast",
            observations: lines, tokens: tokens, notes: notes)
        return (source, pass.failures)
    }
}

private final class NativeRequestCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private let stage: String
    private var count = 0
    private var errors: [RecognitionFailure] = []
    init(stage: String) { self.stage = stage }

    func record(_ request: VNRequest, error: (any Error)?) {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        if let error, errors.count < 8 {
            errors.append(RecognitionFailure(stage: stage + ".completion",
                engineVersion: "Vision.VNRecognizeTextRequest revision \(request.revision)", error: error))
        }
    }

    func snapshot() -> (count: Int, errors: [RecognitionFailure]) {
        lock.lock()
        defer { lock.unlock() }
        return (count, errors)
    }
}
#endif
