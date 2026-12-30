import Foundation
import XCTest
import AxiomDocument
import AxiomMath
@testable import AxiomAutomation

final class ActionExecutionTests: XCTestCase {
    func testRandomEventsAdvanceReproduciblyWithoutChangingOrdinaryRecalculation() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "f(x)=random()")], settings: .init(randomSeed: "271828"))
        let source = "a->random(),b->random(),c->f(1),d->f(1)"
        let first = try WorkspaceEvaluator.performAction(source, in: document)
        let again = try WorkspaceEvaluator.performAction(source, in: document)
        XCTAssertEqual(first.variables, again.variables)
        XCTAssertEqual(first.actionState?.executionIndex, "1")
        XCTAssertNotEqual(first.variables["a"], first.variables["b"])
        XCTAssertEqual(first.variables["c"], first.variables["d"])
        let second = try WorkspaceEvaluator.performAction(source, in: first)
        XCTAssertEqual(second.actionState?.executionIndex, "2")
        XCTAssertNotEqual(first.variables["a"], second.variables["a"])
        let originalEngine = try WorkspaceEvaluator.makeEngine(document).0
        let updatedEngine = try WorkspaceEvaluator.makeEngine(second).0
        XCTAssertEqual(try originalEngine.evaluate("f(1)"), try updatedEngine.evaluate("f(1)"))
    }

    func testFailureDoesNotConsumeThePublishedStreamAndSavedDocumentsContinueIt() throws {
        let initial = WorkspaceDocument(settings: .init(randomSeed: "18446744073709551615"))
        let first = try WorkspaceEvaluator.performAction("a->random()", in: initial)
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("a->random(),b->1/0", in: first))
        XCTAssertEqual(first.actionState?.executionIndex, "1")
        let expected = try WorkspaceEvaluator.performAction("a->random()", in: first)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("actions.axiom")
        let store = DocumentStore()
        _ = try store.save(first, to: url)
        let reopened = try store.load(from: url)
        let actual = try WorkspaceEvaluator.performAction("a->random()", in: reopened)
        XCTAssertEqual(actual.variables, expected.variables)
        XCTAssertEqual(actual.actionState, expected.actionState)
    }

    func testSeedChangesRestartTheEventStreamAndCounterExhaustionNeverWraps() throws {
        let initial = WorkspaceDocument(settings: .init(randomSeed: "7"))
        var changed = try WorkspaceEvaluator.performAction("a->random()", in: initial)
        changed.settings.randomSeed = "42"
        let restarted = try WorkspaceEvaluator.performAction("a->random()", in: changed)
        let fresh = try WorkspaceEvaluator.performAction("a->random()", in: WorkspaceDocument(settings: .init(randomSeed: "42")))
        XCTAssertEqual(restarted.variables["a"], fresh.variables["a"])
        XCTAssertEqual(restarted.actionState, fresh.actionState)
        let penultimate = WorkspaceDocument(actionState: .init(executionIndex: String(UInt64.max - 1)))
        let final = try WorkspaceEvaluator.performAction("a->1", in: penultimate)
        XCTAssertEqual(final.actionState?.executionIndex, String(UInt64.max))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("a->random()", in: final))
        XCTAssertThrowsError(try WorkspaceDocument(actionState: .init(executionIndex: "18446744073709551616")).validated())
        XCTAssertThrowsError(try WorkspaceDocument(actionState: .init(lastTimerElapsedMilliseconds: -1)).validated())
    }

    func testParameterizedActionsEvaluateArgumentsOnceAndKeepLexicalGlobals() throws {
        let document = WorkspaceDocument(blocks: [
            MathBlock(source: "f(x)=v+x"),
            MathBlock(kind: .action, source: "Inner=b->v"),
            MathBlock(kind: .action, source: "Outer(v)=(a->f(1),Inner,c->v)"),
            MathBlock(kind: .action, source: "Pair(v)=(a->v,b->v)")
        ], variables: ["v":11])
        let result = try WorkspaceEvaluator.performAction("Outer(3)", in: document)
        let engine = try WorkspaceEvaluator.makeEngine(result).0
        XCTAssertEqual(try engine.evaluateReal("a"), 12)
        XCTAssertEqual(try engine.evaluateReal("b"), 11)
        XCTAssertEqual(try engine.evaluate("c"), .integer(3))
        let pair = try WorkspaceEvaluator.performAction("Pair(random())", in: document)
        XCTAssertEqual(pair.variables["a"], pair.variables["b"])
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("Outer()", in: document))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("Outer(v)=(a->v)", in: document))
        let readOnly = WorkspaceDocument(blocks: [MathBlock(kind: .action, source: "Bad(v)=v->1")])
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("Bad(2)", in: readOnly))
    }

    func testConditionalActionsAreLazyAndReadTheSamePriorStateAsAssignments() throws {
        let initial = WorkspaceDocument(variables: ["a":-2,"b":0])
        let changed = try WorkspaceEvaluator.performAction("(a->5,{a<0:b->1,b->1/0})", in: initial)
        let engine = try WorkspaceEvaluator.makeEngine(changed).0
        XCTAssertEqual(try engine.evaluateReal("a"), 5)
        XCTAssertEqual(try engine.evaluateReal("b"), 1)
        let skipped = try WorkspaceEvaluator.performAction("{a>0:b->missingValue/0}", in: initial)
        XCTAssertEqual(skipped.variables, initial.variables)
        XCTAssertEqual(skipped.actionState?.executionIndex, "1")
        let grouped = try WorkspaceEvaluator.performAction("{a<0:(a->a^2,b->3),a->a-3}", in: initial)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(grouped).0.evaluateReal("a"), 4)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(grouped).0.evaluateReal("b"), 3)
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("{1:a->2}", in: initial))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("{true:a->1},a->2", in: initial))
    }

    func testParameterizedIndexActionsSupportBoundedRecursiveExpansion() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "L=[0,0,0]"), MathBlock(kind: .action, source: "Fill(n)={n>0:(L[n]->n,Fill(n-1))}")])
        let result = try WorkspaceEvaluator.performAction("Fill(3)", in: document)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(result).0.evaluate("L"), try MathEngine().evaluate("[1,2,3]"))
        let cycle = WorkspaceDocument(blocks: [MathBlock(kind: .action, source: "A(x)=B(x)"),MathBlock(kind: .action, source: "B(y)=A(y)")])
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("A(1)", in: cycle))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("Fill(1000)", in: document))
    }

    func testMeasuredClockUsesActualGapsAndDoesNotCommitFailedOrStaleTicks() throws {
        let source = TestActionTime()
        var clock = WorkspaceActionClock(readNow: { source.read() })
        source.set(.milliseconds(137))
        let first = try clock.tick()
        XCTAssertEqual(first.context.elapsedMilliseconds, 137)
        var document = try WorkspaceEvaluator.performAction("t->t+dt", in: WorkspaceDocument(variables: ["t":0]), context: first.context)
        try clock.commit(first)
        XCTAssertThrowsError(try clock.commit(first))
        source.set(.milliseconds(392))
        let second = try clock.tick()
        XCTAssertEqual(second.context.elapsedMilliseconds, 255)
        document = try WorkspaceEvaluator.performAction("t->t+dt", in: document, context: second.context)
        try clock.commit(second)
        XCTAssertEqual(document.variables["t"], 392)
        XCTAssertEqual(document.actionState?.lastTimerElapsedMilliseconds, 255)
        source.set(.milliseconds(450))
        let failed = try clock.tick()
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("t->t+dt,b->1/0", in: document, context: failed.context))
        source.set(.milliseconds(500))
        let next = try clock.tick()
        XCTAssertEqual(next.context.elapsedMilliseconds, 108)
        XCTAssertEqual(document.actionState?.executionIndex, "2")
        var other = WorkspaceActionClock(readNow: { source.read() })
        XCTAssertThrowsError(try other.commit(next))
        source.set(.milliseconds(391))
        XCTAssertThrowsError(try clock.tick())
    }

    func testClickContextUsesTheSharedEngineAndRejectsFabricatedTimerInput() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "L=[1,2,3]")])
        let service = AutomationService()
        let result = try service.execute(.init(operation: "document.action", arguments: ["document": .from(document), "expression": .string("L[index]->9"), "context": .object(["index":.number(2)])])).decode(WorkspaceDocument.self)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(result).0.evaluate("L"), try MathEngine().evaluate("[1,9,3]"))
        XCTAssertThrowsError(try service.execute(.init(operation: "document.action", arguments: ["document": .from(document), "expression": .string("a->dt"), "context": .object(["elapsedMilliseconds":.number(20)])])))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("index->2", in: document, context: .click(index: 1)))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("a->dt", in: document))
        XCTAssertNoThrow(try WorkspaceEvaluator.validateAction("a->1/dt", in: document))
    }

    func testSessionUndoRedoRestoresRandomStateAndVisibleValuesTogether() throws {
        let service = AutomationService(sessions: WorkspaceSessionRegistry())
        let initial = WorkspaceDocument(settings: .init(randomSeed: "314159"))
        let opened = try service.execute(.init(operation: "session.open", arguments: ["document":.from(initial)]))
        let id = try XCTUnwrap(opened["id"].stringValue)
        let action: [String:JSONValue] = ["id":.string(id),"expression":.string("a->random()")]
        let first = try service.execute(.init(operation: "session.action", arguments: action))["document"].decode(WorkspaceDocument.self)
        let second = try service.execute(.init(operation: "session.action", arguments: action))["document"].decode(WorkspaceDocument.self)
        let undone = try service.execute(.init(operation: "session.undo", arguments: ["id":.string(id)]))["document"].decode(WorkspaceDocument.self)
        XCTAssertEqual(undone.actionState, first.actionState); XCTAssertEqual(undone.variables, first.variables)
        let redone = try service.execute(.init(operation: "session.redo", arguments: ["id":.string(id)]))["document"].decode(WorkspaceDocument.self)
        XCTAssertEqual(redone.actionState, second.actionState); XCTAssertEqual(redone.variables, second.variables)
        _ = try service.execute(.init(operation: "session.undo", arguments: ["id":.string(id)]))
        let replayed = try service.execute(.init(operation: "session.action", arguments: action))["document"].decode(WorkspaceDocument.self)
        XCTAssertEqual(replayed.actionState, second.actionState); XCTAssertEqual(replayed.variables, second.variables)
    }

    func testLiveTimerMeasuresElapsedMillisecondsAndUndoRestoresItsState() throws {
        let registry = WorkspaceSessionRegistry()
        let initial = WorkspaceDocument(variables: ["t":0,"last":0])
        let opened = try registry.open(initial)
        _ = try registry.startTimer(opened.id, expression: "t->t+dt,last->dt", interval: 0.02, maximumTicks: 3)
        let deadline = ContinuousClock.now + .seconds(5)
        var snapshot = try registry.get(opened.id)
        while snapshot.timerRunning, ContinuousClock.now < deadline {
            Thread.sleep(forTimeInterval: 0.01)
            snapshot = try registry.get(opened.id)
        }
        if snapshot.timerRunning { _ = try registry.stopTimer(opened.id) }
        XCTAssertFalse(snapshot.timerRunning)
        XCTAssertNil(snapshot.lastTimerError); XCTAssertEqual(snapshot.timerTicks, 3)
        XCTAssertGreaterThan(try XCTUnwrap(snapshot.document.variables["t"]), 40)
        XCTAssertEqual(snapshot.document.actionState?.executionIndex, "3")
        XCTAssertEqual(snapshot.document.actionState?.lastTimerElapsedMilliseconds, snapshot.document.variables["last"])
        let undone = try registry.undo(opened.id)
        XCTAssertNil(undone.document.actionState); XCTAssertEqual(undone.document.variables, initial.variables)
        let redone = try registry.undo(opened.id, redo: true)
        XCTAssertEqual(redone.document.actionState, snapshot.document.actionState)
        XCTAssertEqual(redone.document.variables, snapshot.document.variables)
    }

    func testCancelledActionDoesNotPublishAnEventOrStartItsLargeSample() async throws {
        let document = WorkspaceDocument(settings: .init(randomSeed: "17"))
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try WorkspaceEvaluator.performAction("L->random(100000)", in: document)
        }
        do { _ = try await task.value; XCTFail("A cancelled action must stop before publishing its event") }
        catch is CancellationError { }
        XCTAssertNil(document.actionState)
        XCTAssertTrue(document.blocks.isEmpty)
    }
}

private final class TestActionTime: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Duration = .zero
    func read() -> Duration { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ value: Duration) { lock.lock(); defer { lock.unlock() }; self.value = value }
}
