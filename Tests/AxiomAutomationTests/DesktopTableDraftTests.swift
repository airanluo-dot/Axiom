import Foundation
import XCTest
import AxiomDocument
@testable import AxiomAutomation

@MainActor
final class DesktopTableDraftTests: XCTestCase {
    private func send(_ studio: DesktopStudio, _ arguments: [String: JSONValue]) async throws -> JSONValue {
        let line = String(decoding: try JSONEncoder().encode(arguments), as: UTF8.self)
        return try JSONDecoder().decode(JSONValue.self, from: await studio.respond(line))
    }

    func testDraftColumnOrderAndValuesPreviewWithoutApplying() async throws {
        let studio = try DesktopStudio()
        let added = try await send(studio, ["op": .string("add"), "kind": .string("table"),
            "source": .string("height\tweight\n1\t10\n2\t20\n3\t30")])
        let id = added["result"]["blockID"]
        let source = "weight\theight\n10\t1\n20\t2\n90\t9"
        let preview = try await send(studio, ["op": .string("tableDraft"), "source": .string(source)])
        let table = try preview["result"].decode(TableData.self)
        XCTAssertEqual(table.columns, ["weight", "height"])
        XCTAssertEqual(try table.numericColumn(0), [10, 20, 90])
        XCTAssertEqual(try table.numericColumn(1), [1, 2, 9])
        let beforeApply = try await send(studio, ["op": .string("state")])
        XCTAssertEqual(beforeApply["document"], added["document"], "Opening or cancelling a form must not commit the draft")
        XCTAssertEqual(beforeApply["workspace"]["selected"], added["workspace"]["selected"])

        _ = try await send(studio, ["op": .string("update"), "id": id,
            "kind": .string("table"), "source": .string(source)])
        let result = try await send(studio, ["op": .string("tool"), "id": id,
            "name": .string("statistics"), "arguments": .object(["op": .string("summary")]),
            "tableColumns": .array([.number(2)])])
        XCTAssertEqual(result["result"]["mean"], .number(4))
    }

    func testMalformedDraftPreviewPreservesDocumentAndSelection() async throws {
        let studio = try DesktopStudio()
        let added = try await send(studio, ["op": .string("add"), "kind": .string("table"),
            "source": .string("sample\n1\n2\n3")])
        do {
            _ = try await send(studio, ["op": .string("tableDraft"), "source": .string("sample\n\"unfinished")])
            XCTFail("A malformed quoted table draft must be rejected")
        } catch {
            XCTAssertTrue(String(describing: error).contains("Unclosed quoted"), "The shared table parser must diagnose the malformed draft")
        }
        let retained = try await send(studio, ["op": .string("state")])
        XCTAssertEqual(retained["document"], added["document"])
        XCTAssertEqual(retained["workspace"]["selected"], added["workspace"]["selected"])
    }

    func testNewUnappliedTableCanPreviewColumnsWithoutCreatingRow() async throws {
        let studio = try DesktopStudio()
        let original = try await send(studio, ["op": .string("state")])
        let preview = try await send(studio, ["op": .string("tableDraft"),
            "source": .string("\"first\tname\"\tsecond\n1\t2\n3\t4")])
        let table = try preview["result"].decode(TableData.self)
        XCTAssertEqual(table.columns, ["first\tname", "second"])
        XCTAssertEqual(try table.numericColumn(1), [2, 4])
        let unchanged = try await send(studio, ["op": .string("state")])
        XCTAssertEqual(unchanged["document"], original["document"])
        XCTAssertEqual(unchanged["workspace"]["rows"].arrayValue?.count, 0)
    }
}
