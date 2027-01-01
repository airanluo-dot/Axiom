import Foundation

public extension AxiomRecognitionEngine {
    /// Explicit image-to-LaTeX recognition. Ordinary text recognition continues
    /// to use recognizeImage(_:languages:). This never evaluates its proposal.
    ///
    /// modelDirectory is for an already compiled, verified local model pack.
    /// Packaged App/CLI/MCP discover the same Contents/Resources directory.
    static func recognizeFormulaImage(_ data: Data, options: FormulaRecognitionOptions = .init(),
                                      modelDirectory: URL? = nil) async throws -> RecognitionResult {
        try Task.checkCancellation()
        let options = try options.validated()
        guard !data.isEmpty else { throw RecognitionError.invalidImage }
        guard data.count <= 64 * 1024 * 1024 else {
            throw RecognitionError.resourceLimit("Recognition images must be at most 64 MiB.")
        }
        #if os(macOS) && arch(arm64)
        guard #available(macOS 27.0, *) else { throw RecognitionError.unsupportedPlatform }
        let result = try await CoreMLFormulaRecognition.shared.recognize(data, options: options, modelDirectory: modelDirectory)
        try Task.checkCancellation()
        return result
        #elseif os(Windows)
        return try await WindowsRecognition.shared.read(image: data, options: options)
        #else
        throw RecognitionError.unsupportedPlatform
        #endif
    }
}

#if os(macOS) && arch(arm64)
import CoreML

/// Model creation and every prediction stay on this actor. The method has no
/// suspension point, so cached models cannot be used by overlapping requests.
/// Each image receives a new, zero-initialized MLState.
@available(macOS 27.0, *)
private actor CoreMLFormulaRecognition {
    static let shared = CoreMLFormulaRecognition()

    private struct Models {
        let resources: FormulaModelResources
        let encoder: MLModel
        let decoder: MLModel
    }
    private var cached: Models?

    private func models(in directory: URL) throws -> Models {
        if let cached, cached.resources.directory == directory { return cached }
        RecognitionTrace.emit("formula.resources", "begin")
        let resources = try FormulaModelResources(directory: directory)
        RecognitionTrace.emit("formula.resources", "end")
        try Task.checkCancellation()
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        RecognitionTrace.emit("formula.load-encoder", "begin")
        let encoder = try MLModel(contentsOf: directory.appendingPathComponent("encoder.mlmodelc"), configuration: configuration)
        RecognitionTrace.emit("formula.load-encoder", "end")
        try Task.checkCancellation()
        RecognitionTrace.emit("formula.load-decoder", "begin")
        let decoder = try MLModel(contentsOf: directory.appendingPathComponent("decoder.mlmodelc"), configuration: configuration)
        RecognitionTrace.emit("formula.load-decoder", "end")
        try Task.checkCancellation()
        try checkFormulaModelInterface(encoder, expected: resources.interfaces["encoder"]!, name: "encoder")
        try checkFormulaModelInterface(decoder, expected: resources.interfaces["decoder"]!, name: "decoder")
        let result = Models(resources: resources, encoder: encoder, decoder: decoder)
        cached = result
        return result
    }

    func recognize(_ data: Data, options: FormulaRecognitionOptions, modelDirectory: URL?) throws -> RecognitionResult {
        try Task.checkCancellation()
        let began = ProcessInfo.processInfo.systemUptime
        func milliseconds(since start: TimeInterval) -> Double { (ProcessInfo.processInfo.systemUptime - start) * 1000 }
        let imageSHA256 = formulaDigest(data)
        let loadBegan = ProcessInfo.processInfo.systemUptime
        let loaded: Models
        do {
            RecognitionTrace.emit("formula.locate", "begin")
            let directory = try FormulaModelResources.locate(explicit: modelDirectory)
            RecognitionTrace.emit("formula.locate", "end")
            loaded = try models(in: directory)
        } catch {
            try Task.checkCancellation()
            throw RecognitionError.nativeFailure(RecognitionFailure(stage: "formula.load-local-model",
                engineVersion: FormulaModelIdentity.engineVersion, error: error))
        }
        let modelLoadTime = milliseconds(since: loadBegan)
        let configuration = loaded.resources.configuration
        let tokenizer = loaded.resources.tokenizer
        var ids: [Int] = [], stepTimes: [Double] = []
        var termination = FormulaRecognitionTermination.error
        var preparation: FormulaImagePreprocessing?
        var preprocessingTime: Double?, encoderTime: Double?, repetitionPeriod: Int?
        var failure: RecognitionFailure?
        var encoderAttempted = false, encoderCompleted = false, decoderAttempted = 0
        var phase = "formula.preprocess"
        do {
            let preparationStart = ProcessInfo.processInfo.systemUptime
            RecognitionTrace.emit("formula.preprocess", "begin")
            let input = try prepareFormulaImage(data, configuration: configuration.picture)
            RecognitionTrace.emit("formula.preprocess", "end")
            preparation = input.evidence
            preprocessingTime = milliseconds(since: preparationStart)
            try Task.checkCancellation()
            if milliseconds(since: began) >= options.timeoutSeconds * 1000 {
                termination = .deadline
            } else {
                phase = "formula.encoder"
                let encoderInput = try MLDictionaryFeatureProvider(dictionary: [configuration.encoder.input: input.array])
                encoderAttempted = true
                let encoderStart = ProcessInfo.processInfo.systemUptime
                RecognitionTrace.emit("formula.encoder", "begin")
                let encoded = try autoreleasepool { try loaded.encoder.prediction(from: encoderInput) }
                RecognitionTrace.emit("formula.encoder", "end")
                encoderTime = milliseconds(since: encoderStart)
                encoderCompleted = true
                try Task.checkCancellation()
                guard let keys = encoded.featureValue(for: configuration.encoder.keys)?.multiArrayValue,
                      let values = encoded.featureValue(for: configuration.encoder.values)?.multiArrayValue else {
                    throw FormulaRecognitionEngineError("The encoder did not return its declared cross-attention arrays.")
                }
                let token = try MLMultiArray(shape: [1, 1], dataType: .int32)
                let position = try MLMultiArray(shape: [1], dataType: .int32)
                let mask = try MLMultiArray(shape: [1, 1, 1, NSNumber(value: configuration.decoder.cache)], dataType: .float16)
                RecognitionTrace.emit("formula.decoder-state", "begin")
                let state = loaded.decoder.makeState()
                RecognitionTrace.emit("formula.decoder-state", "end")
                let features = try MLDictionaryFeatureProvider(dictionary: [configuration.decoder.token: token,
                    configuration.decoder.position: position, configuration.decoder.mask: mask,
                    configuration.decoder.keys: keys, configuration.decoder.values: values])
                phase = "formula.decoder"
                var previous = configuration.decoder.start
                termination = .maximumSteps
                for step in 0..<min(options.maxSteps, configuration.decoder.cache) {
                    try Task.checkCancellation()
                    if milliseconds(since: began) >= options.timeoutSeconds * 1000 { termination = .deadline; break }
                    token[0] = NSNumber(value: previous)
                    // The locked graph supplies its own positional embedding offset.
                    position[0] = NSNumber(value: step)
                    mask.withUnsafeMutableBufferPointer(ofType: Float16.self) { buffer, strides in
                        buffer.initialize(repeating: -.infinity)
                        for index in 0...step { buffer[index * strides[3]] = 0 }
                    }
                    decoderAttempted += 1
                    let stepStart = ProcessInfo.processInfo.systemUptime
                    RecognitionTrace.emit("formula.decoder-step", "begin", details: ["index": String(step)])
                    let next: Int = try autoreleasepool {
                        let output = try loaded.decoder.prediction(from: features, using: state)
                        guard let prediction = output.featureValue(for: configuration.decoder.next)?.multiArrayValue,
                              prediction.dataType == .int32, prediction.count == 1 else {
                            throw FormulaRecognitionEngineError("The decoder did not return one Int32 next token.")
                        }
                        return prediction[0].intValue
                    }
                    RecognitionTrace.emit("formula.decoder-step", "end", details: ["index": String(step)])
                    stepTimes.append(milliseconds(since: stepStart))
                    ids.append(next)
                    try Task.checkCancellation()
                    guard tokenizer.tokens.indices.contains(next) else {
                        throw FormulaRecognitionEngineError("The formula decoder emitted an out-of-range token.")
                    }
                    if next == configuration.decoder.end { termination = .endToken; break }
                    if let period = formulaRepeatedSuffix(ids, times: configuration.decoder.repeats.times, longest: configuration.decoder.repeats.longest) {
                        repetitionPeriod = period; termination = .repetitionLimit; break
                    }
                    previous = next
                }
            }
        } catch {
            try Task.checkCancellation()
            termination = .error
            var recorded = RecognitionFailure(stage: phase, engineVersion: FormulaModelIdentity.engineVersion, error: error)
            recorded.requestedComputeDevices = ["model-configuration": "cpuOnly"]
            failure = recorded
        }
        try Task.checkCancellation()
        // Keep all raw IDs, including an invalid emitted ID, but decode the
        // valid prefix so a failed request does not erase earlier actual text.
        RecognitionTrace.emit("formula.decode", "begin", details: ["tokens": String(ids.count)])
        let decoded = try tokenizer.decoded(Array(ids.prefix { tokenizer.tokens.indices.contains($0) }))
        RecognitionTrace.emit("formula.decode", "end")
        let unexpectedSpecial = ids.filter { $0 >= 0 && $0 < tokenizer.special && $0 != configuration.decoder.end }
        RecognitionTrace.emit("formula.review", "begin")
        let reasons = FormulaImageReviewPolicy.regionSelectionReasons(in: decoded.text)
        RecognitionTrace.emit("formula.review", "end")
        let elapsed = milliseconds(since: began)
        let withinBudget = elapsed < options.timeoutSeconds * 1000
        let complete = termination == .endToken && decoded.validUTF8 && !decoded.text.isEmpty && withinBudget && unexpectedSpecial.isEmpty && failure == nil
        let formula = FormulaRecognitionResult(rawLaTeX: decoded.text, tokenIDs: ids,
            rawTokenStrings: ids.map { tokenizer.tokens.indices.contains($0) ? tokenizer.tokens[$0] : "<outside-vocabulary:\($0)>" },
            rawUTF8Valid: decoded.validUTF8, unexpectedSpecialTokenIDs: unexpectedSpecial,
            termination: termination, isComplete: complete, requiresRegionSelection: !reasons.isEmpty,
            regionSelectionReasons: reasons, modelName: FormulaModelIdentity.name,
            modelRevision: FormulaModelIdentity.revision, modelLockSHA256: FormulaModelIdentity.lockSHA256,
            computeUnits: "cpuOnly", imageSHA256: imageSHA256, preprocessing: preparation,
            elapsedMilliseconds: elapsed, modelLoadMilliseconds: modelLoadTime, withinTimeBudget: withinBudget,
            preprocessingMilliseconds: preprocessingTime, encoderMilliseconds: encoderTime,
            encoderCallAttempted: encoderAttempted, encoderCallCompleted: encoderCompleted,
            decoderCallsAttempted: decoderAttempted, decoderStepMilliseconds: stepTimes,
            repetitionPeriod: repetitionPeriod, nativeFailure: failure)
        var notes = ["This explicit image-formula backend proposes LaTeX; it does not recognize ordinary prose or establish mathematical correctness.",
            "Review and correct the output against the original image before insertion or calculation. A normal end token is not an accuracy guarantee.",
            "The model runs offline in this process with CPU-only Core ML. No model download, Python, external process, or network service is used.",
            "Core Graphics resampling has been exercised on fixed native fixtures; pixel parity with torchvision and broad handwritten-formula coverage are not established.",
            "Only upright EXIF orientation 1 images are currently supported; a non-upright image produces an explicit preparation error.",
            "The deadline and cancellation are checked between synchronous Core ML predictions; an in-flight prediction cannot be forcibly interrupted."]
        if !complete { notes.append("This proposal is incomplete or failed. Preserve its raw output and diagnostics; do not automatically insert it.") }
        if !reasons.isEmpty { notes.append("The output contains explicit region separators or multiple lines. Select or correct one formula; do not interpret separated regions as multiplication.") }
        return RecognitionResult(text: decoded.text, lines: decoded.text.isEmpty ? [] : [RecognitionLine(text: decoded.text)],
            source: "coreml-formula-image", engineVersion: FormulaModelIdentity.engineVersion, languageHints: [],
            requiresCorrection: true, notes: notes, imageByteCount: data.count,
            nativeFailures: failure.map { [$0] }, recognitionLevel: "formula", formula: formula)
    }
}
#endif
