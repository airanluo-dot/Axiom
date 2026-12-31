import XCTest
import AxiomDocument
@testable import AxiomAutomation

final class WorkspaceFieldEntryPointTests: XCTestCase {
    func testTextAndInlineDocumentInputsRejectUnknownFieldsBeforeMutation() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = AutomationService(rootURL: root)
        let original = WorkspaceDocument(blocks: [MathBlock(source: "2+2")])
        let json = try DocumentCodec.encode(original)
        for nested in [false, true] {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
            let expectedPath: String
            if nested {
                var blocks = object["blocks"] as! [[String: Any]]
                var style = blocks[0]["style"] as! [String: Any]
                style["externalNote"] = NSNull(); blocks[0]["style"] = style; object["blocks"] = blocks
                expectedPath = "$.blocks[0].style.externalNote"
            } else { object["externalMetadata"] = NSNull(); expectedPath = "$.externalMetadata" }
            let data = try JSONSerialization.data(withJSONObject: object)
            let value = try JSONDecoder().decode(JSONValue.self, from: data)
            let requests: [AutomationRequest] = [
                .init(operation: "import", arguments: ["text": .string(String(decoding: data, as: UTF8.self)), "format": .string("json")]),
                .init(operation: "document.evaluate", arguments: ["document": value]),
                .init(operation: "document.edit", arguments: ["document": value, "action": .string("rename"), "title": .string("must not succeed")]),
                .init(operation: "export", arguments: ["document": value, "format": .string("json"), "destination": .string("rejected.json")]),
                .init(operation: "document.save", arguments: ["document": value, "path": .string("rejected.axiom")])
            ]
            for request in requests {
                XCTAssertThrowsError(try service.execute(request), request.operation) { error in
                    XCTAssertTrue(error.localizedDescription.contains(expectedPath), "\(request.operation): \(error)")
                }
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("rejected.json").path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("rejected.axiom").path))
        }
        let restored = try JSONValue.from(original).decode(WorkspaceDocument.self)
        XCTAssertEqual(restored, original)
    }

    func testOtherCodableDecodingRetainsItsExistingContract() throws {
        struct Other: Decodable { let value: Int }
        let value = JSONValue.object(["value": .number(7), "unrelated": .null])
        XCTAssertEqual(try value.decode(Other.self).value, 7)
    }
}
