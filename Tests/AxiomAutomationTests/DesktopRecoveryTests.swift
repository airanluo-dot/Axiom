import Foundation
import XCTest
import AxiomDocument
@testable import AxiomAutomation

@MainActor
final class DesktopRecoveryTests: XCTestCase {
    private func directory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.standardizedFileURL.resolvingSymlinksInPath()
    }

    private func send(_ studio: DesktopStudio, _ arguments: [String: JSONValue]) async throws -> JSONValue {
        let line = String(decoding: try JSONEncoder().encode(arguments), as: UTF8.self)
        return try JSONDecoder().decode(JSONValue.self, from: await studio.respond(line))
    }

    func testRecoveryFileRequiresSaveAsWithoutChangingItsOriginal() async throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let document = WorkspaceDocument(title: "Recovered work", blocks: [
            MathBlock(source: "8+7"), MathBlock(kind: .note, title: "草稿 · 未应用", source: "8+")
        ])
        let original = try DocumentCodec.encode(document)
        let source = root.appendingPathComponent("Recovery.axiom")
        try original.write(to: source)
        let studio = try DesktopStudio(rootURL: root)
        let reply = try await send(studio, ["op": .string("recover"), "path": .string(source.path)])
        XCTAssertEqual(reply["workspace"]["dirty"], .bool(true))
        XCTAssertEqual(reply["workspace"]["path"], .null)
        XCTAssertEqual(reply["workspace"]["rows"].arrayValue?.first?["value"], .string("15"))
        XCTAssertEqual(try reply["document"].decode(WorkspaceDocument.self), document)
        XCTAssertEqual(try Data(contentsOf: source), original)

        do {
            _ = try await send(studio, ["op": .string("save")])
            XCTFail("Recovery must not save into the source copy without a destination")
        } catch { XCTAssertEqual(try Data(contentsOf: source), original) }
        let stillRecovered = try await send(studio, ["op": .string("state")])
        XCTAssertEqual(stillRecovered["workspace"]["dirty"], .bool(true))

        let destination = root.appendingPathComponent("Saved.axiom")
        let saved = try await send(studio, ["op": .string("save"), "path": .string(destination.path)])
        XCTAssertEqual(saved["workspace"]["dirty"], .bool(false))
        XCTAssertEqual(saved["workspace"]["path"], .string(destination.path))
        var persisted = try DocumentStore().load(from: destination)
        persisted.revision = document.revision
        XCTAssertEqual(persisted, document)
        XCTAssertEqual(try Data(contentsOf: source), original)
    }

    func testRecoveryCannotBeDiscardedWithoutExplicitConsent() async throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let document = WorkspaceDocument(title: "Recovered unsaved", blocks: [MathBlock(source: "17")])
        let source = root.appendingPathComponent("Recovery.axiom")
        let original = try DocumentCodec.encode(document)
        try original.write(to: source)
        let studio = try DesktopStudio(rootURL: root)
        _ = try await send(studio, ["op": .string("recover"), "path": .string(source.path)])
        do {
            _ = try await send(studio, ["op": .string("new")])
            XCTFail("Recovered content was silently replaced by an empty document")
        } catch {}
        let retained = try await send(studio, ["op": .string("state")])
        XCTAssertEqual(retained["workspace"]["dirty"], .bool(true))
        XCTAssertEqual(try retained["document"].decode(WorkspaceDocument.self), document)
        let discarded = try await send(studio, ["op": .string("new"), "discard": .bool(true)])
        XCTAssertEqual(discarded["workspace"]["rows"].arrayValue?.count, 0)
        XCTAssertEqual(try Data(contentsOf: source), original)
    }

    func testOrdinaryExampleRemainsCleanAndDetachedFromSource() async throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let document = WorkspaceDocument(title: "Example", blocks: [MathBlock(source: "8+7")])
        let original = try DocumentCodec.encode(document)
        let source = root.appendingPathComponent("Example.axiom")
        try original.write(to: source)
        let studio = try DesktopStudio(rootURL: root)
        let reply = try await send(studio, ["op": .string("example"), "path": .string(source.path)])
        XCTAssertEqual(reply["workspace"]["dirty"], .bool(false))
        XCTAssertEqual(reply["workspace"]["path"], .null)
        XCTAssertNotEqual(try reply["document"].decode(WorkspaceDocument.self).id, document.id)
        XCTAssertEqual(try Data(contentsOf: source), original)
        _ = try await send(studio, ["op": .string("new")])
    }
}
