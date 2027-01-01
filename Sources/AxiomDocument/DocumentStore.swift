import Foundation

/// The same JSON codec and version validation are used by the app, CLI and MCP.
public enum DocumentCodec {
    // Inspect the header on the original decoder, before requiring any
    // version-specific fields. An unknown schema may change the entire body.
    private struct VersionedWorkspace: Decodable {
        private enum Header: String, CodingKey { case schemaVersion }
        let document: WorkspaceDocument

        init(from decoder: Decoder) throws {
            try Task.checkCancellation()
            let header = try decoder.container(keyedBy: Header.self)
            let version: Int
            do { version = try header.decode(Int.self, forKey: .schemaVersion) }
            catch is CancellationError { throw CancellationError() }
            // Foundation can report a nonintegral JSON number with its
            // internal conversion error before creating a DecodingError.
            // Confine this mapping to the Int header read, never the body.
            catch {
                let reason = DocumentError.invalidVersionHeader
                let mismatch = DecodingError.Context(codingPath: decoder.codingPath + [Header.schemaVersion],
                                                     debugDescription: reason.localizedDescription,
                                                     underlyingError: reason)
                // Keep Codable's missing-key, null, and type distinctions.
                switch error {
                case DecodingError.keyNotFound(let key, _):
                    throw DecodingError.keyNotFound(key, .init(codingPath: decoder.codingPath,
                        debugDescription: reason.localizedDescription, underlyingError: reason))
                case DecodingError.valueNotFound(let type, _): throw DecodingError.valueNotFound(type, mismatch)
                case DecodingError.typeMismatch(let type, _): throw DecodingError.typeMismatch(type, mismatch)
                default: throw DecodingError.dataCorrupted(mismatch)
                }
            }
            guard version == WorkspaceDocument.currentSchemaVersion else {
                throw DocumentError.unsupportedVersion(version)
            }
            document = try WorkspaceDocument(from: decoder)
        }
    }

    /// Preserve the typed Swift error while exposing one stable diagnostic
    /// to the adapters. A nested field also named schemaVersion is unrelated.
    public static func versionDiagnostic(for error: Error) -> DocumentError? {
        let context: DecodingError.Context
        switch error {
        case DecodingError.keyNotFound(_, let c), DecodingError.valueNotFound(_, let c),
             DecodingError.typeMismatch(_, let c), DecodingError.dataCorrupted(let c):
            context = c
        default: return nil
        }
        guard let reason = context.underlyingError as? DocumentError,
              case .invalidVersionHeader = reason else { return nil }
        return reason
    }

    public static func encode(_ document: WorkspaceDocument) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(document.validated())
    }
    public static func decode(_ data: Data) throws -> WorkspaceDocument {
        try Task.checkCancellation()
        let document = try JSONDecoder().decode(VersionedWorkspace.self, from: data).document.validated()
        // Inspect original keys after the existing type/version/value checks;
        // re-encoding the decoded value would already have discarded them.
        try WorkspaceDocumentFields.check(data)
        return document
    }
}

public struct DocumentStore: Sendable {
    public init() {}
    public func load(from url: URL) throws -> WorkspaceDocument {
        #if os(macOS)
        var result: Result<WorkspaceDocument, Error>?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
            result = Result { try DocumentCodec.decode(Data(contentsOf: coordinatedURL)) }
        }
        if let result { return try result.get() }
        throw coordinationError ?? NSError(domain: "Axiom.DocumentStore", code: 1, userInfo: [NSLocalizedDescriptionKey: "Document read was not coordinated"])
        #else
        return try DocumentCodec.decode(Data(contentsOf: url))
        #endif
    }
    /// Serializes cooperating process writers; expected revision protects against lost edits.
    @discardableResult public func save(_ document: WorkspaceDocument, to url: URL, expectedRevision: UUID? = nil) throws -> WorkspaceDocument {
        try save(document, to: url, expectedRevision: expectedRevision, original: nil)
    }

    /// A long-lived session also holds the decoded version it opened. Check
    /// it under the same writer lock in case an external text editor changed
    /// the JSON without renewing the revision. Formatting alone is harmless.
    package func save(_ document: WorkspaceDocument, to url: URL, expectedRevision: UUID?,
                      original: WorkspaceDocument?) throws -> WorkspaceDocument {
        let parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        #if os(macOS)
        var result: Result<WorkspaceDocument, Error>?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { coordinatedURL in
            result = Result { try saveLocked(document, to: coordinatedURL, expectedRevision: expectedRevision, original: original) }
        }
        if let result { return try result.get() }
        throw coordinationError ?? NSError(domain: "Axiom.DocumentStore", code: 2, userInfo: [NSLocalizedDescriptionKey: "Document write was not coordinated"])
        #else
        return try saveLocked(document, to: url, expectedRevision: expectedRevision, original: original)
        #endif
    }
    /// The OS coordinator notifies native document presenters. The advisory lock also
    /// serializes command-line writers on systems without a file coordinator.
    private func saveLocked(_ document: WorkspaceDocument, to url: URL, expectedRevision: UUID?,
                            original: WorkspaceDocument?) throws -> WorkspaceDocument {
        return try DocumentWriterLocks.withLocks(at: [url]) {
            if FileManager.default.fileExists(atPath: url.path) {
                let existing = try DocumentCodec.decode(Data(contentsOf: url))
                guard let expectedRevision else { throw DocumentError.exists(url.path) }
                guard existing.revision == expectedRevision else { throw DocumentError.conflict(expected: expectedRevision, actual: existing.revision) }
                if let original, original.revision == expectedRevision, existing != original {
                    throw DocumentError.invalid("External changes detected without a revision change. Reload or save a separate copy.")
                }
            } else if expectedRevision != nil { throw DocumentError.missing(url.path) }
            var saved = document; saved.revision = UUID()
            try DocumentCodec.encode(saved).write(to: url, options: .atomic)
            return saved
        }
    }
    /// Read directory metadata without decoding documents. A caller with an
    /// authorized root resolves file links inside that root before inspecting
    /// their type. A denied or broken alias is omitted, not followed.
    public func list(in directory: URL, recursive: Bool = true,
                     resolveAlias: ((URL) -> URL?)? = nil) throws -> [URL] {
        try list(in: DirectoryListingRoot(directory), recursive: recursive, resolveAlias: resolveAlias)
    }

    package func list(in root: DirectoryListingRoot, recursive: Bool,
                      resolveAlias: ((URL) -> URL?)?) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        var result: [URL] = []
        try root.enumerate(recursive: recursive, keys: keys) { entry, depth in
            guard entry.pathExtension.lowercased() == "axiom" else { return }
            let type = try entry.resourceValues(forKeys: keys)
            if type.isSymbolicLink == true {
                let destination: URL
                if let resolveAlias {
                    guard let authorized = resolveAlias(entry) else { return }
                    destination = authorized
                } else {
                    destination = entry.resolvingSymlinksInPath()
                }
                guard let target = try? destination.resourceValues(forKeys: keys),
                      target.isRegularFile == true, target.isSymbolicLink != true else { return }
            } else if type.isRegularFile != true {
                return
            }
            result.append(try root.reportedURL(for: entry, depth: depth))
        }
        return result.sorted { $0.path < $1.path }
    }
}

public struct DocumentHistory: Sendable {
    private var past: [WorkspaceDocument] = []
    private var future: [WorkspaceDocument] = []
    public private(set) var current: WorkspaceDocument
    public init(_ document: WorkspaceDocument) { current = document }
    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }
    public mutating func replace(with document: WorkspaceDocument, recordUndo: Bool = true) {
        guard document != current else { return }
        if recordUndo { past.append(current) }
        future.removeAll(); current = document
    }
    public mutating func undo(renewRevision: Bool = false) { guard let previous = past.popLast() else { return }; future.append(current); current = previous; if renewRevision { current.revision = UUID() } }
    public mutating func redo(renewRevision: Bool = false) { guard let next = future.popLast() else { return }; past.append(current); current = next; if renewRevision { current.revision = UUID() } }
    public mutating func acknowledgeSave(revision: UUID) { current.revision = revision }
}

