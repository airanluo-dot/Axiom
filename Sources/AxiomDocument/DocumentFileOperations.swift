import Foundation
#if canImport(Darwin)
import Darwin
import Security
#elseif os(Windows)
import CWindowsFiles
#else
import Glibc
#endif

public struct DocumentFileChange: Sendable {
    public let source: URL
    public let destination: URL
    public let document: WorkspaceDocument
}

public struct DocumentTrashResult: Sendable {
    public let source: URL
    public let destination: URL?
    public let document: WorkspaceDocument
}

public struct DocumentDirectoryEntry: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Equatable, Sendable {
        case file, directory, symbolicLink, other
    }
    public let path: String
    public let name: String
    public let kind: Kind
}

/// Save and file organization use the same cooperating-writer lock convention.
/// Multiple paths are acquired in stable order, so opposing moves cannot deadlock.
enum DocumentWriterLocks {
    static func withLocks<Value>(at urls: [URL], _ body: () throws -> Value) throws -> Value {
        #if os(Windows)
        // Use one cooperating lock per Windows path, even for a case-only move.
        let names = urls.map { $0.appendingPathExtension("lock").standardizedFileURL.path }
        let byKey = Dictionary(grouping: names) { $0.replacingOccurrences(of: "/", with: "\\").lowercased() }
        var handles: [UnsafeMutableRawPointer] = []
        defer { for handle in handles.reversed() { axiom_win_unlock(handle) } }
        for key in byKey.keys.sorted() {
            try Task.checkCancellation()
            guard let path = byKey[key]?.first, !path.utf16.contains(0) else {
                throw DocumentError.invalid("Invalid workspace lock path")
            }
            let name = Array(path.utf16) + [0]
            guard let handle = name.withUnsafeBufferPointer({ axiom_win_lock($0.baseAddress) }) else {
                throw DocumentError.invalid("Cannot acquire the Windows workspace lock")
            }
            handles.append(handle)
        }
        #else
        let paths = Set(urls.map { $0.appendingPathExtension("lock").standardizedFileURL.path }).sorted()
        var descriptors: [Int32] = []
        defer {
            for descriptor in descriptors.reversed() {
                _ = flock(descriptor, LOCK_UN)
                _ = close(descriptor)
            }
        }
        for path in paths {
            try Task.checkCancellation()
            let descriptor = open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
            guard descriptor >= 0 else { throw DocumentError.invalid("Cannot open document writer lock") }
            guard flock(descriptor, LOCK_EX) == 0 else {
                _ = close(descriptor)
                throw DocumentError.invalid("Cannot acquire document writer lock")
            }
            descriptors.append(descriptor)
        }
        #endif
        try Task.checkCancellation()
        return try body()
    }
}

extension DocumentStore {
    /// File coordination may spell the same parent differently, particularly
    /// an alias of a system temporary directory. Keep a matching requested
    /// parent in the receipt. Never substitute a different entry or a file
    /// alias for the resolved target, and never use the receipt URL for I/O.
    private func reportedLocation(_ actual: URL, requested: URL) -> URL {
        guard actual.lastPathComponent == requested.lastPathComponent,
              actual.deletingLastPathComponent().resolvingSymlinksInPath().path
                == requested.deletingLastPathComponent().resolvingSymlinksInPath().path else { return actual }
        return requested
    }

    #if os(macOS)
    private static var usesAppSandbox: Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return true }
        let value = SecTaskCopyValueForEntitlement(task, "com.apple.security.app-sandbox" as CFString, nil)
        return (value as? Bool) == true
    }
    #endif

    /// Copy the original file bytes, including its document ID and revision.
    /// This is not a clone with an independent document identity.
    public func copy(from source: URL, to destination: URL, expectedRevision: UUID? = nil) throws -> DocumentFileChange {
        try changeFile(from: source, to: destination, expectedRevision: expectedRevision, copying: true)
    }

    /// A move within one directory is a disk rename. Existing destinations are refused.
    public func move(from source: URL, to destination: URL, expectedRevision: UUID) throws -> DocumentFileChange {
        try changeFile(from: source, to: destination, expectedRevision: expectedRevision, copying: false)
    }

    private func changeFile(from source: URL, to destination: URL, expectedRevision: UUID?, copying: Bool) throws -> DocumentFileChange {
        try Task.checkCancellation()
        let requestedSource = source, requestedDestination = destination
        let source = source.standardizedFileURL.resolvingSymlinksInPath()
        let destination = try creationURL(destination)
        try requireDirectory(destination.deletingLastPathComponent())
        func report(_ change: DocumentFileChange) -> DocumentFileChange {
            DocumentFileChange(source: reportedLocation(change.source, requested: requestedSource),
                               destination: reportedLocation(change.destination, requested: requestedDestination),
                               document: change.document)
        }
        guard source.path != destination.path else {
            throw DocumentError.invalid("Source and destination must be different paths")
        }
        #if os(macOS)
        let coordinator = NSFileCoordinator()
        var result: Result<DocumentFileChange, Error>?
        var coordinationError: NSError?
        let accessor: (URL, URL) -> Void = { actualSource, actualDestination in
            result = Result {
                try self.changeFileLocked(from: actualSource, to: actualDestination,
                                          expectedRevision: expectedRevision, copying: copying,
                                          beforeMove: {
                                              // willMoveTo requests a related-item sandbox extension.
                                              // Only sandboxed processes require that permission handoff.
                                              if Self.usesAppSandbox {
                                                  coordinator.item(at: actualSource, willMoveTo: actualDestination)
                                              }
                                          },
                                          afterMove: { coordinator.item(at: actualSource, didMoveTo: actualDestination) })
            }
        }
        if copying {
            coordinator.coordinate(readingItemAt: source, options: [], writingItemAt: destination,
                                   options: [], error: &coordinationError, byAccessor: accessor)
        } else {
            coordinator.coordinate(writingItemAt: source, options: .forMoving, writingItemAt: destination,
                                   options: [], error: &coordinationError, byAccessor: accessor)
        }
        if let result { return report(try result.get()) }
        if let coordinationError { throw coordinationError }
        throw DocumentError.invalid("Document file operation was not coordinated")
        #else
        return report(try changeFileLocked(from: source, to: destination, expectedRevision: expectedRevision, copying: copying))
        #endif
    }

    private func changeFileLocked(from source: URL, to destination: URL, expectedRevision: UUID?, copying: Bool,
                                  beforeMove: () -> Void = {}, afterMove: () -> Void = {}) throws -> DocumentFileChange {
        try requireDirectory(destination.deletingLastPathComponent())
        return try DocumentWriterLocks.withLocks(at: [source, destination]) {
            try Task.checkCancellation()
            guard source.standardizedFileURL.path != destination.standardizedFileURL.path else {
                throw DocumentError.invalid("Source and destination must be different paths")
            }
            let document = try checkedFile(at: source, expectedRevision: expectedRevision)
            try requireAbsent(destination)
            if copying {
                try FileManager.default.copyItem(at: source, to: destination)
            } else {
                beforeMove()
                try FileManager.default.moveItem(at: source, to: destination)
                afterMove()
            }
            return DocumentFileChange(source: source, destination: destination, document: document)
        }
    }

    /// Use the actual system Trash. No other platform falls back to permanent deletion.
    public func trash(at source: URL, expectedRevision: UUID) throws -> DocumentTrashResult {
        try Task.checkCancellation()
        #if os(macOS)
        let requestedSource = source
        let source = source.standardizedFileURL.resolvingSymlinksInPath()
        // Reject invalid/stale requests before asking presenters to accommodate removal.
        guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw DocumentError.invalid("Document source must be a regular file")
        }
        let current = try load(from: source)
        guard current.revision == expectedRevision else {
            throw DocumentError.conflict(expected: expectedRevision, actual: current.revision)
        }
        let coordinator = NSFileCoordinator()
        var result: Result<DocumentTrashResult, Error>?
        var coordinationError: NSError?
        coordinator.coordinate(writingItemAt: source, options: .forDeleting, error: &coordinationError) { actualSource in
            result = Result {
                try DocumentWriterLocks.withLocks(at: [actualSource]) {
                    try Task.checkCancellation()
                    let document = try self.checkedFile(at: actualSource, expectedRevision: expectedRevision)
                    var resultingURL: NSURL?
                    try FileManager.default.trashItem(at: actualSource, resultingItemURL: &resultingURL)
                    return DocumentTrashResult(source: self.reportedLocation(actualSource, requested: requestedSource),
                                               destination: resultingURL.map { $0 as URL }, document: document)
                }
            }
        }
        if let result { return try result.get() }
        if let coordinationError { throw coordinationError }
        throw DocumentError.invalid("Document Trash operation was not coordinated")
        #else
        throw DocumentError.invalid("macOS Trash is not available on this platform")
        #endif
    }

    /// Create one directory; callers must explicitly create any missing parents.
    @discardableResult
    public func createDirectory(at directory: URL) throws -> URL {
        try Task.checkCancellation()
        let requested = directory
        let directory = try creationURL(directory)
        try requireDirectory(directory.deletingLastPathComponent())
        let create: (URL) throws -> URL = { actualDirectory in
            try self.requireDirectory(actualDirectory.deletingLastPathComponent())
            return try DocumentWriterLocks.withLocks(at: [actualDirectory]) {
                try Task.checkCancellation()
                try self.requireAbsent(actualDirectory)
                try FileManager.default.createDirectory(at: actualDirectory, withIntermediateDirectories: false)
                return self.reportedLocation(actualDirectory, requested: requested)
            }
        }
        #if os(macOS)
        var result: Result<URL, Error>?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: directory, options: [], error: &coordinationError) { actualDirectory in
            result = Result { try create(actualDirectory) }
        }
        if let result { return try result.get() }
        if let coordinationError { throw coordinationError }
        throw DocumentError.invalid("Directory creation was not coordinated")
        #else
        return try create(directory)
        #endif
    }

    /// A bounded, complete listing. Links are reported as links and never traversed.
    public func directoryEntries(in directory: URL, recursive: Bool = false, maximumItems: Int = 10_000) throws -> [DocumentDirectoryEntry] {
        try directoryEntries(in: DirectoryListingRoot(directory), recursive: recursive, maximumItems: maximumItems)
    }

    package func directoryEntries(in root: DirectoryListingRoot, recursive: Bool, maximumItems: Int) throws -> [DocumentDirectoryEntry] {
        try Task.checkCancellation()
        guard (1...100_000).contains(maximumItems) else {
            throw DocumentError.invalid("maximumItems must be an integer in 1...100000")
        }
        try requireDirectory(root.directory)
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        var result: [DocumentDirectoryEntry] = []
        try root.enumerate(recursive: recursive, keys: keys) { url, depth in
            guard result.count < maximumItems else {
                throw DocumentError.invalid("Directory listing exceeds maximumItems (\(maximumItems))")
            }
            let values = try url.resourceValues(forKeys: keys)
            let kind: DocumentDirectoryEntry.Kind
            if values.isSymbolicLink == true { kind = .symbolicLink }
            else if values.isDirectory == true { kind = .directory }
            else if values.isRegularFile == true { kind = .file }
            else { kind = .other }
            let reported = try root.reportedURL(for: url, depth: depth)
            result.append(.init(path: reported.path, name: url.lastPathComponent, kind: kind))
        }
        return result.sorted { $0.path < $1.path }
    }

    private func checkedFile(at url: URL, expectedRevision: UUID?) throws -> WorkspaceDocument {
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw DocumentError.invalid("Document source must be a regular file")
        }
        let document = try DocumentCodec.decode(Data(contentsOf: url))
        if let expectedRevision, document.revision != expectedRevision {
            throw DocumentError.conflict(expected: expectedRevision, actual: document.revision)
        }
        return document
    }

    private func requireDirectory(_ url: URL) throws {
        do {
            guard try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
                throw DocumentError.invalid("Directory path must identify a directory")
            }
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            throw DocumentError.invalid("Directory does not exist: " + url.path)
        }
    }

    /// An alias is an occupied destination even when there is nothing at
    /// its target. Keep source-alias lookup unchanged and recheck that the
    /// destination is still free while holding the normal writer locks.
    private func creationURL(_ url: URL) throws -> URL {
        guard url.isFileURL, !url.lastPathComponent.isEmpty,
              ![".", "..", "/"].contains(url.lastPathComponent) else {
            throw DocumentError.invalid("A new directory entry needs a file name")
        }
        let parent = url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        let name = parent.appendingPathComponent(url.lastPathComponent, isDirectory: false)
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: name.path)) != nil {
            throw DocumentError.exists(name.path)
        }
        return name
    }

    private func requireAbsent(_ url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path)
            || (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            throw DocumentError.exists(url.path)
        }
    }
}
