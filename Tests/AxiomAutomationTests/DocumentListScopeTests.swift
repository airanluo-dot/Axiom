import AxiomDocument
import Foundation
import XCTest
@testable import AxiomAutomation

final class DocumentListScopeTests: XCTestCase {
    func testOnlyUsableAliasesAreReturnedAndDepthIsExplicit() throws {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let root = parent.appendingPathComponent("教学资料")
        defer { try? fm.removeItem(at: parent) }
        let doc = root.appendingPathComponent("子目录/例子.axiom")
        let outside = parent.appendingPathComponent("other.axiom")
        let saved = try DocumentStore().save(WorkspaceDocument(title: "原文"), to: doc)
        try DocumentStore().save(WorkspaceDocument(title: "另一目录"), to: outside)
        let links = ["inside.axiom": "子目录/例子.axiom", "also.axiom": "inside.axiom",
                     "loop.axiom": "loop.axiom", "missing.axiom": "gone.axiom",
                     "other.axiom": "../other.axiom", "directory.axiom": "子目录"]
        for (alias, target) in links {
            try fm.createSymbolicLink(atPath: root.appendingPathComponent(alias).path, withDestinationPath: target)
        }
        let service = AutomationService(rootURL: root)
        let direct = ["also.axiom","inside.axiom"].map { root.appendingPathComponent($0).path }
        for recursive in [false, true] {
            let paths = try service.execute(.init(operation: "document.list",
                arguments: ["recursive": .bool(recursive)])).decode([String].self)
            XCTAssertEqual(paths, (direct + (recursive ? [doc.path] : [])).sorted())
            for file in paths {
                let opened = try service.execute(.init(operation: "document.open",
                    arguments: ["path": .string(file)])).decode(WorkspaceDocument.self)
                XCTAssertEqual(opened, saved)
            }
        }
        XCTAssertThrowsError(try service.execute(.init(operation: "document.list",
            arguments: ["recursive": .string("false")])))
        XCTAssertThrowsError(try service.execute(.init(operation: "document.open",
            arguments: ["path": .string("other.axiom")])))
        XCTAssertEqual(try DocumentStore().load(from: outside).title, "另一目录")
    }

    func testCancellationPreventsEnumeration() async throws {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try DocumentStore().list(in: FileManager.default.temporaryDirectory)
        }
        do {
            _ = try await task.value
            XCTFail("A cancelled listing must not return a partial array")
        } catch is CancellationError { }
    }
}
