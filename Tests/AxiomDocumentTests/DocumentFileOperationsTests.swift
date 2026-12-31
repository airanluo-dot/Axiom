import Foundation
import XCTest
@testable import AxiomDocument

final class DocumentFileOperationsTests: XCTestCase {
    private func directory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.standardizedFileURL.resolvingSymlinksInPath()
    }

    private func saved(_ name: String, root: URL) throws -> (URL, WorkspaceDocument, Data) {
        let url = root.appendingPathComponent(name)
        let document = try DocumentStore().save(WorkspaceDocument(title: name, blocks: [MathBlock(source: "1/3+1/6")]), to: url)
        var bytes = Data("\n \n".utf8)
        bytes.append(try DocumentCodec.encode(document))
        bytes.append(Data("\n".utf8))
        try bytes.write(to: url)
        return (url, document, bytes)
    }

    private func assertConflict(_ expected: UUID, actual: UUID, _ operation: () throws -> Void) {
        XCTAssertThrowsError(try operation()) { error in
            guard case DocumentError.conflict(let observedExpected, let observedActual) = error else {
                return XCTFail("Expected a document revision conflict, got \(error)")
            }
            XCTAssertEqual(observedExpected, expected)
            XCTAssertEqual(observedActual, actual)
        }
    }

    func testCopyPreservesOriginalBytesIdentityAndRevision() throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (source, document, bytes) = try saved("original.axiom", root: root)
        let destination = root.appendingPathComponent("copy.axiom")
        let result = try DocumentStore().copy(from: source, to: destination, expectedRevision: document.revision)
        XCTAssertEqual(result.source, source); XCTAssertEqual(result.destination, destination)
        XCTAssertEqual(result.document, document)
        XCTAssertEqual(try Data(contentsOf: source), bytes)
        XCTAssertEqual(try Data(contentsOf: destination), bytes)
        XCTAssertEqual(try DocumentStore().load(from: destination), document)
        let current = root.appendingPathComponent("current.axiom")
        XCTAssertEqual(try DocumentStore().copy(from: source, to: current).document, document)
        XCTAssertEqual(try Data(contentsOf: current), bytes)
    }

    func testRenameAndMovePreserveOriginalBytesAndReopen() throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let store = DocumentStore()
        let (source, document, bytes) = try saved("原稿.axiom", root: root)
        let renamed = root.appendingPathComponent("renamed study.axiom")
        let folder = try store.createDirectory(at: root.appendingPathComponent("课程.axiom"))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        _ = try store.move(from: source, to: renamed, expectedRevision: document.revision)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        let destination = folder.appendingPathComponent("lesson.axiom")
        let result = try store.move(from: renamed, to: destination, expectedRevision: document.revision)
        XCTAssertFalse(FileManager.default.fileExists(atPath: renamed.path))
        XCTAssertEqual(result.document, document); XCTAssertEqual(result.destination, destination)
        XCTAssertEqual(try Data(contentsOf: destination), bytes)
        XCTAssertEqual(try store.load(from: destination), document)
    }

    func testStaleCopyAndMoveDoNotCreateDestinationOrChangeSource() throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (source, document, bytes) = try saved("source.axiom", root: root)
        let stale = UUID(), destination = root.appendingPathComponent("new.axiom")
        assertConflict(stale, actual: document.revision) {
            _ = try DocumentStore().copy(from: source, to: destination, expectedRevision: stale)
        }
        assertConflict(stale, actual: document.revision) {
            _ = try DocumentStore().move(from: source, to: destination, expectedRevision: stale)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertEqual(try Data(contentsOf: source), bytes)
    }

    func testExistingDestinationsAreNeverOverwritten() throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (source, document, bytes) = try saved("source.axiom", root: root)
        let (destination, protected, protectedBytes) = try saved("protected.axiom", root: root)
        let operations: [() throws -> DocumentFileChange] = [
            { try DocumentStore().copy(from: source, to: destination, expectedRevision: document.revision) },
            { try DocumentStore().move(from: source, to: destination, expectedRevision: document.revision) },
        ]
        for operation in operations {
            XCTAssertThrowsError(try operation()) { error in
                guard case DocumentError.exists(let path) = error else { return XCTFail("Expected destination collision, got \(error)") }
                XCTAssertEqual(path, destination.path)
            }
            XCTAssertEqual(try Data(contentsOf: source), bytes)
            XCTAssertEqual(try Data(contentsOf: destination), protectedBytes)
            XCTAssertEqual(try DocumentStore().load(from: destination), protected)
        }
    }

    func testSamePathOperationsAreRejectedWithoutChangingDocument() throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (source, document, bytes) = try saved("source.axiom", root: root)
        XCTAssertThrowsError(try DocumentStore().copy(from: source, to: source))
        XCTAssertThrowsError(try DocumentStore().move(from: source, to: source, expectedRevision: document.revision))
        XCTAssertEqual(try Data(contentsOf: source), bytes)
    }

    func testTypedListingsPreserveHiddenAndLinkSemantics() throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let store = DocumentStore()
        let (source, _, bytes) = try saved("source.axiom", root: root)
        let folder = try store.createDirectory(at: root.appendingPathComponent("folder.axiom"))
        let child = folder.appendingPathComponent("child.axiom")
        try bytes.write(to: child)
        try bytes.write(to: root.appendingPathComponent(".hidden.axiom"))
        let hidden = root.appendingPathComponent(".hidden")
        try FileManager.default.createDirectory(at: hidden, withIntermediateDirectories: false)
        try bytes.write(to: hidden.appendingPathComponent("hidden-child.axiom"))
        let alias = root.appendingPathComponent("alias.axiom")
        let directoryAlias = root.appendingPathComponent("linked-folder")
        let dangling = root.appendingPathComponent("dangling.axiom")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: source)
        try FileManager.default.createSymbolicLink(at: directoryAlias, withDestinationURL: folder)
        try FileManager.default.createSymbolicLink(at: dangling, withDestinationURL: root.appendingPathComponent("missing.axiom"))
        let shallow = try store.directoryEntries(in: root)
        XCTAssertEqual(shallow.map(\.path), shallow.map(\.path).sorted())
        XCTAssertEqual(shallow.first { $0.path == folder.path }?.kind, .directory)
        XCTAssertEqual(shallow.first { $0.path == source.path }?.kind, .file)
        for link in [alias, directoryAlias, dangling] {
            XCTAssertEqual(shallow.first { $0.path == link.path }?.kind, .symbolicLink)
        }
        XCTAssertFalse(shallow.contains { $0.path == child.path || $0.name.hasPrefix(".") })
        let recursive = try store.directoryEntries(in: root, recursive: true)
        XCTAssertTrue(recursive.contains { $0.path == child.path && $0.kind == .file })
        XCTAssertFalse(recursive.contains { $0.path.hasPrefix(directoryAlias.path + "/") || $0.path.hasPrefix(hidden.path + "/") })
        XCTAssertEqual(try store.directoryEntries(in: root, recursive: true, maximumItems: recursive.count), recursive)
        XCTAssertThrowsError(try store.directoryEntries(in: root, recursive: true, maximumItems: recursive.count - 1))
        XCTAssertThrowsError(try store.directoryEntries(in: root, maximumItems: 0))
        XCTAssertThrowsError(try store.directoryEntries(in: root, maximumItems: 100_001))
    }

    func testDirectoryCreationAndFileTypeFailuresRetainExistingItems() throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let store = DocumentStore()
        let (file, _, bytes) = try saved("file.axiom", root: root)
        let folder = try store.createDirectory(at: root.appendingPathComponent("folder.axiom"))
        XCTAssertThrowsError(try store.createDirectory(at: folder))
        XCTAssertThrowsError(try store.createDirectory(at: file))
        XCTAssertThrowsError(try store.createDirectory(at: root.appendingPathComponent("missing/child")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("missing").path))
        XCTAssertThrowsError(try store.directoryEntries(in: file))
        let destination = root.appendingPathComponent("bad-copy.axiom")
        XCTAssertThrowsError(try store.copy(from: folder, to: destination)) { error in
            XCTAssertTrue(error.localizedDescription.contains("regular file"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
    }

    func testSourceAliasesUseExistingPathResolution() throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (source, document, bytes) = try saved("source.axiom", root: root)
        let alias = root.appendingPathComponent("alias.axiom")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: source)
        let destination = root.appendingPathComponent("copy.axiom")
        let copied = try DocumentStore().copy(from: alias, to: destination, expectedRevision: document.revision)
        XCTAssertEqual(copied.source, source)
        XCTAssertEqual(try Data(contentsOf: destination), bytes)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: alias.path), source.path)
    }

    func testCancelledDirectoryListingDoesNotReturnPartialResults() async throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        _ = try saved("source.axiom", root: root)
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            return try DocumentStore().directoryEntries(in: root)
        }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("A cancelled listing must not publish a success result")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    func testCopyAndSaveShareDestinationExclusion() async throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (source, original, bytes) = try saved("source.axiom", root: root)
        let destination = root.appendingPathComponent("contested.axiom")
        let newDocument = WorkspaceDocument(title: "concurrent save")
        let results = await withTaskGroup(of: String.self, returning: [String].self) { group in
            group.addTask {
                do {
                    _ = try DocumentStore().copy(from: source, to: destination, expectedRevision: original.revision)
                    return "copy"
                } catch DocumentError.exists { return "exists" }
                catch { return "unexpected: \(error)" }
            }
            group.addTask {
                do {
                    _ = try DocumentStore().save(newDocument, to: destination)
                    return "save"
                } catch DocumentError.exists { return "exists" }
                catch { return "unexpected: \(error)" }
            }
            var outcomes: [String] = []
            for await result in group { outcomes.append(result) }
            return outcomes
        }
        XCTAssertEqual(results.filter { $0 == "exists" }.count, 1, "\(results)")
        XCTAssertEqual(results.filter { $0 == "copy" || $0 == "save" }.count, 1, "\(results)")
        let loaded = try DocumentStore().load(from: destination)
        if results.contains("copy") {
            XCTAssertEqual(loaded, original)
            XCTAssertEqual(try Data(contentsOf: destination), bytes)
        } else { XCTAssertEqual(loaded.id, newDocument.id) }
        XCTAssertEqual(try Data(contentsOf: source), bytes)
    }

    func testDanglingDestinationLinkIsAnExistingEntryForEveryCreation() throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let (source, document, bytes) = try saved("input.axiom", root: root)
        let alias = root.appendingPathComponent("name.axiom")
        let target = root.appendingPathComponent("missing.axiom")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: target)
        XCTAssertThrowsError(try DocumentStore().copy(from: source, to: alias))
        XCTAssertThrowsError(try DocumentStore().move(from: source, to: alias, expectedRevision: document.revision))
        XCTAssertThrowsError(try DocumentStore().createDirectory(at: alias))
        XCTAssertEqual(try Data(contentsOf: source), bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: alias.path), target.path)
    }

    func testTrashUsesNativeServiceOrExplicitUnsupportedError() throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (source, document, bytes) = try saved("trash.axiom", root: root)
        #if os(macOS)
        let stale = UUID()
        assertConflict(stale, actual: document.revision) {
            _ = try DocumentStore().trash(at: source, expectedRevision: stale)
        }
        XCTAssertEqual(try Data(contentsOf: source), bytes)
        let result = try DocumentStore().trash(at: source, expectedRevision: document.revision)
        let destination = try XCTUnwrap(result.destination, "The system must provide its actual Trash location for this native check")
        defer {
            if !FileManager.default.fileExists(atPath: source.path) {
                try? FileManager.default.moveItem(at: destination, to: source)
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(result.document, document)
        XCTAssertEqual(try Data(contentsOf: destination), bytes)
        #else
        XCTAssertThrowsError(try DocumentStore().trash(at: source, expectedRevision: document.revision)) { error in
            XCTAssertTrue(error.localizedDescription.contains("macOS Trash"))
        }
        XCTAssertEqual(try Data(contentsOf: source), bytes)
        #endif
    }
}
