// Isolated development probe. No Axiom product target imports this file.
// Interface facts come from the locked Apache-2.0 model/configuration and
// Apple Core ML documentation. GPL host/converter source is not incorporated.
import Foundation

#if os(macOS) && arch(arm64)
import CoreML
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import CryptoKit
import Darwin

private struct ProbeFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private struct Options {
    var modelDirectory: URL
    var lock: URL
    var images: [URL]
    var output: URL
    var maxSteps: Int
    var timeout: Double

    init(_ arguments: [String]) throws {
        var values: [String: String] = [:]
        var paths: [URL] = []
        var index = 0
        while index < arguments.count {
            let key = arguments[index]
            guard ["--model-dir", "--lock", "--image", "--output", "--max-steps", "--timeout-seconds"].contains(key),
                  index + 1 < arguments.count else { throw ProbeFailure("Unknown option or missing value: \(key)") }
            let value = arguments[index + 1]
            if key == "--image" { paths.append(URL(fileURLWithPath: value).standardizedFileURL) }
            else {
                guard values[key] == nil else { throw ProbeFailure("Repeated option: \(key)") }
                values[key] = value
            }
            index += 2
        }
        guard let model = values["--model-dir"], let destination = values["--output"], !paths.isEmpty,
              let steps = Int(values["--max-steps"] ?? "1024"), (1...1024).contains(steps),
              let seconds = Double(values["--timeout-seconds"] ?? "120"), seconds.isFinite,
              seconds > 0, seconds <= 1800 else {
            throw ProbeFailure("Use --model-dir PATH --image PATH [--image PATH] --output PATH; max-steps 1...1024, timeout-seconds (0,1800].")
        }
        modelDirectory = URL(fileURLWithPath: model, isDirectory: true).standardizedFileURL
        lock = URL(fileURLWithPath: values["--lock"] ?? "ThirdParty/formula-model-probe.lock.json").standardizedFileURL
        images = paths
        output = URL(fileURLWithPath: destination).standardizedFileURL
        maxSteps = steps
        timeout = seconds
        guard !images.contains(output), output != lock else { throw ProbeFailure("Output must not replace an input or the lock.") }
    }
}

private struct Configuration: Decodable {
    struct Picture: Decodable {
        let darkBorder: Int
        let cropGray: Int
        let size: Int
        let padding: Int
        let channels: String
        let mean: [Double]
        let std: [Double]
    }
    struct Encoder: Decodable { let file: String; let input: String; let keys: String; let values: String }
    struct Decoder: Decodable {
        struct Repeats: Decodable { let times: Int; let longest: Int }
        let file: String; let token: String; let position: String; let mask: String
        let keys: String; let values: String; let next: String
        let cache: Int; let start: Int; let end: Int; let repeats: Repeats
    }
    struct Tokens: Decodable { let file: String; let special: Int; let encoding: String }
    let format: Int
    let model: String
    let computeUnits: String
    let picture: Picture
    let encoder: Encoder
    let decoder: Decoder
    let tokens: Tokens
}

private func milliseconds(since start: TimeInterval) -> Double {
    (ProcessInfo.processInfo.systemUptime - start) * 1000
}

private func hex<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
    bytes.map { String(format: "%02x", $0) }.joined()
}

private func digest(_ data: Data) -> String { hex(SHA256.hash(data: data)) }

private func fileDigest(_ path: URL) throws -> (bytes: Int, sha256: String) {
    let file = try FileHandle(forReadingFrom: path)
    defer { try? file.close() }
    var hash = SHA256(), size = 0
    while let chunk = try file.read(upToCount: 1024 * 1024), !chunk.isEmpty {
        size += chunk.count
        hash.update(data: chunk)
    }
    return (size, hex(hash.finalize()))
}

private func json(_ url: URL) throws -> [String: Any] {
    guard let value = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] else {
        throw ProbeFailure("Expected a JSON object: \(url.path)")
    }
    return value
}

private func writeJSON(_ value: [String: Any], to path: URL) throws {
    try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
    let bytes = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    try (bytes + Data([10])).write(to: path, options: .atomic)
}

private func errorRecord(_ error: Error) -> [String: Any] {
    let native = error as NSError
    return ["description": String(describing: error), "domain": native.domain, "code": native.code,
            "localizedDescription": native.localizedDescription,
            "userInfo": native.userInfo.mapValues { String(describing: $0) }]
}

private func dataTypeName(_ type: MLMultiArrayDataType) -> String {
    switch type {
    case .float16: return "FLOAT16"
    case .float32: return "FLOAT32"
    case .double: return "DOUBLE"
    case .int32: return "INT32"
    default: return "unsupported-\(type.rawValue)"
    }
}

private func modelInterface(_ model: MLModel) throws -> [String: Any] {
    func features(_ descriptions: [String: MLFeatureDescription], state: Bool = false) throws -> [[String: Any]] {
        try descriptions.keys.sorted().map { name in
            let feature = descriptions[name]!
            if state {
                guard let constraint = feature.stateConstraint else { throw ProbeFailure("Missing state constraint for \(name)") }
                return ["name": name, "type": ["stateType": ["arrayType": [
                    "shape": constraint.bufferShape.map { String($0) }, "dataType": dataTypeName(constraint.dataType)]]]]
            }
            guard let constraint = feature.multiArrayConstraint else { throw ProbeFailure("Expected array feature \(name)") }
            return ["name": name, "type": ["multiArrayType": [
                "shape": constraint.shape.map { $0.stringValue }, "dataType": dataTypeName(constraint.dataType)]]]
        }
    }
    return ["input": try features(model.modelDescription.inputDescriptionsByName),
            "output": try features(model.modelDescription.outputDescriptionsByName),
            "state": try features(model.modelDescription.stateDescriptionsByName, state: true)]
}

private func checkInterface(_ actual: [String: Any], expected: [String: Any], name: String) throws {
    for key in ["input", "output", "state"] {
        guard let arrays = expected[key] as? [[String: Any]], let observed = actual[key] as? [[String: Any]] else {
            throw ProbeFailure("Missing \(name) interface group \(key)")
        }
        let sorted = arrays.sorted { ($0["name"] as? String ?? "") < ($1["name"] as? String ?? "") }
        guard NSArray(array: observed).isEqual(to: sorted) else {
            throw ProbeFailure("Actual \(name) \(key) does not match the locked model interface")
        }
    }
}

private struct ByteTokenizer {
    let tokens: [String]
    let special: Int
    let byteForScalar: [UInt32: UInt8]

    init(url: URL, special: Int) throws {
        let text = try String(contentsOf: url, encoding: .utf8)
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        guard lines.count == 50_000, special == 23 else { throw ProbeFailure("Unexpected locked vocabulary dimensions") }
        var mapping: [UInt32: UInt8] = [:]
        for byte in Array(33...126) + Array(161...172) + Array(174...255) { mapping[UInt32(byte)] = UInt8(byte) }
        var extra: UInt32 = 256
        for byte in 0...255 where mapping[UInt32(byte)] == nil {
            mapping[extra] = UInt8(byte)
            extra += 1
        }
        for token in lines.dropFirst(special) {
            guard token.unicodeScalars.allSatisfy({ mapping[$0.value] != nil }) else {
                throw ProbeFailure("A vocabulary token contains an unmapped byte-level scalar")
            }
        }
        self.tokens = lines
        self.special = special
        self.byteForScalar = mapping
    }

    func decoded(_ ids: [Int]) throws -> (text: String, validUTF8: Bool, bytes: Data) {
        var bytes = Data()
        for id in ids {
            guard tokens.indices.contains(id) else { throw ProbeFailure("Decoder emitted token outside vocabulary: \(id)") }
            guard id >= special else { continue }
            for scalar in tokens[id].unicodeScalars {
                guard let byte = byteForScalar[scalar.value] else { throw ProbeFailure("Unmapped byte-level token scalar") }
                bytes.append(byte)
            }
        }
        // Decode the entire byte stream once: a Unicode character can span tokens.
        let valid = String(data: bytes, encoding: .utf8)
        return (valid ?? String(decoding: bytes, as: UTF8.self), valid != nil, bytes)
    }
}

private struct Raster {
    let width: Int
    let height: Int
    var rgb: [UInt8]

    func image() throws -> CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(rgb) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 24,
                  bytesPerRow: width * 3, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            throw ProbeFailure("Could not create the native RGB image")
        }
        return image
    }

    func resized(width: Int, height: Int, quality: CGInterpolationQuality) throws -> Raster {
        guard width > 0, height > 0, width <= 32_768, height <= 32_768,
              width * height <= 32_000_000 else { throw ProbeFailure("Preprocessing intermediate exceeds the pixel budget") }
        return try Self.draw(image(), width: width, height: height, quality: quality)
    }

    static func draw(_ image: CGImage, width: Int, height: Int, quality: CGInterpolationQuality) throws -> Raster {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                  bytesPerRow: width * 4, space: space,
                  bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ProbeFailure("Could not allocate the native RGBA bitmap")
        }
        // Alpha is composited over white before testing background polarity.
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        context.interpolationQuality = quality
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        guard let pointer = context.data?.assumingMemoryBound(to: UInt8.self) else { throw ProbeFailure("Missing bitmap storage") }
        var rgb = [UInt8](repeating: 0, count: width * height * 3)
        for index in 0..<(width * height) {
            for channel in 0..<3 { rgb[index * 3 + channel] = pointer[index * 4 + channel] }
        }
        return Raster(width: width, height: height, rgb: rgb)
    }

    func savePNG(to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw ProbeFailure("Could not create preprocessing PNG")
        }
        CGImageDestinationAddImage(destination, try image(), nil)
        guard CGImageDestinationFinalize(destination) else { throw ProbeFailure("Could not finish preprocessing PNG") }
    }
}

private func prepareImage(_ data: Data, configuration: Configuration.Picture,
                          preview: URL) throws -> (array: MLMultiArray, evidence: [String: Any]) {
    guard data.count <= 100_000_000,
          let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          image.width > 0, image.height > 0, image.width <= 16_384, image.height <= 16_384,
          image.width * image.height <= 32_000_000 else { throw ProbeFailure("Image is invalid or exceeds the pixel/byte budget") }
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    let orientation = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
    guard orientation == 1 else { throw ProbeFailure("This bounded probe requires an upright image (EXIF orientation 1)") }
    var raster = try Raster.draw(image, width: image.width, height: image.height, quality: .none)
    func gray(_ offset: Int) -> Int {
        Int(0.2989 * Float(raster.rgb[offset]) + 0.587 * Float(raster.rgb[offset + 1]) + 0.114 * Float(raster.rgb[offset + 2]))
    }
    var borderTotal = 0.0, borderCount = 0
    for y in 0..<raster.height {
        for x in 0..<raster.width where y == 0 || x == 0 || y == raster.height - 1 || x == raster.width - 1 {
            borderTotal += Double(gray((y * raster.width + x) * 3)); borderCount += 1
        }
    }
    let borderMean = borderTotal / Double(borderCount)
    let inverted = borderMean < Double(configuration.darkBorder)
    if inverted { for index in raster.rgb.indices { raster.rgb[index] = 255 - raster.rgb[index] } }
    let grays = (0..<(raster.width * raster.height)).map { gray($0 * 3) }
    let minimum = grays.min()!, maximum = grays.max()!
    var left = 0, top = 0, right = raster.width - 1, bottom = raster.height - 1
    if maximum != minimum {
        left = raster.width; top = raster.height; right = -1; bottom = -1
        for y in 0..<raster.height {
            for x in 0..<raster.width {
                let intensity = Float(grays[y * raster.width + x] - minimum) * 255 / Float(maximum - minimum)
                if intensity < Float(configuration.cropGray) {
                    left = min(left, x); top = min(top, y); right = max(right, x); bottom = max(bottom, y)
                }
            }
        }
    }
    guard right >= left, bottom >= top else { throw ProbeFailure("No foreground survived the documented crop threshold") }
    let cropWidth = right - left + 1, cropHeight = bottom - top + 1
    var cropped = [UInt8](repeating: 0, count: cropWidth * cropHeight * 3)
    for y in 0..<cropHeight {
        for x in 0..<cropWidth {
            for c in 0..<3 { cropped[(y * cropWidth + x) * 3 + c] = raster.rgb[((top + y) * raster.width + left + x) * 3 + c] }
        }
    }
    raster = Raster(width: cropWidth, height: cropHeight, rgb: cropped)
    let size = configuration.size
    let firstWidth = cropWidth <= cropHeight ? size : size * cropWidth / cropHeight
    let firstHeight = cropHeight <= cropWidth ? size : size * cropHeight / cropWidth
    // Core Graphics interpolation is the chosen native alternative;
    // medium/high is NOT claimed to be torchvision bilinear/bicubic parity.
    raster = try raster.resized(width: firstWidth, height: firstHeight, quality: .medium)
    let finalWidth = firstWidth >= firstHeight ? size : max(1, firstWidth * size / firstHeight)
    let finalHeight = firstHeight >= firstWidth ? size : max(1, firstHeight * size / firstWidth)
    if finalWidth != firstWidth || finalHeight != firstHeight {
        raster = try raster.resized(width: finalWidth, height: finalHeight, quality: .high)
    }
    let offsetX = (size - finalWidth) / 2, offsetY = (size - finalHeight) / 2
    var padded = [UInt8](repeating: UInt8(configuration.padding), count: size * size * 3)
    for y in 0..<finalHeight {
        for x in 0..<finalWidth {
            for c in 0..<3 { padded[((offsetY + y) * size + offsetX + x) * 3 + c] = raster.rgb[(y * finalWidth + x) * 3 + c] }
        }
    }
    try Raster(width: size, height: size, rgb: padded).savePNG(to: preview)
    let array = try MLMultiArray(shape: [1, 3, NSNumber(value: size), NSNumber(value: size)], dataType: .float16)
    array.withUnsafeMutableBufferPointer(ofType: Float16.self) { buffer, strides in
        buffer.initialize(repeating: 0)
        for c in 0..<3 {
            for y in 0..<size {
                for x in 0..<size {
                    let normalized = (Float(padded[(y * size + x) * 3 + c]) / 255 - Float(configuration.mean[c])) / Float(configuration.std[c])
                    buffer[c * strides[1] + y * strides[2] + x * strides[3]] = Float16(normalized)
                }
            }
        }
    }
    let tensorHash = array.withUnsafeBytes { digest(Data($0)) }
    return (array, ["originalWidth": image.width, "originalHeight": image.height, "orientation": orientation,
        "alphaComposite": "white", "borderMeanGray": borderMean, "inverted": inverted,
        "cropGrayMinimum": minimum, "cropGrayMaximum": maximum,
        "cropRectangle": ["x": left, "y": top, "width": cropWidth, "height": cropHeight],
        "resizeStage1": [firstWidth, firstHeight], "resizeStage2": [finalWidth, finalHeight],
        "paddingLeftTop": [offsetX, offsetY], "rawPixelPadding": configuration.padding,
        "interpolation": ["CoreGraphics.medium", "CoreGraphics.high"],
        "torchvisionPixelParityVerified": false,
        "tensorShape": array.shape.map { $0.intValue }, "tensorStrides": array.strides.map { $0.intValue },
        "tensorDataType": "FLOAT16", "tensorStorageSHA256": tensorHash,
        "preparedRGBSHA256": digest(Data(padded)), "previewPNG": preview.path])
}

private func repeatedSuffix(_ ids: [Int], times: Int, longest: Int) -> Int? {
    let limit = min(longest, ids.count / times)
    guard limit > 0 else { return nil }
    for length in 1...limit {
        let start = ids.count - length * times
        var identical = true
        for offset in length..<(length * times) where ids[start + offset] != ids[start + offset % length] {
            identical = false; break
        }
        if identical { return length }
    }
    return nil
}

private func recognize(imageURL: URL, preview: URL, encoder: MLModel, decoder: MLModel,
                       configuration: Configuration, tokenizer: ByteTokenizer,
                       options: Options, lockedCases: [[String: Any]]) -> [String: Any] {
    let began = ProcessInfo.processInfo.systemUptime
    var result: [String: Any] = ["imagePath": imageURL.path, "status": "started", "phase": "read-image",
        "requiresCorrection": true, "mathematicallyVerified": false,
        "initialTokenIDs": [configuration.decoder.start], "tokenIDs": [], "decoderCallsAttempted": 0,
        "decoderCallsCompleted": 0, "encoderCallAttempted": false, "encoderCallCompleted": false]
    var ids: [Int] = [], stepTimes: [Double] = []
    var termination = "error", phase = "read-image"
    do {
        let imageData = try Data(contentsOf: imageURL)
        let imageHash = digest(imageData)
        result["imageSHA256"] = imageHash; result["imageBytes"] = imageData.count
        if let fixture = lockedCases.first(where: { $0["sha256"] as? String == imageHash }) {
            result["caseID"] = fixture["id"]; result["reference"] = fixture["reference"]
            result["referenceUsedForInference"] = false
        }
        phase = "preprocess"
        let preparationStart = ProcessInfo.processInfo.systemUptime
        let input = try prepareImage(imageData, configuration: configuration.picture, preview: preview)
        result["preprocessing"] = input.evidence
        result["preprocessingMilliseconds"] = milliseconds(since: preparationStart)
        guard milliseconds(since: began) < options.timeout * 1000 else { throw ProbeFailure("Deadline reached before the encoder") }
        phase = "encoder"
        let encoderInput = try MLDictionaryFeatureProvider(dictionary: [configuration.encoder.input: input.array])
        result["encoderCallAttempted"] = true
        let encoderStart = ProcessInfo.processInfo.systemUptime
        let encoded = try encoder.prediction(from: encoderInput)
        result["encoderMilliseconds"] = milliseconds(since: encoderStart)
        result["encoderCallCompleted"] = true
        guard let keys = encoded.featureValue(for: configuration.encoder.keys)?.multiArrayValue,
              let values = encoded.featureValue(for: configuration.encoder.values)?.multiArrayValue else {
            throw ProbeFailure("The encoder did not return its declared cross-attention arrays")
        }
        let token = try MLMultiArray(shape: [1, 1], dataType: .int32)
        let position = try MLMultiArray(shape: [1], dataType: .int32)
        let mask = try MLMultiArray(shape: [1, 1, 1, NSNumber(value: configuration.decoder.cache)], dataType: .float16)
        let state = decoder.makeState() // One zero-initialized state per image.
        let features = try MLDictionaryFeatureProvider(dictionary: [configuration.decoder.token: token,
            configuration.decoder.position: position, configuration.decoder.mask: mask,
            configuration.decoder.keys: keys, configuration.decoder.values: values])
        phase = "decoder"
        var previous = configuration.decoder.start
        termination = "maximum-steps"
        for step in 0..<min(options.maxSteps, configuration.decoder.cache) {
            if milliseconds(since: began) >= options.timeout * 1000 { termination = "deadline"; break }
            token[0] = NSNumber(value: previous)
            position[0] = NSNumber(value: step) // The graph supplies its own positional embedding offset.
            mask.withUnsafeMutableBufferPointer(ofType: Float16.self) { buffer, strides in
                buffer.initialize(repeating: -.infinity)
                for index in 0...step { buffer[index * strides[3]] = 0 }
            }
            result["decoderCallsAttempted"] = step + 1
            let stepStart = ProcessInfo.processInfo.systemUptime
            let next: Int = try autoreleasepool {
                let output = try decoder.prediction(from: features, using: state)
                guard let prediction = output.featureValue(for: configuration.decoder.next)?.multiArrayValue,
                      prediction.dataType == .int32, prediction.count == 1 else {
                    throw ProbeFailure("The decoder did not return one Int32 next token")
                }
                return prediction[0].intValue
            }
            stepTimes.append(milliseconds(since: stepStart))
            result["decoderCallsCompleted"] = stepTimes.count
            ids.append(next)
            guard tokenizer.tokens.indices.contains(next) else { throw ProbeFailure("Decoder emitted an out-of-range token") }
            if next == configuration.decoder.end { termination = "end-token"; break }
            if let length = repeatedSuffix(ids, times: configuration.decoder.repeats.times, longest: configuration.decoder.repeats.longest) {
                result["repetitionPeriod"] = length; termination = "repetition-limit"; break
            }
            previous = next
        }
        let decoded = try tokenizer.decoded(ids)
        result["rawLaTeX"] = decoded.text
        result["rawUTF8Valid"] = decoded.validUTF8
        result["rawUTF8Bytes"] = decoded.bytes.count
        result["rawUTF8SHA256"] = digest(decoded.bytes)
        result["unexpectedSpecialTokenIDs"] = ids.filter { $0 < tokenizer.special && $0 != configuration.decoder.end }
        let withinBudget = milliseconds(since: began) < options.timeout * 1000
        result["withinTimeBudget"] = withinBudget
        result["status"] = termination == "end-token" && decoded.validUTF8 && !decoded.text.isEmpty && withinBudget ? "completed" : "incomplete"
        phase = "finished"
    } catch {
        termination = "error"
        result["status"] = "failed"
        result["error"] = errorRecord(error)
        if let partial = try? tokenizer.decoded(ids) {
            result["rawLaTeX"] = partial.text; result["rawUTF8Valid"] = partial.validUTF8
            result["rawUTF8Bytes"] = partial.bytes.count; result["rawUTF8SHA256"] = digest(partial.bytes)
        }
    }
    result["phase"] = phase
    result["termination"] = termination
    result["tokenIDs"] = ids
    result["rawTokenStrings"] = ids.map { tokenizer.tokens.indices.contains($0) ? tokenizer.tokens[$0] : "<outside-vocabulary:\($0)>" }
    result["decoderStepMilliseconds"] = stepTimes
    result["totalMilliseconds"] = milliseconds(since: began)
    return result
}

@main private enum CoreMLFormulaProbe {
    @MainActor static func main() async {
        let began = ProcessInfo.processInfo.systemUptime
        let arguments = Array(CommandLine.arguments.dropFirst())
        let outputIndex = arguments.firstIndex(of: "--output")
        var output = URL(fileURLWithPath: "artifacts/formula-model-probe/result.json")
        if let outputIndex, arguments.indices.contains(outputIndex + 1) { output = URL(fileURLWithPath: arguments[outputIndex + 1]) }
        var receipt: [String: Any] = ["schemaVersion": 1, "probeVersion": 1,
            "recordedAtUTC": ISO8601DateFormatter().string(from: Date()),
            "system": ProcessInfo.processInfo.operatingSystemVersionString, "architecture": "arm64",
            "computeUnits": "cpuOnly", "status": "starting", "acceptanceClaim": false,
            "productDependency": false, "results": [],
            "limitations": ["Core Graphics resampling is not verified pixel-equivalent to torchvision 0.29.1 antialiased bilinear/bicubic.",
                "A deadline is checked between synchronous predictions; use an external process/job timeout for a stalled Core ML call.",
                "References are retained for independent review and never supplied to the model.",
                "This probe supplies no handwriting, mathematical correctness, or physical-device acceptance claim."]]
        var compiled: [URL] = []
        var phase = "arguments"
        do {
            let options = try Options(arguments)
            output = options.output
            receipt["arguments"] = arguments
            receipt["modelDirectory"] = options.modelDirectory.path
            receipt["maxSteps"] = options.maxSteps; receipt["timeoutSecondsPerImage"] = options.timeout
            phase = "verify-model-files"
            let locked = try json(options.lock)
            guard locked["schemaVersion"] as? Int == 1,
                  let files = locked["files"] as? [[String: Any]],
                  let interfaces = locked["interfaces"] as? [String: [String: Any]],
                  let cases = locked["cases"] as? [[String: Any]],
                  let expectedEncoder = interfaces["encoder"], let expectedDecoder = interfaces["decoder"] else {
                throw ProbeFailure("Invalid formula model probe lock")
            }
            receipt["lockSHA256"] = try fileDigest(options.lock).sha256
            receipt["model"] = locked["model"]
            var verified: [[String: Any]] = []
            for file in files {
                guard let name = file["path"] as? String, !name.hasPrefix("/"), !name.split(separator: "/").contains(".."),
                      let bytes = file["bytes"] as? Int, let expected = file["sha256"] as? String else {
                    throw ProbeFailure("Invalid file in model lock")
                }
                let actual = try fileDigest(options.modelDirectory.appendingPathComponent(name))
                guard actual.bytes == bytes, actual.sha256 == expected else { throw ProbeFailure("Model size/SHA256 mismatch: \(name)") }
                verified.append(["path": name, "bytes": actual.bytes, "sha256": actual.sha256])
            }
            receipt["verifiedModelFiles"] = verified
            phase = "configuration"
            let configuration = try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: options.modelDirectory.appendingPathComponent("config.json")))
            guard configuration.format == 2, configuration.computeUnits == "cpuOnly", configuration.picture.size == 768,
                  configuration.picture.channels == "RGB", configuration.picture.padding == 0,
                  configuration.picture.mean.count == 3, configuration.picture.std.count == 3,
                  configuration.picture.std.allSatisfy({ $0.isFinite && $0 > 0 }),
                  configuration.decoder.cache == 1024, configuration.decoder.start == 2, configuration.decoder.end == 2,
                  configuration.decoder.repeats.times >= 2, configuration.decoder.repeats.longest > 0,
                  configuration.tokens.encoding == "byteLevel" else { throw ProbeFailure("Unexpected locked model configuration") }
            let tokenizer = try ByteTokenizer(url: options.modelDirectory.appendingPathComponent(configuration.tokens.file), special: configuration.tokens.special)
            receipt["vocabularyCount"] = tokenizer.tokens.count
            let modelConfiguration = MLModelConfiguration(); modelConfiguration.computeUnits = .cpuOnly
            var models: [String: MLModel] = [:], modelTimings: [String: Any] = [:], actualInterfaces: [String: Any] = [:]
            for (name, file, expected) in [("encoder", configuration.encoder.file, expectedEncoder), ("decoder", configuration.decoder.file, expectedDecoder)] {
                phase = "compile-\(name)"
                receipt["phase"] = phase
                receipt["status"] = "running"
                try writeJSON(receipt, to: output)
                let compileStart = ProcessInfo.processInfo.systemUptime
                let url = try await MLModel.compileModel(at: options.modelDirectory.appendingPathComponent(file))
                compiled.append(url)
                let compileTime = milliseconds(since: compileStart)
                phase = "load-\(name)"
                let loadStart = ProcessInfo.processInfo.systemUptime
                let model = try MLModel(contentsOf: url, configuration: modelConfiguration)
                let loadTime = milliseconds(since: loadStart)
                let actual = try modelInterface(model)
                actualInterfaces[name] = actual
                receipt["actualModelInterfaces"] = actualInterfaces
                try checkInterface(actual, expected: expected, name: name)
                models[name] = model
                modelTimings[name] = ["compileMilliseconds": compileTime, "loadMilliseconds": loadTime]
                receipt["modelTimings"] = modelTimings
                try writeJSON(receipt, to: output)
            }
            phase = "inference"
            receipt["phase"] = phase
            try writeJSON(receipt, to: output)
            let previews = output.deletingLastPathComponent().appendingPathComponent("prepared", isDirectory: true)
            try FileManager.default.createDirectory(at: previews, withIntermediateDirectories: true)
            var results: [[String: Any]] = []
            for (index, image) in options.images.enumerated() {
                let result = recognize(imageURL: image, preview: previews.appendingPathComponent("input-\(index + 1).png"),
                    encoder: models["encoder"]!, decoder: models["decoder"]!, configuration: configuration,
                    tokenizer: tokenizer, options: options, lockedCases: cases)
                results.append(result)
                receipt["results"] = results
                receipt["status"] = "running"
                try writeJSON(receipt, to: output) // Preserve earlier outputs if a later model call stalls.
                FileHandle.standardError.write(Data("Recorded \(image.lastPathComponent): \(result["status"] ?? "unknown")\n".utf8))
            }
            receipt["status"] = results.allSatisfy { $0["status"] as? String == "completed" } ? "completed" : "incomplete"
            receipt["referenceComparisonPerformed"] = false
            receipt["completedImageCount"] = results.filter { $0["status"] as? String == "completed" }.count
            phase = "finished"
        } catch {
            receipt["status"] = "failed"
            receipt["error"] = errorRecord(error)
        }
        receipt["phase"] = phase
        receipt["totalMilliseconds"] = milliseconds(since: began)
        receipt["finishedAtUTC"] = ISO8601DateFormatter().string(from: Date())
        do { try writeJSON(receipt, to: output) }
        catch { FileHandle.standardError.write(Data("Cannot save probe receipt: \(error)\n".utf8)); exit(2) }
        for directory in compiled { try? FileManager.default.removeItem(at: directory) }
        print("Core ML probe receipt: \(output.path). Raw proposals require independent review.")
        exit(receipt["status"] as? String == "completed" ? 0 : 1)
    }
}
#else
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif
@main private enum UnsupportedCoreMLFormulaProbe {
    static func main() {
        FileHandle.standardError.write(Data("This development probe requires macOS on Apple Silicon; no Core ML inference was executed.\n".utf8))
        exit(78)
    }
}
#endif
