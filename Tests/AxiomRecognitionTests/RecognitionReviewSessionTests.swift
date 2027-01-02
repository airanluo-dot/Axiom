import Foundation
import XCTest
@testable import AxiomRecognition

final class RecognitionReviewSessionTests: XCTestCase {
    // These are lifecycle inputs, not evidence of OCR accuracy. No native
    // recognizer is replaced or asked to return the fixture strings.
    private func result(_ text: String) -> RecognitionResult {
        RecognitionResult(text: text, lines: [.init(text: text)], source: "review-state-fixture",
                          engineVersion: "state-test", languageHints: [])
    }

    private func confirm(_ session: inout RecognitionReviewSession) -> Bool {
        session.confirmRetainedDraft(for: session.inputID, matching: session.draft)
    }

    @discardableResult
    private func complete(_ session: inout RecognitionReviewSession, with text: String) throws -> RecognitionReviewSession.Request {
        let request = try XCTUnwrap(session.beginRecognition())
        XCTAssertTrue(session.complete(request, result: result(text), initialDraft: text))
        return request
    }

    func testClearRewriteImageReplacementAndInkImportDiscardAutomaticCandidates() throws {
        for nextInput in [RecognitionReviewSession.InputKind.strokes, .image] {
            var session = RecognitionReviewSession(inputKind: .strokes)
            let request = try complete(&session, with: "2/3")
            XCTAssertTrue(session.canInsert)

            // The UI sends this before clear, the first point of a new stroke,
            // replacing an image, importing ink, or changing the input mode.
            session.changeInput(to: nextInput)
            XCTAssertNil(session.result)
            XCTAssertNil(session.resultRequest)
            XCTAssertEqual(session.draft, "")
            XCTAssertFalse(session.canInsert)
            XCTAssertFalse(session.adopt("2/3", from: request))
            XCTAssertFalse(session.complete(request, result: result("2/3"), initialDraft: "2/3"))
            XCTAssertFalse(session.canInsert)

            try complete(&session, with: "4/5")
            XCTAssertEqual(session.draft, "4/5")
            XCTAssertTrue(session.canInsert)
        }
    }

    func testManualCorrectionKeepsItsSourceAndNeedsExplicitConfirmationAfterInputChanges() throws {
        var session = RecognitionReviewSession(inputKind: .strokes)
        let request = try complete(&session, with: "2/3")
        session.editDraft("2/5")
        let origin = try XCTUnwrap(session.draftOrigin)
        XCTAssertEqual(origin.requestID, request.id)

        session.changeInput(to: .image)
        XCTAssertEqual(session.draft, "2/5")
        XCTAssertEqual(session.draftOrigin, origin)
        XCTAssertTrue(session.draftIsFromEarlierInput)
        XCTAssertTrue(session.requiresConfirmation)
        XCTAssertFalse(session.canInsert)
        session.editDraft("2/7")
        XCTAssertTrue(session.requiresConfirmation, "Editing an inherited draft does not silently confirm it")
        XCTAssertFalse(session.canInsert)

        XCTAssertTrue(confirm(&session))
        XCTAssertTrue(session.canInsert)
        XCTAssertEqual(session.draftOrigin, origin, "Confirmation must not claim that old text is new OCR")
        XCTAssertFalse(session.canSaveCorrection, "An old draft must not be exported against an unrelated image")
        session.changeInput(to: .strokes)
        XCTAssertTrue(session.requiresConfirmation)
        XCTAssertFalse(session.canInsert)
    }

    func testCancellationRejectsLateSuccessAndFailureWithoutChangingNewResults() throws {
        var session = RecognitionReviewSession(inputKind: .strokes)
        let canceled = try XCTUnwrap(session.beginRecognition())
        session.cancelRecognition()
        XCTAssertFalse(session.isRecognizing)
        XCTAssertFalse(session.complete(canceled, result: result("2/3"), initialDraft: "2/3"))
        XCTAssertFalse(session.finishWithoutResult(canceled))
        let current = try complete(&session, with: "7/8")
        XCTAssertFalse(session.complete(canceled, result: result("2/3"), initialDraft: "2/3"))
        XCTAssertFalse(session.finishWithoutResult(canceled))
        XCTAssertEqual(session.resultRequest, current)
        XCTAssertEqual(session.result?.text, "7/8")
        XCTAssertEqual(session.draft, "7/8")
    }

    func testChangingInkBeforeAnyResultReturnsInvalidatesThePendingRequest() throws {
        var session = RecognitionReviewSession(inputKind: .strokes)
        let old = try XCTUnwrap(session.beginRecognition())
        XCTAssertNil(session.result)
        session.changeInput(to: .strokes)
        let current = try XCTUnwrap(session.beginRecognition())
        XCTAssertFalse(session.complete(old, result: result("2/3"), initialDraft: "2/3"))
        XCTAssertTrue(session.isCurrent(current))
        XCTAssertTrue(session.isRecognizing)
        XCTAssertTrue(session.complete(current, result: result("9/10"), initialDraft: "9/10"))
        XCTAssertEqual(session.draft, "9/10")
    }

    func testNewRequestForSameInputCannotBeFinishedByOlderRequest() throws {
        var session = RecognitionReviewSession()
        let old = try XCTUnwrap(session.beginRecognition())
        let current = try XCTUnwrap(session.beginRecognition())
        XCTAssertEqual(old.inputID, current.inputID)
        XCTAssertNotEqual(old.id, current.id)
        XCTAssertFalse(session.finishWithoutResult(old))
        XCTAssertFalse(session.complete(old, result: result("2/3"), initialDraft: "2/3"))
        XCTAssertTrue(session.isCurrent(current))
        XCTAssertTrue(session.finishWithoutResult(current))
        XCTAssertFalse(session.isRecognizing)
    }

    func testTypingWhileRecognizingIsNotOverwrittenByCompletion() throws {
        var session = RecognitionReviewSession()
        let request = try XCTUnwrap(session.beginRecognition())
        session.editDraft("x^2 + 1")
        XCTAssertFalse(session.canInsert)
        XCTAssertTrue(session.complete(request, result: result("2/3"), initialDraft: "2/3"))
        XCTAssertEqual(session.draft, "x^2 + 1")
        XCTAssertTrue(session.draftWasEdited)
        XCTAssertNil(session.draftOrigin?.requestID)
        XCTAssertTrue(session.canInsert)
        XCTAssertEqual(session.result?.text, "2/3")
    }

    func testClearingManualTextDuringRecognitionIsNotUndoneByCompletion() throws {
        var session = RecognitionReviewSession()
        let request = try XCTUnwrap(session.beginRecognition())
        session.editDraft("x + 1")
        session.editDraft("")
        XCTAssertTrue(session.complete(request, result: result("2/3"), initialDraft: "2/3"))
        XCTAssertEqual(session.draft, "")
        XCTAssertFalse(session.canInsert)
        XCTAssertTrue(session.adopt("2/3", from: request), "The user can still deliberately choose the returned candidate")
        XCTAssertTrue(session.canInsert)
    }

    func testRetryPreservesManualCorrectionUntilTheUserChoosesNewCandidate() throws {
        var session = RecognitionReviewSession()
        let old = try complete(&session, with: "2/3")
        session.editDraft("2/5")
        let current = try XCTUnwrap(session.beginRecognition())
        XCTAssertEqual(session.draft, "2/5")
        XCTAssertTrue(session.requiresConfirmation)
        session.editDraft("2/9")
        XCTAssertTrue(session.requiresConfirmation)
        XCTAssertFalse(confirm(&session), "Cannot confirm while recognition is in flight")
        XCTAssertTrue(session.complete(current, result: result("2/7"), initialDraft: "2/7"))
        XCTAssertEqual(session.draft, "2/9")
        XCTAssertEqual(session.draftOrigin?.requestID, old.id)
        XCTAssertFalse(session.canInsert)
        XCTAssertTrue(confirm(&session))
        XCTAssertFalse(session.canSaveCorrection, "A retained draft cannot be mislabeled as a correction of the new OCR result")
        XCTAssertTrue(session.adopt("2/7", from: current))
        XCTAssertEqual(session.draft, "2/7")
        XCTAssertEqual(session.draftOrigin?.requestID, current.id)
        XCTAssertFalse(session.requiresConfirmation)
        XCTAssertTrue(session.canSaveCorrection)
    }

    func testQueuedOldCandidateCannotAdoptFromANewerResult() throws {
        var session = RecognitionReviewSession()
        let old = try complete(&session, with: "2/3")
        let current = try complete(&session, with: "4/5")
        XCTAssertFalse(session.canReview(old))
        XCTAssertTrue(session.canReview(current))
        XCTAssertFalse(session.adopt("2/3", from: old))
        XCTAssertEqual(session.draft, "4/5")
        XCTAssertEqual(session.resultRequest, current)
    }

    func testDismissalRejectsLateResultsAndAnySubsequentInsertion() throws {
        var session = RecognitionReviewSession()
        let request = try XCTUnwrap(session.beginRecognition())
        session.editDraft("2/5")
        session.deactivate()
        XCTAssertFalse(session.complete(request, result: result("2/3"), initialDraft: "2/3"))
        XCTAssertFalse(session.finishWithoutResult(request))
        XCTAssertFalse(session.adopt("2/3", from: request))
        XCTAssertFalse(confirm(&session))
        XCTAssertFalse(session.canInsert)
        XCTAssertNil(session.beginRecognition())
        session.editDraft("9/10")
        XCTAssertEqual(session.draft, "2/5")
    }

    func testWindowsAndSheetsCannotShareRequestsOrCandidateAuthorization() throws {
        var first = RecognitionReviewSession()
        var second = RecognitionReviewSession()
        let firstRequest = try XCTUnwrap(first.beginRecognition())
        let secondRequest = try XCTUnwrap(second.beginRecognition())
        XCTAssertNotEqual(firstRequest.inputID, secondRequest.inputID)
        XCTAssertFalse(second.complete(firstRequest, result: result("2/3"), initialDraft: "2/3"))
        XCTAssertTrue(second.isCurrent(secondRequest))
        XCTAssertTrue(first.complete(firstRequest, result: result("2/3"), initialDraft: "2/3"))
        XCTAssertFalse(second.adopt("2/3", from: firstRequest))
        XCTAssertTrue(second.complete(secondRequest, result: result("4/5"), initialDraft: "4/5"))
        XCTAssertEqual(first.draft, "2/3")
        XCTAssertEqual(second.draft, "4/5")
    }

    func testManualEntryWorksWithoutRecognitionButWhitespaceIsNeverInsertable() {
        var session = RecognitionReviewSession()
        session.editDraft("x + 1")
        XCTAssertTrue(session.canInsert)
        XCTAssertNil(session.draftOrigin?.recognitionSource)
        session.editDraft(" \n\t")
        XCTAssertFalse(session.canInsert)
        XCTAssertFalse(confirm(&session))
        XCTAssertNil(session.draftOrigin)
    }

    func testQueuedConfirmationCannotAuthorizeAnEarlierInputOrDraft() throws {
        var session = RecognitionReviewSession(inputKind: .strokes)
        try complete(&session, with: "2/3")
        session.editDraft("2/5")
        session.changeInput(to: .strokes)
        let displayedInput = session.inputID, displayedDraft = session.draft
        session.changeInput(to: .image)
        XCTAssertFalse(session.confirmRetainedDraft(for: displayedInput, matching: displayedDraft))
        XCTAssertFalse(session.canInsert)

        let currentInput = session.inputID
        session.editDraft("2/7")
        XCTAssertFalse(session.confirmRetainedDraft(for: currentInput, matching: displayedDraft))
        XCTAssertFalse(session.canInsert)
        XCTAssertTrue(confirm(&session))
        XCTAssertTrue(session.canInsert)
    }
}
