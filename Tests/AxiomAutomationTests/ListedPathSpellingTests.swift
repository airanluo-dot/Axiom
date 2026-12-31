import AxiomDocument
import Foundation
import XCTest
@testable import AxiomAutomation

/// FileManager can return canonicalized parents (for example, /private/var)
/// even when the user selected the same directory through a different URL.
final class ListedPathSpellingTests: XCTestCase {
    private func withNames(_ check: (URL, URL) throws -> Void) throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: temp) }
        let parent = temp.appendingPathComponent("actual/unaliased", isDirectory: true)
        let chosen = temp.appendingPathComponent("selected", isDirectory: true)
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: chosen, withDestinationURL: parent)
        let root = parent.appendingPathComponent("工作 区", isDirectory: true)
        let original = root.appendingPathComponent("first.axiom")
        try DocumentStore().save(.init(title: "原始"), to: original)
        try DocumentStore().save(.init(title: "嵌套"), to: root.appendingPathComponent("二/三/inside.axiom"))
        try fm.createSymbolicLink(atPath: root.appendingPathComponent("alias.axiom").path,
                                  withDestinationPath: "first.axiom")
        try check(root, chosen.appendingPathComponent("工作 区", isDirectory: true))
    }

    func testDirectReaderKeepsTheRequestedParentAndTheAliasName() throws {
        try withNames { _, chosen in
            let direct = ["alias.axiom", "first.axiom"].map { chosen.appendingPathComponent($0) }
            let nested = chosen.appendingPathComponent("二/三/inside.axiom")
            XCTAssertEqual(try DocumentStore().list(in: chosen, recursive: false), direct)
            XCTAssertEqual(try DocumentStore().list(in: chosen), (direct + [nested]).sorted { $0.path < $1.path })
        }
    }

    func testScopedReaderDoesNotRewriteAbsoluteOrRelativeDirectoryNames() throws {
        try withNames { actual, chosen in
            let service = AutomationService(rootURL: chosen)
            for (name, root) in [(".", chosen), (chosen.path, chosen), (actual.path, actual)] {
                let results = try service.execute(.init(operation: "document.list",
                    arguments: ["path": .string(name)])).decode([String].self)
                let expected = ["alias.axiom", "first.axiom", "二/三/inside.axiom"].map {
                    root.appendingPathComponent($0).path
                }.sorted()
                XCTAssertEqual(results, expected)
                for path in results {
                    let doc = try service.execute(.init(operation: "document.open",
                        arguments: ["path": .string(path)])).decode(WorkspaceDocument.self)
                    XCTAssertEqual(doc.title, path.hasSuffix("inside.axiom") ? "嵌套" : "原始")
                }
            }
        }
    }

    func testDirectoryEntriesKeepTheSelectedNameAndReportLinkTypes() throws {
        try withNames { _, chosen in
            let service = AutomationService(rootURL: chosen)
            let result = try service.execute(.init(operation: "directory.list",
                arguments: ["path": .string("."), "recursive": .bool(true)]))
            XCTAssertEqual(result["path"].stringValue, chosen.path)
            let entries = try result["entries"].decode([DocumentDirectoryEntry].self)
            XCTAssertEqual(entries, try DocumentStore().directoryEntries(in: chosen, recursive: true))
            XCTAssertTrue(entries.allSatisfy { $0.path.hasPrefix(chosen.path + "/") })
            XCTAssertEqual(entries.first { $0.name == "alias.axiom" }?.kind, .symbolicLink)
            XCTAssertEqual(entries.first { $0.name == "二" }?.kind, .directory)
            XCTAssertEqual(entries.first { $0.name == "inside.axiom" }?.path,
                           chosen.appendingPathComponent("二/三/inside.axiom").path)
            let child = try service.execute(.init(operation: "document.list",
                arguments: ["path": .string("./二/三")])).decode([String].self)
            XCTAssertEqual(child, [chosen.appendingPathComponent("二/三/inside.axiom").path])
        }
    }

    func testRetargetedRootDoesNotPublishPathsOutsideTheOriginalAuthorization() throws {
        try withNames { actual, chosen in
            let service = AutomationService(rootURL: chosen)
            let link = chosen.deletingLastPathComponent()
            let other = link.deletingLastPathComponent().appendingPathComponent("other")
            try DocumentStore().save(.init(title: "外部"), to: other.appendingPathComponent("工作 区/outside.axiom"))
            let manager = FileManager.default
            try manager.removeItem(at: link)
            try manager.createSymbolicLink(at: link, withDestinationURL: other)
            for operation in ["document.list", "directory.list"] {
                for location in [".", chosen.path] {
                    XCTAssertThrowsError(try service.execute(.init(operation: operation,
                        arguments: ["path": .string(location)])))
                }
            }
            XCTAssertEqual(try DocumentStore().load(from: actual.appendingPathComponent("first.axiom")).title, "原始")
        }
    }
}
