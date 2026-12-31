import Foundation
import XCTest
@testable import AxiomDocument

final class DocumentVersionCompatibilityTests: XCTestCase {
    func testUnsupportedVersionIsReadBeforeCurrentBodyFields() throws {
        let inputs: [(Int, String)] = [
            (2, #"{"schemaVersion":2,"futurePayload":{"source":"保留原件"}}"#),
            (99, #"{"schemaVersion":99,"blocks":{"newLayout":[]},"settings":"future layout"}"#)
        ]
        for (expected, input) in inputs {
            XCTAssertThrowsError(try DocumentCodec.decode(Data(input.utf8))) { error in
                guard case DocumentError.unsupportedVersion(let actual) = error else {
                    return XCTFail("Future body was decoded using the current model: \(error)")
                }
                XCTAssertEqual(actual, expected)
            }
        }
    }

    func testMissingAndNonintegerVersionsAreNotCoerced() throws {
        let inputs = [
            #"{"schemaVersion":true}"#,
            #"{"schemaVersion":"2"}"#,
            #"{"schemaVersion":1.5}"#,
            #"{"schemaVersion":null}"#,
            #"{"futurePayload":"unversioned"}"#
        ]
        for input in inputs {
            XCTAssertThrowsError(try DocumentCodec.decode(Data(input.utf8))) { error in
                XCTAssertTrue(error is DecodingError, "Invalid header lost its typed decoding error: \(error)")
            }
        }
    }

    func testUnsupportedLowerVersionsAreNotReportedAsNewer() throws {
        for version in [-1, 0] {
            let data = try JSONSerialization.data(withJSONObject: ["schemaVersion": version])
            XCTAssertThrowsError(try DocumentCodec.decode(data)) { error in
                guard case DocumentError.unsupportedVersion(let actual) = error else {
                    return XCTFail("Unsupported version was misreported as a missing current field: \(error)")
                }
                XCTAssertEqual(actual, version)
                XCTAssertFalse(error.localizedDescription.lowercased().contains("newer"))
                XCTAssertTrue(error.localizedDescription.contains("supports schema 1"))
            }
        }
    }

    func testOriginalCommittedVersionOneDocumentRemainsLossless() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let file = root.appendingPathComponent("Docs/ValidationCases/DocumentCompatibility/PreCalculus-cf7055b.axiom")
        let before = try Data(contentsOf: file)
        XCTAssertEqual(before.count, 1864)
        let document = try DocumentStore().load(from: file)
        XCTAssertEqual(document.id.uuidString, "3C48798D-AF7F-4166-A6C6-74D17A18B0E5")
        XCTAssertEqual(document.revision.uuidString, "D49B345F-8B6E-4638-92D8-3341D68DDE90")
        XCTAssertEqual(document.blocks.count, 5)
        XCTAssertEqual(document.blocks[2].source, "(x^2-4)/(x-2)")
        XCTAssertNil(document.actionState)
        XCTAssertNil(document.settings.notebookColumns)
        XCTAssertTrue(document.blocks.allSatisfy { $0.statisticalPlot == nil })
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: before) as? [String: Any])
        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: DocumentCodec.encode(document)) as? [String: Any])
        XCTAssertTrue(NSDictionary(dictionary: original).isEqual(to: encoded))
        XCTAssertEqual(try Data(contentsOf: file), before)
    }
}
