import XCTest
@testable import AxiomDocument

final class DelimitedUnicodeTests: XCTestCase {
    /// Swift String equality accepts distinct NFC and NFD spellings. Check the bytes.
    private func bytes(_ cells: [[String]]) -> [[[UInt8]]] {
        cells.map { $0.map { Array($0.utf8) } }
    }

    func testDelimiterQuoteAndCombiningScalarRemainSeparate() throws {
        for separator: Character in [",", "\t", "🧑‍🔬"] {
            let mark = "\u{301}"
            let data = TableData(columns: ["\u{FEFF}literal", mark + "name", "second"],
                                 rows: [["a", mark, "x\"\u{301}y"],
                                        ["\"\u{301}", "é", "e\u{301}"],
                                        [String(separator) + mark, "\r\n", ""]])
            let encoded = DelimitedText.encode(data, delimiter: separator)
            let parsed = try DelimitedText.decode(encoded, delimiter: separator)
            XCTAssertEqual(bytes([parsed.columns] + parsed.rows), bytes([data.columns] + data.rows))
        }
    }

    func testOnlyTheInitialFileBOMIsConsumed() throws {
        let table = try DelimitedText.decode("\u{FEFF}\"\u{FEFF}x\",b\r\n\u{FEFF}1,\"c\"\r\n")
        XCTAssertEqual(bytes([table.columns] + table.rows), bytes([["\u{FEFF}x", "b"], ["\u{FEFF}1", "c"]]))
        let twice = try DelimitedText.decode("\u{FEFF}\u{FEFF}x")
        XCTAssertEqual(bytes([twice.columns]), bytes([["\u{FEFF}x"]]))
        XCTAssertEqual(try DelimitedText.decode("\u{FEFF}"), .init(columns: []))
    }

    func testEmptyFileIsDistinctFromSingleEmptyField() throws {
        let empty = TableData(columns: [])
        XCTAssertEqual(DelimitedText.encode(empty), "")
        XCTAssertEqual(try DelimitedText.decode(""), empty)
        let one = TableData(columns: [""], rows: [[""], [""]])
        XCTAssertEqual(DelimitedText.encode(one), "\"\"\r\n\"\"\r\n\"\"\r\n")
        XCTAssertEqual(try DelimitedText.decode(DelimitedText.encode(one)), one)
        XCTAssertEqual(try DelimitedText.decode("\"\""), TableData(columns: [""]))
    }

    func testForeignRecordBoundariesAndNoHeaderRetainAllFields() throws {
        let source = "\"a\r\nb\",\"\u{301}c\",\rsecond,\"x\"\"\u{301}y\",\nlast,,"
        let table = try DelimitedText.decode(source, hasHeader: false)
        XCTAssertEqual(table.columns, ["Column 1", "Column 2", "Column 3"])
        XCTAssertEqual(bytes(table.rows), bytes([["a\r\nb", "\u{301}c", ""], ["second", "x\"\u{301}y", ""], ["last", "", ""]]))
    }

    func testMalformedQuotingCannotHideBehindCombiningScalars() {
        for input in ["a\"\u{301}", "\"a\"\u{301}", "\"a\"\"b", "\"x\" trailing", "\"x\"\r\n1,2", "a\"b"] {
            XCTAssertThrowsError(try DelimitedText.decode(input), input)
        }
    }
}
