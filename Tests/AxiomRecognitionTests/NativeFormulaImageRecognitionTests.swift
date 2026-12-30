#if os(macOS) && arch(arm64)
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Testing
import AxiomMath
@testable import AxiomRecognition

private func formulaTestDirectory(_ variable: String) throws -> URL {
    let value = try #require(ProcessInfo.processInfo.environment[variable],
        "Set \(variable) after preparing the pinned formula model and original native fixtures; this test does not download models or substitute output.")
    return URL(fileURLWithPath: value, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
}

private func saveFormulaEvidence<T: Encodable>(_ value: T, at url: URL) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(value).write(to: url, options: .atomic)
}

private func formulaFixture(_ name: String, image: Data, model: URL, output: URL,
                            options: FormulaRecognitionOptions = .init()) async throws -> RecognitionResult {
    do {
        let result = try await AxiomRecognitionEngine.recognizeFormulaImage(image, options: options, modelDirectory: model)
        try saveFormulaEvidence(result, at: output.appendingPathComponent(name + ".json"))
        return result
    } catch {
        let failure: RecognitionFailure
        if case RecognitionError.nativeFailure(let actual) = error { failure = actual }
        else { failure = RecognitionFailure(stage: "formula-test", engineVersion: FormulaModelIdentity.engineVersion, error: error) }
        try saveFormulaEvidence(failure, at: output.appendingPathComponent(name + ".failure.json"))
        throw error
    }
}

@Test func nativeFormulaBackendRunsOriginalSixImagesAndPreservesReviewBoundaries() async throws {
    let model = try formulaTestDirectory("AXIOM_FORMULA_MODEL_DIRECTORY")
    let fixtures = try formulaTestDirectory("AXIOM_FORMULA_FIXTURE_DIRECTORY")
    let output = try formulaTestDirectory("AXIOM_FORMULA_RESULT_OUTPUT")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    // These are the real Build 45 images used by the Build 48 native probe.
    // References are applied only after prediction; they never enter the model.
    let cases = [
        ("printed-text", "05334433d1ba305e35ed2c2b47e4ce0134aba754458002d71593a36c9bb5cc1b"),
        ("printed-two-dimensional", "8dc82cc50fb3b01423b4d2b3a6de5878eb5feb5bdfb4942fb7ede13dfd273ef7"),
        ("swiftmath-fraction", "b7b294f27d5e0f97a760b09edae41682670f792f62304849b7000a120765834a"),
        ("swiftmath-indexed-root", "c991d044963671d1d22cddc25ac8da93ada844a5cb94a9820490f70993ddf970"),
        ("swiftmath-matrix", "1e956d06ca429f21dbca40b254a1bc10bf820aa636f6bd992ba013ed1c72ab77"),
        ("swiftmath-cases", "653c75f32eedd288681e1f0832e158a8795f09673f311f1bf6df346813a3344f")
    ]
    let resources = try FormulaModelResources(directory: model)
    let engine = MathEngine()
    var results: [String: RecognitionResult] = [:]
    for (name, expectedHash) in cases {
        let data = try Data(contentsOf: fixtures.appendingPathComponent(name + ".png"))
        #expect(formulaDigest(data) == expectedHash)
        let result = try await formulaFixture(name, image: data, model: model, output: output)
        results[name] = result
        let formula = try #require(result.formula)
        #expect(result.source == "coreml-formula-image" && result.recognitionLevel == "formula")
        #expect(result.requiresCorrection && result.text == formula.rawLaTeX)
        #expect(result.lines.allSatisfy { $0.confidence == nil })
        #expect(result.languageHints.isEmpty && result.layoutSource == nil)
        #expect(formula.modelRevision == FormulaModelIdentity.revision && formula.modelLockSHA256 == FormulaModelIdentity.lockSHA256)
        #expect(formula.computeUnits == "cpuOnly" && formula.imageSHA256 == expectedHash)
        #expect(formula.isComplete && formula.termination == .endToken && formula.rawUTF8Valid)
        #expect(formula.encoderCallAttempted && formula.encoderCallCompleted)
        #expect(formula.decoderCallsAttempted == formula.tokenIDs.count)
        #expect(formula.decoderStepMilliseconds.count == formula.tokenIDs.count)
        #expect(formula.tokenIDs.last == 2 && formula.rawTokenStrings.count == formula.tokenIDs.count)
        #expect(formula.nativeFailure == nil && result.nativeFailures == nil)
        #expect(formula.unexpectedSpecialTokenIDs.isEmpty)
        let prepared = try prepareFormulaImage(data, configuration: resources.configuration.picture,
            preview: output.appendingPathComponent(name + "-prepared.png"))
        #expect(prepared.evidence == formula.preprocessing)
        switch name {
        case "printed-text":
            // A prose control is retained as raw model output, never counted
            // as successful general text OCR by this explicit formula backend.
            #expect(!formula.rawLaTeX.isEmpty)
        case "printed-two-dimensional":
            #expect(formula.requiresRegionSelection && !formula.regionSelectionReasons.isEmpty)
            // Deliberately do not parse/evaluate the three disconnected regions.
        case "swiftmath-fraction":
            #expect(!formula.requiresRegionSelection)
            #expect(try engine.evaluate(formula.rawLaTeX).description == "1/2")
        case "swiftmath-indexed-root":
            #expect(!formula.requiresRegionSelection)
            let expected = MathExpression.call("root", [.number(8), .number(3)])
            #expect(try engine.parse(formula.rawLaTeX) == expected)
            #expect(try engine.evaluateReal(formula.rawLaTeX) == 2)
        case "swiftmath-matrix":
            #expect(!formula.requiresRegionSelection)
            let value = try engine.evaluate(formula.rawLaTeX)
            guard case .matrix(let matrix) = value else { Issue.record("Actual model output is not the printed matrix."); continue }
            let expected: [[MathValue]] = [[.integer(1), .integer(2)], [.integer(3), .integer(4)]]
            #expect(matrix.values == expected)
        case "swiftmath-cases":
            #expect(!formula.requiresRegionSelection)
            let x = MathExpression.symbol("x")
            let expected = MathExpression.piecewise([
                (.binary("<", x, .number(0)), .unary("-", x)),
                (.binary(">=", x, .number(0)), x)
            ], otherwise: nil)
            #expect(try engine.parse(formula.rawLaTeX) == expected)
            for x in [-3.0, 0, 3] { #expect(try engine.evaluateReal(formula.rawLaTeX, variables: ["x": x]) == abs(x)) }
        default: Issue.record("Unknown native formula fixture.")
        }
    }

    let fractionData = try Data(contentsOf: fixtures.appendingPathComponent("swiftmath-fraction.png"))
    let replay = try await formulaFixture("fraction-after-other-images", image: fractionData, model: model, output: output)
    #expect(replay.formula?.tokenIDs == results["swiftmath-fraction"]?.formula?.tokenIDs)
    let limited = try await formulaFixture("one-step-limit", image: fractionData, model: model, output: output,
        options: .init(maxSteps: 1))
    #expect(limited.formula?.isComplete == false && limited.formula?.termination == .maximumSteps)
    #expect(limited.formula?.tokenIDs.count == 1 && limited.requiresCorrection)
    let deadline = try await formulaFixture("deadline", image: fractionData, model: model, output: output,
        options: .init(timeoutSeconds: 0.000_001))
    #expect(deadline.formula?.isComplete == false && deadline.formula?.termination == .deadline)
    #expect(deadline.formula?.encoderCallAttempted == false && deadline.formula?.tokenIDs.isEmpty == true)

    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await AxiomRecognitionEngine.recognizeFormulaImage(fractionData, modelDirectory: model)
    }
    do { _ = try await cancelled.value; Issue.record("A cancelled formula request returned a candidate.") }
    catch is CancellationError { /* Expected propagation, not a fabricated recognition failure. */ }
}

@Test func nativeFormulaResourcesRejectActualSameSizeCorruption() async throws {
    let model = try formulaTestDirectory("AXIOM_FORMULA_MODEL_DIRECTORY")
    let fixtures = try formulaTestDirectory("AXIOM_FORMULA_FIXTURE_DIRECTORY")
    let output = try formulaTestDirectory("AXIOM_FORMULA_RESULT_OUTPUT")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("axiom-formula-corruption-" + UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: temporary) }
    try FileManager.default.copyItem(at: model, to: temporary)
    let vocabulary = temporary.appendingPathComponent("tokens.txt")
    var bytes = try Data(contentsOf: vocabulary)
    bytes[0] ^= 1
    try bytes.write(to: vocabulary, options: .atomic)
    let image = try Data(contentsOf: fixtures.appendingPathComponent("swiftmath-fraction.png"))
    do {
        _ = try await AxiomRecognitionEngine.recognizeFormulaImage(image, modelDirectory: temporary)
        Issue.record("A modified model vocabulary was accepted.")
    } catch RecognitionError.nativeFailure(let failure) {
        try saveFormulaEvidence(failure, at: output.appendingPathComponent("same-size-model-corruption.failure.json"))
        #expect(failure.stage == "formula.load-local-model")
        #expect(failure.message.contains("SHA256 mismatch") && failure.message.contains("tokens.txt"))
    }
}

@Test func nativeFormulaPreprocessingExplicitlyRejectsUnverifiedPhotoOrientations() throws {
    let model = try formulaTestDirectory("AXIOM_FORMULA_MODEL_DIRECTORY")
    let fixtures = try formulaTestDirectory("AXIOM_FORMULA_FIXTURE_DIRECTORY")
    let resources = try FormulaModelResources(directory: model)
    let original = try Data(contentsOf: fixtures.appendingPathComponent("swiftmath-fraction.png"))
    let source = try #require(CGImageSourceCreateWithData(original as CFData, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    for orientation in [6, 8] {
        let encoded = NSMutableData()
        let writer = try #require(CGImageDestinationCreateWithData(encoded, UTType.tiff.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(writer, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        #expect(CGImageDestinationFinalize(writer))
        let observed = try #require(CGImageSourceCreateWithData((encoded as Data) as CFData, nil))
        let properties = CGImageSourceCopyPropertiesAtIndex(observed, 0, nil) as? [CFString: Any]
        #expect((properties?[kCGImagePropertyOrientation] as? NSNumber)?.intValue == orientation)
        do {
            _ = try prepareFormulaImage(encoded as Data, configuration: resources.configuration.picture)
            Issue.record("A non-upright image was silently interpreted as upright.")
        } catch let error as FormulaRecognitionEngineError {
            #expect(error.message.contains("orientation \(orientation)") && error.message.contains("Rotate and save"))
        }
    }
}
#endif
