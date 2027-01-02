import XCTest
@testable import AxiomAutomation

final class MathToolResultGateTests: XCTestCase {
    func testEditingAfterRealCalculationImmediatelyDisablesItsInsertion() throws {
        var gate = MathToolResultGate<String>()
        let first = gate.begin(for: "1+1")
        let result = try AutomationService().execute(.init(operation: "evaluate", arguments: ["expression": .string(first.input)]))
        XCTAssertEqual(result["text"], .string("2"))
        XCTAssertTrue(gate.complete(first, currentInput: "1+1"))
        XCTAssertTrue(gate.canInsert(for: "1+1"))
        XCTAssertFalse(gate.canInsert(for: "2+2"), "Insertion checks the current input before any deferred view callback")
        XCTAssertTrue(gate.inputChanged(to: "2+2"))
        XCTAssertFalse(gate.canInsert(for: "1+1"), "Editing back does not revive an invalidated result")
    }

    func testLateCompletionCannotOverwriteANewerCalculation() throws {
        var gate = MathToolResultGate<String>()
        let old = gate.begin(for: "1+1")
        let current = gate.begin(for: "2+2")
        let output = try AutomationService().execute(.init(operation: "evaluate", arguments: ["expression": .string(current.input)]))
        XCTAssertEqual(output["text"], .string("4"))
        XCTAssertFalse(gate.complete(old, currentInput: "2+2"))
        XCTAssertTrue(gate.isCurrent(current))
        XCTAssertTrue(gate.complete(current, currentInput: "2+2"))
        XCTAssertFalse(gate.complete(old, currentInput: "1+1"))
        XCTAssertTrue(gate.canInsert(for: "2+2"))
    }

    func testInputChangeCancellationAndFailedPreparationDoNotAuthorizeOldResults() throws {
        var gate = MathToolResultGate<String>()
        let old = gate.begin(for: "1+1")
        XCTAssertTrue(gate.complete(old, currentInput: "1+1"))
        gate.invalidate() // New calculation invalidates before JSON/form preparation.
        var drafts = MathToolParameterDrafts()
        drafts["matrix"] = "{"
        XCTAssertThrowsError(try drafts.arguments(for: "matrix"))
        XCTAssertFalse(gate.canInsert(for: "1+1"))
        let request = gate.begin(for: "2+2")
        XCTAssertFalse(gate.complete(request, currentInput: "3+3"))
        XCTAssertTrue(gate.inputChanged(to: "3+3"))
        XCTAssertFalse(gate.isCurrent(request))
        let canceled = gate.begin(for: "4+4")
        gate.invalidate()
        XCTAssertFalse(gate.complete(canceled, currentInput: "4+4"))
    }

    func testParameterGenerationCannotAuthorizeAResultAndUnchangedInputDoesNotCancelWork() {
        var gate = MathToolResultGate<String>()
        let request = gate.begin(for: "draft")
        XCTAssertFalse(gate.inputChanged(to: "draft"))
        XCTAssertTrue(gate.isCurrent(request))
        XCTAssertTrue(gate.complete(request, currentInput: "draft", allowsInsertion: false))
        XCTAssertFalse(gate.canInsert(for: "draft"))
    }

    func testIndependentWindowsCannotAcceptEachOthersResults() {
        var first = MathToolResultGate<String>()
        var second = MathToolResultGate<String>()
        let a = first.begin(for: "1+1")
        let b = second.begin(for: "1+1")
        XCTAssertFalse(second.complete(a, currentInput: "1+1"))
        XCTAssertTrue(second.complete(b, currentInput: "1+1"))
        XCTAssertTrue(first.complete(a, currentInput: "1+1"))
    }
}
