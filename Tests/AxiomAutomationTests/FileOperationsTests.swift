import Foundation
import XCTest
import AxiomDocument
@testable import AxiomAutomation

final class FileOperationsTests: XCTestCase {
    private func directory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.standardizedFileURL.resolvingSymlinksInPath()
    }

    func testSharedFileOperationsResolveBothPathsInsideTheConfiguredRoot() throws {
        let root = try directory(), outside = try directory()
        defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: outside) }
        let service = AutomationService(rootURL: root)
        let document = try service.execute(.init(operation: "document.create", arguments: ["path": .string("source.axiom")])).decode(WorkspaceDocument.self)
        let source = root.appendingPathComponent("source.axiom")
        let original = try Data(contentsOf: source)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("outside"), withDestinationURL: outside)
        let requests: [AutomationRequest] = [
            .init(operation: "document.copy", arguments: ["path": .string("source.axiom"), "destination": .string("outside/copy.axiom")]),
            .init(operation: "document.move", arguments: ["path": .string("source.axiom"), "destination": .string("outside/move.axiom"), "expectedRevision": .string(document.revision.uuidString)]),
            .init(operation: "document.copy", arguments: ["path": .string(outside.appendingPathComponent("source.axiom").path), "destination": .string("copy.axiom")]),
            .init(operation: "document.trash", arguments: ["path": .string("outside/source.axiom"), "expectedRevision": .string(document.revision.uuidString)]),
            .init(operation: "directory.create", arguments: ["path": .string("outside/new")]),
            .init(operation: "directory.list", arguments: ["path": .string("outside")]),
        ]
        for request in requests {
            XCTAssertThrowsError(try service.execute(request)) { error in
                guard case AutomationError.pathOutsideRoot = error else { return XCTFail("Expected configured root rejection, got \(error)") }
            }
        }
        XCTAssertEqual(try Data(contentsOf: source), original)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: outside.path).isEmpty)
    }

    func testFileToolsPublishActualRequiredFieldsAndResultSchemas() throws {
        let names = ["document.move", "document.copy", "document.trash", "directory.create", "directory.list"]
        for name in names {
            let tool = try XCTUnwrap(ToolRegistry.tools.first { $0.name == name })
            let required = Set(tool.inputSchema["required"].arrayValue?.compactMap { $0.stringValue } ?? [])
            XCTAssertTrue(required.contains("path"))
            if name == "document.move" || name == "document.trash" {
                XCTAssertTrue(required.contains("expectedRevision"))
            }
            if name == "document.copy" || name == "document.move" {
                XCTAssertTrue(required.contains("destination"))
            }
            XCTAssertEqual(tool.outputSchema?["type"], .string("object"))
            XCTAssertEqual(tool.annotations["readOnlyHint"], .bool(name == "directory.list"))
            XCTAssertEqual(tool.annotations["destructiveHint"], .bool(name != "directory.list"))
        }
        let directory = try XCTUnwrap(ToolRegistry.tools.first { $0.name == "directory.list" })
        XCTAssertEqual(directory.inputSchema["properties"]["maximumItems"]["maximum"], .number(100_000))
        XCTAssertEqual(directory.inputSchema["properties"]["recursive"]["type"], .string("boolean"))
    }

    func testAsyncBatchUsesSharedFileOperationsAndKeepsIndependentFailures() async throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let service = AutomationService(rootURL: root)
        let source = try service.execute(.init(operation: "document.create", arguments: ["path": .string("source.axiom"), "title": .string("original")])).decode(WorkspaceDocument.self)
        let protected = try service.execute(.init(operation: "document.create", arguments: ["path": .string("protected.axiom"), "title": .string("protected")])).decode(WorkspaceDocument.self)
        let requests: [AutomationRequest] = [
            .init(operation: "document.copy", arguments: ["path": .string("source.axiom"), "destination": .string("protected.axiom"), "expectedRevision": .string(source.revision.uuidString)]),
            .init(operation: "directory.create", arguments: ["path": .string("lessons")]),
            .init(operation: "document.copy", arguments: ["path": .string("source.axiom"), "destination": .string("lessons/copy.axiom"), "expectedRevision": .string(source.revision.uuidString)]),
            .init(operation: "document.move", arguments: ["path": .string("lessons/copy.axiom"), "destination": .string("lessons/renamed.axiom"), "expectedRevision": .string(source.revision.uuidString)]),
        ]
        let result = try await service.executeAsync(.init(operation: "batch", arguments: ["requests": try .from(requests)]))
        XCTAssertEqual(result["atomic"], .bool(false))
        let results = try XCTUnwrap(result["results"].arrayValue)
        XCTAssertEqual(results.map { $0["ok"] }, [.bool(false), .bool(true), .bool(true), .bool(true)])
        XCTAssertEqual(try DocumentStore().load(from: root.appendingPathComponent("source.axiom")), source)
        XCTAssertEqual(try DocumentStore().load(from: root.appendingPathComponent("protected.axiom")), protected)
        XCTAssertEqual(try DocumentStore().load(from: root.appendingPathComponent("lessons/renamed.axiom")), source)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("lessons/copy.axiom").path))
    }
}
