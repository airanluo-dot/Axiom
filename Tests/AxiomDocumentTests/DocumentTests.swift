import XCTest
@testable import AxiomDocument

final class DocumentTests: XCTestCase {
    func testQuotedCSVAndTSVRoundtrip() throws {
        let table = TableData(columns: ["x", "text"], rows: [["1", "comma, quote\" and\nnewline"], ["2", ""], ["3", "制表\t符"]])
        XCTAssertEqual(try DelimitedText.decode(DelimitedText.encode(table)), table)
        XCTAssertEqual(try DelimitedText.decode(DelimitedText.encode(table, delimiter: "\t"), delimiter: "\t"), table)
        XCTAssertThrowsError(try DelimitedText.decode("a,b\n\"open,quote"))
        XCTAssertThrowsError(try DelimitedText.decode("a,b\n1,2,3\n"))
    }
    func testOpenDocumentRoundtripAndFutureSchema() throws {
        let original = WorkspaceDocument(title: "预备微积分", blocks: [MathBlock(source: "1/3"), MathBlock(kind: .note, source: "Domain x ≠ 0"), MathBlock(kind: .image, asset: .init(name: "bytes.bin", mimeType: "application/octet-stream", data: Data([0, 1, 255])))])
        XCTAssertEqual(try DocumentCodec.decode(DocumentCodec.encode(original)), original)
        var future = original; future.schemaVersion = 99
        XCTAssertThrowsError(try DocumentCodec.encode(future))
        var duplicate = original; duplicate.blocks.append(original.blocks[0]); XCTAssertThrowsError(try duplicate.validated())
    }
    func testRevisionPreventsLostExternalEdits() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("study.axiom"), store = DocumentStore()
        let first = try store.save(WorkspaceDocument(title: "first"), to: file)
        var second = first; second.title = "external edit"
        let saved = try store.save(second, to: file, expectedRevision: first.revision)
        XCTAssertNotEqual(first.revision, saved.revision)
        XCTAssertThrowsError(try store.save(first, to: file, expectedRevision: first.revision))
        XCTAssertThrowsError(try store.save(first, to: file))
        XCTAssertEqual(try store.load(from: file).title, "external edit")
    }
    func testHistoryAndSearchPreserveIdentity() {
        let document = WorkspaceDocument(blocks: [MathBlock(kind: .note, source: "定义域 domain"), MathBlock(kind: .table, table: .init(columns: ["term"], rows: [["derivative"]]))])
        var history = DocumentHistory(document); var edited = document; edited.title = "Changed"
        history.replace(with: edited); history.undo(); XCTAssertEqual(history.current, document)
        history.redo(); XCTAssertEqual(history.current, edited)
        XCTAssertEqual(document.search("DOMAIN").count, 1); XCTAssertEqual(document.search("derivative").count, 1)
        XCTAssertEqual(document.search("TERM").map(\.id), [document.blocks[1].id])
    }
}

