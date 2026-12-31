import Foundation
import XCTest
@testable import AxiomDocument

final class OfflineLibraryTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func testFullIndexOpensAndFindsChineseEnglishAndPluginTerms() throws {
        let library = try OfflineLibrary(resources: root)
        XCTAssertEqual(library.pages.first?.id, "Docs/OfflineGuide.md")
        XCTAssertEqual(library.pages.compactMap(\.example).count, 2)
        XCTAssertEqual(library.pages.filter { $0.section == "JSON Schema" }.count, DocumentSchemas.Name.allCases.count)
        let api = try XCTUnwrap(library.pages.first { $0.id == "Docs/AgentAPI.md" })
        XCTAssertTrue(api.matches("  LeArNiNg.TeRmS "))
        XCTAssertTrue(api.matches("驻点"))
        XCTAssertTrue(api.matches("   "))
        XCTAssertFalse(api.matches("不存在的检索词 xyzzy"))
        XCTAssertTrue(library.pages.contains { $0.matches("smoothstep") })
        let relative = try XCTUnwrap(URL(string: "../Examples/ParabolaAndLine.axiom", relativeTo: api.url))
        XCTAssertEqual(library.page(at: relative)?.example?.blocks.map(\.source), ["y=(x²−4)/2", "y=x+2"])
        XCTAssertNil(library.page(at: root.appendingPathComponent("Docs/DevelopmentProgress.md")))
        XCTAssertNil(library.page(at: try XCTUnwrap(URL(string: "https://example.com/Docs/AgentAPI.md"))))
        XCTAssertNil(library.page(at: try XCTUnwrap(URL(string: "file://machine" + api.url.path))))
    }

    func testExampleIsAnIndependentEditableDocumentAndNeverOverwritesExistingWork() throws {
        let library = try OfflineLibrary(resources: root)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        for page in library.pages where page.example != nil {
            let before = try Data(contentsOf: page.url)
            let original = try DocumentCodec.decode(before)
            let copy = folder.appendingPathComponent("学习 副本 " + page.url.lastPathComponent)
            let saved = try page.saveExample(to: copy)
            XCTAssertEqual(try DocumentStore().load(from: copy), saved)
            XCTAssertNotEqual(saved.id, original.id)
            XCTAssertNotEqual(saved.revision, original.revision)
            XCTAssertEqual(saved.blocks, original.blocks)
            XCTAssertEqual(saved.settings, original.settings)
            var edited = saved
            edited.title = "笔记"
            let changed = try DocumentStore().save(edited, to: copy, expectedRevision: saved.revision)
            XCTAssertThrowsError(try page.saveExample(to: copy))
            XCTAssertEqual(try DocumentStore().load(from: copy), changed)
            XCTAssertEqual(try Data(contentsOf: page.url), before)
        }
        let guide = try XCTUnwrap(library.pages.first)
        let target = folder.appendingPathComponent("不可写.axiom")
        XCTAssertThrowsError(try guide.saveExample(to: target))
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }

    func testUnrecognizedIndexVersionsRepeatedPagesAndLinkedFilesAreRejected() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let docs = folder.appendingPathComponent("Docs")
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let guide = docs.appendingPathComponent("Guide.md")
        try "本地内容".write(to: guide, atomically: true, encoding: .utf8)
        func load(_ names: [String], version: Int = 1) throws -> OfflineLibrary {
            let items = names.map { ["section": "测试", "title": "文档", "path": $0] }
            let bytes = try JSONSerialization.data(withJSONObject: ["schemaVersion": version, "items": items])
            try bytes.write(to: docs.appendingPathComponent("OfflineLibrary.json"))
            return try OfflineLibrary(resources: folder)
        }
        XCTAssertEqual(try load(["Docs/Guide.md"]).pages.first?.content, "本地内容")
        XCTAssertThrowsError(try load(["Docs/Guide.md"], version: 2))
        XCTAssertThrowsError(try load(["Docs/Guide.md", "Docs/Guide.md"]))
        XCTAssertThrowsError(try load(["Docs/../Docs/Guide.md"]))
        XCTAssertThrowsError(try load(["file:///etc/hosts"]))
        let alias = docs.appendingPathComponent("Linked.md")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: guide)
        XCTAssertThrowsError(try load(["Docs/Linked.md"]))
    }
}
