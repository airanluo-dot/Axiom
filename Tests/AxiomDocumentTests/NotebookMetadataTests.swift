import XCTest
@testable import AxiomDocument

final class NotebookMetadataTests: XCTestCase {
    func testColumnLayoutRoundtripsAndRejectsOrphanedBlocks() throws {
        let legacy = WorkspaceDocument(blocks: [MathBlock(kind: .note, source: "A note")])
        XCTAssertEqual(try DocumentCodec.decode(DocumentCodec.encode(legacy)), legacy)
        XCTAssertNil(legacy.settings.notebookColumns)

        var columns = legacy
        columns.settings.notebookColumns = 4
        columns.blocks[0].column = 3
        XCTAssertEqual(try DocumentCodec.decode(DocumentCodec.encode(columns)), columns)
        columns.settings.notebookColumns = 3
        XCTAssertThrowsError(try columns.validated())
        columns.blocks[0].column = -1
        XCTAssertThrowsError(try columns.validated())
        columns.settings.notebookColumns = 5
        columns.blocks[0].column = 0
        XCTAssertThrowsError(try columns.validated())
    }
}
