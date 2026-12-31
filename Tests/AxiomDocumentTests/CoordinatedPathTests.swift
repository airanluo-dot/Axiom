import Foundation
import XCTest
@testable import AxiomDocument

final class CoordinatedPathTests: XCTestCase {
    func testResultsKeepEquivalentParentSpellingsButFollowSourceFiles() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let real = temp.appendingPathComponent("one/two", isDirectory: true)
        let picked = temp.appendingPathComponent("用户选择", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: picked, withDestinationURL: real)
        let store = DocumentStore()
        let source = picked.appendingPathComponent("input.axiom")
        let folder = picked.appendingPathComponent("课程")
        let copy = folder.appendingPathComponent("copy.axiom")
        let moved = folder.appendingPathComponent("final.axiom")
        let document = try store.save(.init(title: "原稿"), to: source)
        let bytes = try Data(contentsOf: source)
        XCTAssertEqual(try store.createDirectory(at: folder).path, folder.path)
        let copied = try store.copy(from: source, to: copy, expectedRevision: document.revision)
        XCTAssertEqual(copied.source.path, source.path)
        XCTAssertEqual(copied.destination.path, copy.path)
        let changed = try store.move(from: copy, to: moved, expectedRevision: document.revision)
        XCTAssertEqual(changed.source.path, copy.path)
        XCTAssertEqual(changed.destination.path, moved.path)
        XCTAssertEqual(try Data(contentsOf: moved), bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
        let link = real.appendingPathComponent("input-alias.axiom")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
        let linked = try store.copy(from: link, to: picked.appendingPathComponent("lesson.axiom"))
        XCTAssertEqual(linked.source.lastPathComponent, source.lastPathComponent)
        XCTAssertEqual(try Data(contentsOf: linked.destination), bytes)
        XCTAssertEqual(try Data(contentsOf: source), bytes)
    }

    func testMissingParentHasAStableDomainErrorAndIsNotCreated() throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: parent) }
        XCTAssertThrowsError(try DocumentStore().createDirectory(at: parent.appendingPathComponent("child"))) { error in
            guard case DocumentError.invalid(let reason) = error else {
                return XCTFail("Missing-parent diagnostics must be independent of a local Cocoa message, got \(error)")
            }
            XCTAssertTrue(reason.contains("does not exist"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: parent.path))
    }
}

#if os(macOS)
/// Use a real registered document presenter. Darwin may present the same
/// parent using its system name, independent of the caller's receipt.
private final class MovedDocumentPresenter: NSObject, NSFilePresenter, @unchecked Sendable {
    let presentedItemOperationQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }()
    private let lock = NSLock()
    private var url: URL
    private let moved: XCTestExpectation
    var presentedItemURL: URL? { lock.withLock { url } }

    init(url: URL, moved: XCTestExpectation) {
        self.url = url
        self.moved = moved
    }

    func presentedItemDidMove(to newURL: URL) {
        lock.withLock { url = newURL }
        moved.fulfill()
    }
}

extension CoordinatedPathTests {
    func testCoordinatedMoveNotifiesTheRegisteredPresenterOfTheActualNewFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source.axiom")
        let destination = root.appendingPathComponent("folder/renamed.axiom")
        let store = DocumentStore()
        let saved = try store.save(.init(title: "本地文件"), to: source)
        try store.createDirectory(at: destination.deletingLastPathComponent())
        let notification = expectation(description: "Native file presenter received the move")
        let observer = MovedDocumentPresenter(url: source, moved: notification)
        NSFileCoordinator.addFilePresenter(observer)
        defer { NSFileCoordinator.removeFilePresenter(observer) }
        _ = try store.move(from: source, to: destination, expectedRevision: saved.revision)
        wait(for: [notification], timeout: 10)
        let presented = try XCTUnwrap(observer.presentedItemURL)
        XCTAssertEqual(presented.resolvingSymlinksInPath().path, destination.resolvingSymlinksInPath().path)
        XCTAssertEqual(try DocumentCodec.decode(Data(contentsOf: presented)), saved)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
    }
}
#endif
