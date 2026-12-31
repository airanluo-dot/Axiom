import Foundation
import XCTest
@testable import AxiomDocument

final class DocumentListingTests: XCTestCase {
    private func withDirectory(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }

    @discardableResult
    private func save(_ path: String, in root: URL) throws -> URL {
        let url = root.appendingPathComponent(path)
        try DocumentStore().save(WorkspaceDocument(title: path, blocks: [MathBlock(source: "1/3+1/6")]), to: url)
        return url
    }

    private func sorted(_ urls: [URL]) -> [URL] { urls.sorted { $0.path < $1.path } }

    func testNonrecursiveReturnsFilesWithoutDirectoriesNamedAxiom() throws {
        try withDirectory { root in
            let study = try save("study.axiom", in: root)
            let uppercase = try save("Upper.AXIOM", in: root)
            _ = try save("folder.axiom/inside.axiom", in: root)
            _ = try save("nested/lesson.axiom", in: root)
            try FileManager.default.createDirectory(at: root.appendingPathComponent("empty.AXIOM"), withIntermediateDirectories: true)
            try Data("notes".utf8).write(to: root.appendingPathComponent("notes.txt"))
            XCTAssertEqual(try DocumentStore().list(in: root, recursive: false), sorted([study, uppercase]))
            XCTAssertEqual(try DocumentStore().load(from: study).title, "study.axiom")
        }
    }

    func testRecursiveReturnsDescendantsWithoutDocumentNamedDirectories() throws {
        try withDirectory { root in
            let study = try save("study.axiom", in: root)
            let uppercase = try save("Upper.AXIOM", in: root)
            let inside = try save("folder.axiom/inside.axiom", in: root)
            let nested = try save("nested/lesson.axiom", in: root)
            try FileManager.default.createDirectory(at: root.appendingPathComponent("empty.axiom"), withIntermediateDirectories: true)
            XCTAssertEqual(try DocumentStore().list(in: root), sorted([study, uppercase, inside, nested]))
            XCTAssertEqual(try DocumentStore().load(from: inside).blocks.first?.source, "1/3+1/6")
        }
    }

    func testHiddenFilesAndDirectoriesKeepExistingEnumerationSemantics() throws {
        try withDirectory { root in
            let visible = try save("visible.axiom", in: root)
            let nested = try save("nested/visible.axiom", in: root)
            _ = try save(".hidden.axiom", in: root)
            let hiddenChild = try save(".hidden/child.axiom", in: root)
            _ = try save("nested/.hidden.axiom", in: root)
            XCTAssertEqual(try DocumentStore().list(in: root, recursive: false), [visible])
            XCTAssertEqual(try DocumentStore().list(in: root), sorted([visible, nested]))
            XCTAssertEqual(try DocumentStore().list(in: root.appendingPathComponent(".hidden")), [hiddenChild])
        }
    }

    func testFileSymlinkRetainsItsNameWithoutFollowingDirectoryLinks() throws {
        try withDirectory { root in
            let target = try save("target/study.axiom", in: root)
            let alias = root.appendingPathComponent("alias.axiom")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: target)
            try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("linked-folder"), withDestinationURL: target.deletingLastPathComponent())
            let metadata = try alias.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey])
            print("DOCUMENT_LIST_FILE_SYMLINK_METADATA regular=\(String(describing: metadata.isRegularFile)) directory=\(String(describing: metadata.isDirectory)) symbolic=\(String(describing: metadata.isSymbolicLink))")
            XCTAssertEqual(try DocumentStore().list(in: root, recursive: false), [alias])
            XCTAssertEqual(try DocumentStore().list(in: root), sorted([alias, target]))
            XCTAssertEqual(try DocumentStore().load(from: alias).title, "target/study.axiom")
        }
    }

    func testListingDoesNotDecodeAnInProgressRegularDocument() throws {
        try withDirectory { root in
            let file = root.appendingPathComponent("editing.axiom")
            try Data("{".utf8).write(to: file)
            XCTAssertEqual(try DocumentStore().list(in: root, recursive: false), [file])
            XCTAssertEqual(try DocumentStore().list(in: root), [file])
            XCTAssertThrowsError(try DocumentStore().load(from: file))
        }
    }

    func testEmptyDirectoryReturnsEmptyInBothModes() throws {
        try withDirectory { root in
            XCTAssertEqual(try DocumentStore().list(in: root, recursive: false), [])
            XCTAssertEqual(try DocumentStore().list(in: root), [])
        }
    }

    func testMissingDirectoryStillThrowsInNonrecursiveMode() throws {
        try withDirectory { root in
            XCTAssertThrowsError(try DocumentStore().list(in: root.appendingPathComponent("missing"), recursive: false))
        }
    }
}
