import Foundation
import XCTest
@testable import AxiomRecognition

final class FormulaResourcePathTests: XCTestCase {
    private let manager = FileManager.default

    private func temporary() throws -> URL {
        let root = manager.temporaryDirectory.appendingPathComponent("axiom-model-paths-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func write(_ name: String, under directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: url)
        return url
    }

    func testRootAliasesAndDirectChildURLsHaveOneCanonicalInventory() throws {
        let temporary = try temporary()
        defer { try? manager.removeItem(at: temporary) }
        let physical = temporary.appendingPathComponent("physical 模型", isDirectory: true)
        let file = try write("encoder.mlmodelc/weights #%.bin", under: physical)
        let alias = temporary.appendingPathComponent("alias", isDirectory: true)
        try manager.createSymbolicLink(at: alias, withDestinationURL: physical)
        let paths = try FormulaResourceDirectory(alias)
        XCTAssertEqual(try paths.relativePath(of: file), "encoder.mlmodelc/weights #%.bin")
        XCTAssertEqual(try paths.relativePath(of: alias.appendingPathComponent("encoder.mlmodelc/weights #%.bin")),
                       "encoder.mlmodelc/weights #%.bin")
        XCTAssertEqual(try Data(contentsOf: paths.regularFile("encoder.mlmodelc/weights #%.bin")), Data([1, 2, 3]))
        try paths.validateInventory(expected: ["encoder.mlmodelc/weights #%.bin"])
    }

    func testSiblingWithSameTextPrefixIsOutsideTheResourceRoot() throws {
        let temporary = try temporary()
        defer { try? manager.removeItem(at: temporary) }
        let root = temporary.appendingPathComponent("pack", isDirectory: true)
        _ = try write("payload", under: root)
        let outside = try write("payload", under: temporary.appendingPathComponent("pack-other", isDirectory: true))
        let paths = try FormulaResourceDirectory(root)
        XCTAssertThrowsError(try paths.relativePath(of: outside)) { error in
            XCTAssertTrue(error.localizedDescription.contains("escaped its local directory"))
        }
        XCTAssertThrowsError(try paths.relativePath(of: root))
        XCTAssertThrowsError(try FormulaResourceDirectory(URL(string: "https://example.invalid/model")!))
    }

    func testManifestTraversalAndEmptyComponentsAreRejectedBeforeReading() throws {
        let temporary = try temporary()
        defer { try? manager.removeItem(at: temporary) }
        let paths = try FormulaResourceDirectory(temporary)
        for path in ["", ".", "..", "../payload", "/payload", "encoder//payload", "encoder/./payload", "encoder/../payload", "a\0b"] {
            XCTAssertThrowsError(try paths.regularFile(path), path) { error in
                XCTAssertTrue(error.localizedDescription.contains("Invalid compiled formula resource path"), path)
            }
        }
    }

    func testInternalFileAndDirectorySymlinksAreRejectedEvenWhenTheirTargetsAreInside() throws {
        let temporary = try temporary()
        defer { try? manager.removeItem(at: temporary) }
        let root = temporary.appendingPathComponent("pack", isDirectory: true)
        let file = try write("encoder.mlmodelc/payload", under: root)
        let paths = try FormulaResourceDirectory(root)
        for (name, destination, lookup) in [
            ("linked-file", file, "linked-file"),
            ("linked-directory", file.deletingLastPathComponent(), "linked-directory/payload"),
            ("linked-outside", try write("outside", under: temporary), "linked-outside")
        ] {
            let link = root.appendingPathComponent(name)
            try manager.createSymbolicLink(at: link, withDestinationURL: destination)
            XCTAssertThrowsError(try paths.regularFile(lookup)) { error in
                XCTAssertTrue(error.localizedDescription.contains("symlinks are not accepted"))
            }
            XCTAssertThrowsError(try paths.validateInventory(expected: ["encoder.mlmodelc/payload"])) { error in
                XCTAssertTrue(error.localizedDescription.contains("symlinks are not accepted"))
            }
            try manager.removeItem(at: link)
        }
        try paths.validateInventory(expected: ["encoder.mlmodelc/payload"])
    }

    func testUnknownAndMissingFilesStillRejectTheWholeInventory() throws {
        let temporary = try temporary()
        defer { try? manager.removeItem(at: temporary) }
        _ = try write("encoder.mlmodelc/payload", under: temporary)
        let paths = try FormulaResourceDirectory(temporary)
        try paths.validateInventory(expected: ["encoder.mlmodelc/payload"])
        let extra = try write(".unlisted", under: temporary)
        XCTAssertThrowsError(try paths.validateInventory(expected: ["encoder.mlmodelc/payload"])) { error in
            XCTAssertTrue(error.localizedDescription.contains("unlisted or missing files"))
        }
        try manager.removeItem(at: extra)
        XCTAssertThrowsError(try paths.validateInventory(expected: ["encoder.mlmodelc/payload", "decoder.mlmodelc/payload"]))
    }

    func testCancellationPrecedesFilesystemAccess() async throws {
        let cancelled = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try FormulaResourceDirectory(URL(fileURLWithPath: "/no-such-axiom-formula-directory"))
                return false
            } catch is CancellationError { return true }
            catch { return false }
        }.value
        XCTAssertTrue(cancelled)
    }

    #if os(macOS)
    func testDarwinPrivateTmpAndTmpChildrenAreEquivalentInBothDirections() throws {
        let name = "axiom-formula-private-alias-" + UUID().uuidString
        let physical = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent(name, isDirectory: true)
        let alias = URL(fileURLWithPath: "/tmp", isDirectory: true).appendingPathComponent(name, isDirectory: true)
        defer { try? manager.removeItem(at: physical) }
        let file = try write("model.mlmodelc/payload", under: physical)
        let first = try FormulaResourceDirectory(physical), second = try FormulaResourceDirectory(alias)
        XCTAssertEqual(try first.relativePath(of: alias.appendingPathComponent("model.mlmodelc/payload")), "model.mlmodelc/payload")
        XCTAssertEqual(try second.relativePath(of: file), "model.mlmodelc/payload")
        try first.validateInventory(expected: ["model.mlmodelc/payload"])
        try second.validateInventory(expected: ["model.mlmodelc/payload"])
    }
    #endif
}
