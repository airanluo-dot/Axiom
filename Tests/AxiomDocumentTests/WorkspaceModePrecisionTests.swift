import Foundation
import XCTest
@testable import AxiomDocument

final class WorkspaceModePrecisionTests: XCTestCase {
    func testSwitchingModesDoesNotRewriteProfessionalPreference() throws {
        var document = WorkspaceDocument(mode: .professional, settings: .init(precision: 50))
        document.mode = .learning
        XCTAssertEqual(document.effectivePrecision, 15)
        XCTAssertEqual(document.settings.precision, 50)
        document.mode = .professional
        XCTAssertEqual(document.effectivePrecision, 50)
        XCTAssertEqual(try document.validated(), document)
    }

    func testLearningPreferenceSurvivesSaveReopenAndDoesNotReplaceFiftyDigits() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("精度偏好.axiom")
        var document = WorkspaceDocument(mode: .professional, settings: .init(precision: 50))
        document.mode = .learning
        document.setEffectivePrecision(7)
        _ = try DocumentStore().save(document, to: file)
        var reopened = try DocumentStore().load(from: file)
        XCTAssertEqual(reopened.effectivePrecision, 7)
        XCTAssertEqual(reopened.settings.precision, 50)
        reopened.mode = .professional
        XCTAssertEqual(reopened.effectivePrecision, 50)
        reopened.setEffectivePrecision(100)
        reopened.mode = .learning
        XCTAssertEqual(reopened.effectivePrecision, 7)
    }

    func testExistingFilesNeedNoNewFieldAndRetainOriginalPreference() throws {
        for precision in [6, 15, 50, 256] {
            let original = WorkspaceDocument(mode: .professional, settings: .init(precision: precision))
            let bytes = try DocumentCodec.encode(original)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            let settings = try XCTUnwrap(object["settings"] as? [String: Any])
            XCTAssertNil(settings["learningPrecision"])
            var loaded = try DocumentCodec.decode(bytes)
            XCTAssertEqual(loaded.settings.precision, precision)
            loaded.mode = .learning
            XCTAssertEqual(loaded.effectivePrecision, min(15, precision))
            loaded.mode = .professional
            XCTAssertEqual(loaded.effectivePrecision, precision)
        }
    }

    func testModeAndBothPreferencesParticipateInUndoRedo() {
        let original = WorkspaceDocument(mode: .professional, settings: .init(precision: 50))
        var history = DocumentHistory(original)
        var learning = original
        learning.mode = .learning
        learning.setEffectivePrecision(8)
        history.replace(with: learning)
        history.undo()
        XCTAssertEqual(history.current, original)
        history.redo()
        XCTAssertEqual(history.current, learning)
        XCTAssertEqual(history.current.effectivePrecision, 8)
        XCTAssertEqual(history.current.settings.precision, 50)
    }

    func testInvalidLearningPrecisionCannotBeSavedOrImported() throws {
        for precision in [0, 16, -1] {
            let invalid = WorkspaceDocument(settings: .init(learningPrecision: precision))
            XCTAssertThrowsError(try DocumentCodec.encode(invalid))
            let unchecked = try JSONEncoder().encode(invalid)
            XCTAssertThrowsError(try DocumentCodec.decode(unchecked))
        }
    }
}
