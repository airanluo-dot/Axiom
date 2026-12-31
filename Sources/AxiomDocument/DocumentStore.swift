import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// The same JSON codec and version validation are used by the app, CLI and MCP.
public enum DocumentCodec {
    public static func encode(_ document: WorkspaceDocument) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(document.validated())
    }
    private struct SchemaHeader: Decodable {
        let schemaVersion: Int
    }

    public static func decode(_ data: Data) throws -> WorkspaceDocument {
        // A future schema need not contain any of schema 1's current fields.
        // Read its declared version before applying the current body decoder.
        let header = try JSONDecoder().decode(SchemaHeader.self, from: data)
        guard header.schemaVersion == 1 else { throw DocumentError.unsupportedVersion(header.schemaVersion) }
        let document = try JSONDecoder().decode(WorkspaceDocument.self, from: data).validated()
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
        let parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        #if os(macOS)
        var result: Result<WorkspaceDocument, Error>?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { coordinatedURL in
            result = Result { try saveLocked(document, to: coordinatedURL, expectedRevision: expectedRevision) }
        }
        if let result { return try result.get() }
        throw coordinationError ?? NSError(domain: "Axiom.DocumentStore", code: 2, userInfo: [NSLocalizedDescriptionKey: "Document write was not coordinated"])
        #else
        return try saveLocked(document, to: url, expectedRevision: expectedRevision)
        #endif
    }
    /// The OS coordinator notifies native document presenters. The advisory lock also
    /// serializes command-line writers on systems without a file coordinator.
    private func saveLocked(_ document: WorkspaceDocument, to url: URL, expectedRevision: UUID?) throws -> WorkspaceDocument {
        return try DocumentWriterLocks.withLocks(at: [url]) {
            if FileManager.default.fileExists(atPath: url.path) {
                let existing = try DocumentCodec.decode(Data(contentsOf: url))
                guard let expectedRevision else { throw DocumentError.exists(url.path) }
                guard existing.revision == expectedRevision else { throw DocumentError.conflict(expected: expectedRevision, actual: existing.revision) }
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
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        var result: [URL] = []
        func consider(_ entry: URL) throws {
            try Task.checkCancellation()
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
            result.append(entry)
        }
        try Task.checkCancellation()
        if recursive {
            guard let entries = FileManager.default.enumerator(at: directory,
                includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else {
                throw DocumentError.missing(directory.path)
            }
            for case let url as URL in entries { try consider(url) }
        } else {
            for url in try FileManager.default.contentsOfDirectory(at: directory,
                includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) {
                try consider(url)
            }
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

