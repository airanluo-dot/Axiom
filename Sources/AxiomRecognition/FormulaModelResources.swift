#if os(macOS) && arch(arm64)
import Foundation
import CoreML
import CryptoKit

enum FormulaModelIdentity {
    static let name = "PP-FormulaNet_plus-L"
    static let revision = "a994339cda5fe6ba90170981219395dfb025332b"
    static let lockSHA256 = "72eee716e21f5865899d434220392b40939d78362b27a264b676a270edc9011d"
    static let engineVersion = "CoreML PP-FormulaNet_plus-L " + revision
}

func formulaDigest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

private func formulaFileDigest(_ url: URL) throws -> (bytes: Int, sha256: String) {
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    var hash = SHA256(), size = 0
    while let chunk = try file.read(upToCount: 1024 * 1024), !chunk.isEmpty {
        try Task.checkCancellation()
        size += chunk.count
        hash.update(data: chunk)
    }
    return (size, hash.finalize().map { String(format: "%02x", $0) }.joined())
}

struct FormulaModelConfiguration: Decodable {
    struct Picture: Decodable {
        let darkBorder: Int; let cropGray: Int; let size: Int; let padding: Int
        let channels: String; let mean: [Double]; let std: [Double]
    }
    struct Encoder: Decodable { let file: String; let input: String; let keys: String; let values: String }
    struct Decoder: Decodable {
        struct Repeats: Decodable { let times: Int; let longest: Int }
        let file: String; let token: String; let position: String; let mask: String
        let keys: String; let values: String; let next: String
        let cache: Int; let start: Int; let end: Int; let repeats: Repeats
    }
    struct Tokens: Decodable { let file: String; let special: Int; let encoding: String }
    let format: Int; let model: String; let computeUnits: String
    let picture: Picture; let encoder: Encoder; let decoder: Decoder; let tokens: Tokens
}

struct FormulaModelResources {
    struct FileRecord: Codable, Equatable {
        let path: String; let bytes: Int; let sha256: String
    }
    private struct Lock: Decodable {
        struct Model: Decodable { let name: String; let convertedRevision: String }
        let schemaVersion: Int; let model: Model; let files: [FileRecord]; let totalBytes: Int
    }
    private struct Manifest: Decodable {
        let schemaVersion: Int; let status: String; let modelLockSHA256: String
        let sourceFiles: [FileRecord]; let bundledFiles: [FileRecord]
    }
    let directory: URL
    let configuration: FormulaModelConfiguration
    let tokenizer: FormulaByteTokenizer
    let interfaces: [String: [String: Any]]

    static func locate(explicit: URL?) throws -> URL {
        if let explicit {
            guard explicit.isFileURL else { throw FormulaRecognitionEngineError("Formula models must be local files; remote URLs are not supported.") }
            return explicit.standardizedFileURL.resolvingSymlinksInPath()
        }
        var candidates: [URL] = []
        if let resources = Bundle.main.resourceURL { candidates.append(resources.appendingPathComponent("FormulaRecognition", isDirectory: true)) }
        if let executable = Bundle.main.executableURL {
            let folder = executable.resolvingSymlinksInPath().deletingLastPathComponent()
            if ["MacOS", "Helpers"].contains(folder.lastPathComponent), folder.deletingLastPathComponent().lastPathComponent == "Contents" {
                candidates.append(folder.deletingLastPathComponent().appendingPathComponent("Resources/FormulaRecognition", isDirectory: true))
            }
        }
        for candidate in candidates {
            if FileManager.default.fileExists(atPath: candidate.appendingPathComponent("Manifest.json").path) {
                return candidate.standardizedFileURL.resolvingSymlinksInPath()
            }
        }
        throw FormulaRecognitionEngineError("The offline formula model is missing. Use the complete Axiom.app installation or provide a verified local FormulaRecognition resource directory. No model will be downloaded.")
    }

    init(directory: URL) throws {
        self.directory = directory
        func smallFile(_ name: String, maximum: Int) throws -> Data {
            let url = directory.appendingPathComponent(name)
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard let size = attributes[.size] as? NSNumber, size.intValue <= maximum,
                  url.resolvingSymlinksInPath() == url.standardizedFileURL else {
                throw FormulaRecognitionEngineError("Invalid formula resource metadata: \(name).")
            }
            return try Data(contentsOf: url)
        }
        let lockData = try smallFile("Model.lock.json", maximum: 65_536)
        guard formulaDigest(lockData) == FormulaModelIdentity.lockSHA256 else {
            throw FormulaRecognitionEngineError("The offline formula model lock does not match this Axiom version.")
        }
        let lock = try JSONDecoder().decode(Lock.self, from: lockData)
        let manifest = try JSONDecoder().decode(Manifest.self, from: smallFile("Manifest.json", maximum: 1_048_576))
        guard lock.schemaVersion == 1, lock.model.name == FormulaModelIdentity.name,
              lock.model.convertedRevision == FormulaModelIdentity.revision,
              manifest.schemaVersion == 1, manifest.status == "compiled",
              manifest.modelLockSHA256 == FormulaModelIdentity.lockSHA256,
              manifest.sourceFiles == lock.files, lock.files.count == 10,
              lock.totalBytes == 184_932_894,
              !manifest.bundledFiles.isEmpty, manifest.bundledFiles.count <= 4096 else {
            throw FormulaRecognitionEngineError("The formula resource manifest does not record the pinned model sources.")
        }
        var names: Set<String> = []
        var total = 0
        for file in manifest.bundledFiles {
            let components = file.path.split(separator: "/", omittingEmptySubsequences: false)
            guard !components.isEmpty, components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
                  file.path != "Manifest.json", file.path != "Model.lock.json",
                  names.insert(file.path).inserted, file.bytes >= 0, file.bytes <= 1_073_741_824,
                  file.sha256.count == 64 else {
                throw FormulaRecognitionEngineError("Invalid compiled formula resource path or size.")
            }
            total += file.bytes
            guard total <= 1_073_741_824 else { throw FormulaRecognitionEngineError("Formula resources exceed the pinned pack budget.") }
            let path = directory.appendingPathComponent(file.path)
            guard path.resolvingSymlinksInPath() == path.standardizedFileURL else {
                throw FormulaRecognitionEngineError("Formula resource symlinks are not accepted.")
            }
            let attributes = try FileManager.default.attributesOfItem(atPath: path.path)
            guard (attributes[.size] as? NSNumber)?.intValue == file.bytes,
                  (attributes[.type] as? FileAttributeType) == FileAttributeType.typeRegular else {
                throw FormulaRecognitionEngineError("Missing or wrong-sized formula resource: \(file.path).")
            }
            let actual = try formulaFileDigest(path)
            guard actual.bytes == file.bytes, actual.sha256 == file.sha256 else {
                throw FormulaRecognitionEngineError("Compiled formula resource size/SHA256 mismatch: \(file.path).")
            }
        }
        guard ["encoder", "decoder"].allSatisfy({ name in names.contains { $0.hasPrefix(name + ".mlmodelc/") } }) else {
            throw FormulaRecognitionEngineError("Both compiled formula models are required.")
        }
        for name in ["config.json", "tokens.txt", "LICENSE.txt", "README.md"] {
            guard let expected = lock.files.first(where: { $0.path == name }),
                  manifest.bundledFiles.contains(expected) else {
                throw FormulaRecognitionEngineError("Missing or unpinned formula metadata: \(name).")
            }
        }
        // Do not accept a valid manifest alongside unrecorded model payloads.
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else {
            throw FormulaRecognitionEngineError("Cannot enumerate the offline formula resources.")
        }
        var observed: Set<String> = []
        let prefix = directory.path.hasSuffix("/") ? directory.path : directory.path + "/"
        for case let path as URL in enumerator {
            try Task.checkCancellation()
            let values = try path.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isSymbolicLink != true else { throw FormulaRecognitionEngineError("Formula resource symlinks are not accepted.") }
            if values.isRegularFile == true {
                guard path.path.hasPrefix(prefix) else { throw FormulaRecognitionEngineError("Formula resource escaped its local directory.") }
                observed.insert(String(path.path.dropFirst(prefix.count)))
            }
        }
        guard observed == names.union(["Manifest.json", "Model.lock.json"]) else {
            throw FormulaRecognitionEngineError("The formula resource directory contains unlisted or missing files.")
        }
        configuration = try JSONDecoder().decode(FormulaModelConfiguration.self, from: smallFile("config.json", maximum: 4096))
        guard configuration.format == 2, configuration.model == FormulaModelIdentity.name,
              configuration.computeUnits == "cpuOnly", configuration.picture.size == 768,
              configuration.picture.channels == "RGB", configuration.picture.padding == 0,
              configuration.picture.mean.count == 3, configuration.picture.std.count == 3,
              configuration.picture.std.allSatisfy({ $0.isFinite && $0 > 0 }),
              configuration.decoder.cache == 1024, configuration.decoder.start == 2, configuration.decoder.end == 2,
              configuration.decoder.repeats.times == 8, configuration.decoder.repeats.longest == 64,
              configuration.tokens.encoding == "byteLevel" else {
            throw FormulaRecognitionEngineError("Unexpected pinned formula model configuration.")
        }
        tokenizer = try FormulaByteTokenizer(contents: String(decoding: smallFile("tokens.txt", maximum: 500_000), as: UTF8.self), special: configuration.tokens.special)
        guard let object = try JSONSerialization.jsonObject(with: lockData) as? [String: Any],
              let interfaces = object["interfaces"] as? [String: [String: Any]],
              interfaces["encoder"] != nil, interfaces["decoder"] != nil else {
            throw FormulaRecognitionEngineError("The formula model lock has no complete native interface description.")
        }
        self.interfaces = interfaces
    }
}

func checkFormulaModelInterface(_ model: MLModel, expected: [String: Any], name: String) throws {
    func typeName(_ type: MLMultiArrayDataType) -> String {
        switch type { case .float16: return "FLOAT16"; case .float32: return "FLOAT32"; case .double: return "DOUBLE"; case .int32: return "INT32"; default: return "unsupported-\(type.rawValue)" }
    }
    func features(_ descriptions: [String: MLFeatureDescription], state: Bool = false) throws -> [[String: Any]] {
        try descriptions.keys.sorted().map { featureName in
            let feature = descriptions[featureName]!
            if state {
                guard let constraint = feature.stateConstraint else { throw FormulaRecognitionEngineError("Missing state constraint for \(featureName).") }
                return ["name": featureName, "type": ["stateType": ["arrayType": ["shape": constraint.bufferShape.map { String($0) }, "dataType": typeName(constraint.dataType)]]]]
            }
            guard let constraint = feature.multiArrayConstraint else { throw FormulaRecognitionEngineError("Expected array feature \(featureName).") }
            return ["name": featureName, "type": ["multiArrayType": ["shape": constraint.shape.map { $0.stringValue }, "dataType": typeName(constraint.dataType)]]]
        }
    }
    let actual = ["input": try features(model.modelDescription.inputDescriptionsByName),
        "output": try features(model.modelDescription.outputDescriptionsByName),
        "state": try features(model.modelDescription.stateDescriptionsByName, state: true)]
    for group in ["input", "output", "state"] {
        guard let arrays = expected[group] as? [[String: Any]], let observed = actual[group],
              NSArray(array: observed).isEqual(to: arrays.sorted { ($0["name"] as? String ?? "") < ($1["name"] as? String ?? "") }) else {
            throw FormulaRecognitionEngineError("Actual \(name) \(group) does not match the locked formula model interface.")
        }
    }
}
#endif
