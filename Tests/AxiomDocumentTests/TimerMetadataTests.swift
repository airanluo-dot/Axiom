import XCTest
@testable import AxiomDocument

final class TimerMetadataTests: XCTestCase {
    func testOldDocumentsAndTimerIntervalsRemainPortable() throws {
        let original = WorkspaceDocument(blocks: [MathBlock(kind: .action, source: "a -> a+1")])
        let oldData = try DocumentCodec.encode(original)
        XCTAssertFalse(String(decoding: oldData, as: UTF8.self).contains("timerInterval"))
        XCTAssertNil(try DocumentCodec.decode(oldData).blocks[0].timerInterval)

        for interval in [0.02, 1, 86_400] {
            var document = original
            document.blocks[0].timerInterval = interval
            XCTAssertEqual(try DocumentCodec.decode(DocumentCodec.encode(document)), document)
        }
        for interval in [0, -1, 0.019, 86_401, Double.infinity, Double.nan] {
            var document = original
            document.blocks[0].timerInterval = interval
            XCTAssertThrowsError(try document.validated())
        }
        var wrongKind = original
        wrongKind.blocks[0].kind = .expression
        wrongKind.blocks[0].timerInterval = 1
        XCTAssertThrowsError(try wrongKind.validated())
    }
}
