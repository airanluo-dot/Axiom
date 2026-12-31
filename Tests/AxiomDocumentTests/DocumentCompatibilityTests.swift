import Foundation
import XCTest
@testable import AxiomDocument

final class DocumentCompatibilityTests: XCTestCase {
    private let original = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Docs/ValidationCases/DocumentCompatibility/PreCalculus-cf7055b.axiom")

    func testHistoricalFirstSchemaKeepsItsIdentityAndOptionalAbsences() throws {
        let bytes = try Data(contentsOf: original)
        XCTAssertEqual(bytes.count, 1_864)
        let doc = try DocumentCodec.decode(bytes)
        XCTAssertEqual(doc.schemaVersion, WorkspaceDocument.currentSchemaVersion)
        XCTAssertEqual(doc.id.uuidString, "3C48798D-AF7F-4166-A6C6-74D17A18B0E5")
        let reencoded = try DocumentCodec.encode(doc)
        let value = try XCTUnwrap(JSONSerialization.jsonObject(with: reencoded) as? NSDictionary)
        XCTAssertEqual(value, try JSONSerialization.jsonObject(with: bytes) as? NSDictionary)
        XCTAssertEqual(try Data(contentsOf: original), bytes)
    }

    func testUnsupportedVersionsAreClassifiedBeforeDecodingIncompatibleFields() throws {
        for version in [-1, 0, 2, 99, Int.max] {
            let data = Data("{\"blocks\":false,\"schemaVersion\":\(version),\"unknown\":[true]}".utf8)
            XCTAssertThrowsError(try DocumentCodec.decode(data)) { error in
                guard case DocumentError.unsupportedVersion(let actual) = error else {
                    return XCTFail("Body decoding hid schema \(version): \(error)")
                }
                XCTAssertEqual(version, actual)
                XCTAssertEqual(error.localizedDescription.contains("newer"), version > WorkspaceDocument.currentSchemaVersion)
            }
        }
    }

    func testHeaderTypeAndBodyErrorsRemainDistinct() throws {
        for header in ["{}", "{\"schemaVersion\":null}", "{\"schemaVersion\":true}",
                       "{\"schemaVersion\":1.5}", "{\"schemaVersion\":\"1\"}"] {
            XCTAssertThrowsError(try DocumentCodec.decode(Data(header.utf8))) { error in
                XCTAssertTrue(error is DecodingError)
                guard case .invalidVersionHeader? = DocumentCodec.versionDiagnostic(for: error) else {
                    return XCTFail("Missing version diagnostic: \(error)")
                }
                if header == "{}" {
                    guard case DecodingError.keyNotFound(let key, _) = error else { return XCTFail("Missing key type lost") }
                    XCTAssertEqual(key.stringValue, "schemaVersion")
                }
            }
        }
        XCTAssertThrowsError(try DocumentCodec.decode(Data("{\"schemaVersion\":1}".utf8))) { error in
            XCTAssertNil(DocumentCodec.versionDiagnostic(for: error))
            guard case DecodingError.keyNotFound = error else { return XCTFail("Current body error lost: \(error)") }
        }
    }

    func testFutureDestinationNeverLosesItsOpaquePayload() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("future.axiom")
        let bytes = Data("{\"schemaVersion\":5,\"data\":{\"unknown\":\"自定义\"}}".utf8)
        try bytes.write(to: url)
        XCTAssertThrowsError(try DocumentStore().save(.init(), to: url, expectedRevision: UUID())) { error in
            guard case DocumentError.unsupportedVersion(5) = error else { return XCTFail("Wrong rejection: \(error)") }
        }
        XCTAssertEqual(try Data(contentsOf: url), bytes)
    }
}
