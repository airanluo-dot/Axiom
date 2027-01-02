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

    /// Resolve directory aliases without following a destination symlink: the
    /// conflict must identify the requested entry, not that link's target.
    private func canonicalEntryPath(_ url: URL) -> String {
        url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
            .appendingPathComponent(url.lastPathComponent, isDirectory: false).path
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
                XCTAssertEqual(self.canonicalEntryPath(URL(fileURLWithPath: path)), self.canonicalEntryPath(destination))
            }
            XCTAssertEqual(try Data(contentsOf: destination), intervening)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [destination.lastPathComponent])
        }
    }

    func testFileCreatedDuringSerializationThroughParentAliasRetainsItsCanonicalIdentity() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let physical = folder.appendingPathComponent("physical", isDirectory: true)
        let alias = folder.appendingPathComponent("alias", isDirectory: true)
        try FileManager.default.createDirectory(at: physical, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: physical)
        let destination = alias.appendingPathComponent("课堂 笔记.tex")
        let intervening = Data("Keep the document created through the parent directory alias.".utf8)
        let module = CreateDestinationDuringExport(destination: destination, bytes: intervening, symbolicLinkTarget: nil)
        XCTAssertThrowsError(try AutomationService(mathModules: [module]).execute(.init(operation: "export", arguments: [
            "document": try .from(WorkspaceDocument()), "format": .string("latex"),
            "destination": .string(destination.path), "overwrite": .bool(false)
        ]))) {
            guard case DocumentError.exists(let path) = $0 else { return XCTFail("Expected an exclusive-write conflict, got \($0)") }
            XCTAssertEqual(self.canonicalEntryPath(URL(fileURLWithPath: path)), self.canonicalEntryPath(destination))
        }
        XCTAssertEqual(try Data(contentsOf: destination), intervening)
        XCTAssertEqual(try Data(contentsOf: physical.appendingPathComponent(destination.lastPathComponent)), intervening)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: alias.path), physical.path)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: physical.path), [destination.lastPathComponent])
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)), ["physical", "alias"])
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
            guard case DocumentError.exists(let path) = $0 else { return XCTFail("Expected the new link to block export, got \($0)") }
            XCTAssertEqual(self.canonicalEntryPath(URL(fileURLWithPath: path)), self.canonicalEntryPath(destination))
            XCTAssertNotEqual(self.canonicalEntryPath(URL(fileURLWithPath: path)), self.canonicalEntryPath(linkedFile))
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

    func testUnicodeDestinationPublishesCompleteBytes() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let destination = folder.appendingPathComponent("课堂 😀 100% 笔记.axiom")
        let document = WorkspaceDocument(title: "中文与 Unicode 路径", blocks: [MathBlock(source: "1/3+1/5")])
        _ = try AutomationService().execute(.init(operation: "export", arguments: [
            "document": try .from(document), "format": .string("axiom"), "destination": .string(destination.path)
        ]))
        XCTAssertEqual(try DocumentCodec.decode(Data(contentsOf: destination)), document)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [destination.lastPathComponent])
    }

    func testConcurrentNewExportsPublishExactlyOneWholePayload() async throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let destination = folder.appendingPathComponent("concurrent.dat")
        let payloads: [Data] = (0..<4).map { (index: Int) -> Data in
            let size: Int = 2 * 1024 * 1024 + index
            let byte: UInt8 = UInt8(index + 1)
            return Data(repeating: byte, count: size)
        }
        let outcomes = await withTaskGroup(of: (Int, Result<Void, Error>).self) { group in
            for (index, payload) in payloads.enumerated() {
                group.addTask {
                    (index, Result { try ExportFileCommit.write(payload, to: destination, overwrite: false) })
                }
            }
            var outcomes: [(Int, Result<Void, Error>)] = []
            for await outcome in group { outcomes.append(outcome) }
            return outcomes
        }
        var winners: [Int] = []
        for (index, result) in outcomes {
            switch result {
            case .success: winners.append(index)
            case .failure(let error):
                guard case DocumentError.exists(let path) = error else {
                    XCTFail("Expected an exclusive-write conflict, got \(error)")
                    continue
                }
                XCTAssertEqual(canonicalEntryPath(URL(fileURLWithPath: path)), canonicalEntryPath(destination))
            }
        }
        XCTAssertEqual(winners.count, 1)
        let winner = try XCTUnwrap(winners.first)
        XCTAssertEqual(try Data(contentsOf: destination), payloads[winner])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [destination.lastPathComponent])
    }

    func testWindowsFileURLConversionPreservesDriveLettersAndUnicode() throws {
        for address in ["file:///C:/Users/%E7%BD%97/My%20Notes.axiom", "file://localhost/C:/Users/%E7%BD%97/My%20Notes.axiom"] {
            let url = try XCTUnwrap(URL(string: address))
            XCTAssertEqual(try ExportFileCommit.windowsFileSystemPath(url), #"C:\Users\罗\My Notes.axiom"#)
        }
        let url = try XCTUnwrap(URL(string: "file:///D:/%F0%9F%98%80%20100%25.axiom"))
        XCTAssertEqual(try ExportFileCommit.windowsFileSystemPath(url), #"D:\😀 100%.axiom"#)
    }

    func testWindowsFileURLConversionPreservesUNCServerAndShare() throws {
        for address in ["file://server/share/%E8%AF%BE%E5%A0%82%20notes.axiom", "file:////server/share/%E8%AF%BE%E5%A0%82%20notes.axiom"] {
            let url = try XCTUnwrap(URL(string: address))
            XCTAssertEqual(try ExportFileCommit.windowsFileSystemPath(url), #"\\server\share\课堂 notes.axiom"#)
            XCTAssertEqual(try ExportFileCommit.windowsFileSystemPath(url.deletingLastPathComponent().appendingPathComponent(".axiom-export-test")),
                           #"\\server\share\.axiom-export-test"#)
        }
    }

    func testWindowsFileURLConversionRejectsNetworkURLs() throws {
        let url = try XCTUnwrap(URL(string: "https://server/share/document.axiom"))
        XCTAssertThrowsError(try ExportFileCommit.windowsFileSystemPath(url)) { error in
            XCTAssertEqual((error as? CocoaError)?.code, .fileWriteInvalidFileName)
        }
    }
}
