import Foundation
import XCTest
import AxiomDocument
import AxiomMath
@testable import AxiomAutomation

/// Changes the real destination only after export passed its first existence
/// check and entered the real LaTeX serializer. Export bytes are never mocked.
private struct CreateDestinationDuringExport: MathFunctionModule {
    let identifier = "test.create-destination-during-export"
    let destination: URL
    let bytes: Data
    let symbolicLinkTarget: URL?

    func install(into engine: inout MathEngine) throws {
        if let symbolicLinkTarget {
            try FileManager.default.createSymbolicLink(at: destination, withDestinationURL: symbolicLinkTarget)
        } else {
            try bytes.write(to: destination, options: .withoutOverwriting)
        }
    }
}

final class ExportFileCommitTests: XCTestCase {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testFileCreatedDuringRealSerializationCannotBeOverwrittenWithoutPermission() throws {
        for explicitFalse in [false, true] {
            let folder = try directory()
            defer { try? FileManager.default.removeItem(at: folder) }
            let destination = folder.appendingPathComponent("课堂 笔记.tex")
            let intervening = Data("New work created by another window while the export was rendering.\n".utf8)
            let module = CreateDestinationDuringExport(destination: destination, bytes: intervening, symbolicLinkTarget: nil)
            let document = WorkspaceDocument(blocks: [MathBlock(kind: .note, source: "Export my complete document")])
            var arguments: [String: JSONValue] = ["document": try .from(document), "format": .string("latex"),
                                                  "destination": .string(destination.path)]
            if explicitFalse { arguments["overwrite"] = .bool(false) }
            XCTAssertThrowsError(try AutomationService(mathModules: [module]).execute(.init(operation: "export", arguments: arguments))) {
                guard case DocumentError.exists(let path) = $0 else { return XCTFail("Expected an exclusive-write conflict, got \($0)") }
                XCTAssertEqual(path, destination.path)
            }
            XCTAssertEqual(try Data(contentsOf: destination), intervening)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [destination.lastPathComponent])
        }
    }

    func testSymlinkCreatedDuringSerializationAndItsTargetArePreserved() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let destination = folder.appendingPathComponent("result.tex")
        let linkedFile = folder.appendingPathComponent("other-work.tex")
        let original = Data("Do not replace my document or its new link.".utf8)
        try original.write(to: linkedFile)
        let module = CreateDestinationDuringExport(destination: destination, bytes: original, symbolicLinkTarget: linkedFile)
        XCTAssertThrowsError(try AutomationService(mathModules: [module]).execute(.init(operation: "export", arguments: [
            "document": try .from(WorkspaceDocument()), "format": .string("latex"),
            "destination": .string(destination.path), "overwrite": .bool(false)
        ]))) {
            guard case DocumentError.exists = $0 else { return XCTFail("Expected the new link to block export, got \($0)") }
        }
        XCTAssertEqual(try Data(contentsOf: linkedFile), original)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: destination.path), linkedFile.path)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)), ["result.tex", "other-work.tex"])
    }

    func testExplicitOverwriteStillExportsACompleteEditableDocument() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let destination = folder.appendingPathComponent("result.tex")
        let module = CreateDestinationDuringExport(destination: destination, bytes: Data("replaceable".utf8), symbolicLinkTarget: nil)
        let document = WorkspaceDocument(title: "完整文档", blocks: [MathBlock(source: "1/3+1/5")])
        let response = try AutomationService(mathModules: [module]).execute(.init(operation: "export", arguments: [
            "document": try .from(document), "format": .string("latex"),
            "destination": .string(destination.path), "overwrite": .bool(true)
        ]))
        XCTAssertEqual(response["completeDocument"], .bool(true))
        let imported = try AutomationService().execute(.init(operation: "import", arguments: ["path": .string(destination.path)]))
        XCTAssertEqual(try imported.decode(WorkspaceDocument.self), document)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["result.tex"])
    }

    func testNewExportsPublishCompleteBytesIncludingEmptyCSVAndRemoveStagingFiles() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let document = WorkspaceDocument(title: "完整文档", blocks: [MathBlock(source: "x+1")])
        let destination = folder.appendingPathComponent("new.axiom")
        _ = try AutomationService().execute(.init(operation: "export", arguments: [
            "document": try .from(document), "format": .string("axiom"), "destination": .string(destination.path)
        ]))
        XCTAssertEqual(try DocumentCodec.decode(Data(contentsOf: destination)), document)

        let emptyTable = WorkspaceDocument(blocks: [MathBlock(kind: .table, table: TableData(columns: [], rows: []))])
        let csv = folder.appendingPathComponent("empty.csv")
        _ = try AutomationService().execute(.init(operation: "export", arguments: [
            "document": try .from(emptyTable), "format": .string("csv"), "destination": .string(csv.path)
        ]))
        XCTAssertEqual(try Data(contentsOf: csv), Data())
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)), ["new.axiom", "empty.csv"])
    }
}
