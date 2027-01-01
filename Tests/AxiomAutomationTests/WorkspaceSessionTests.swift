import XCTest
import AxiomDocument
@testable import AxiomAutomation

final class WorkspaceSessionTests: XCTestCase {
    func testAnExternalEditWithoutANewRevisionDoesNotGetOverwritten() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("跨端修改.axiom")
        let registry = WorkspaceSessionRegistry(), store = DocumentStore()
        let doc = try store.save(WorkspaceDocument(blocks: [.init(source: "1/3")]), to: file)
        let session = try registry.open(doc, at: file)
        _ = try registry.edit(session.id) { original in
            var edited = original
            edited.blocks[0].source = "2/3"
            return edited
        }
        var external = doc
        external.blocks[0].source = "3/4"
        let bytes = try JSONEncoder().encode(external)
        try bytes.write(to: file, options: .atomic)
        XCTAssertThrowsError(try registry.save(session.id))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        XCTAssertTrue(try registry.get(session.id).dirty)
        let copy = directory.appendingPathComponent("copy.axiom")
        let saved = try registry.save(session.id, to: copy)
        XCTAssertEqual(saved.document.blocks[0].source, "2/3")
        try JSONEncoder().encode(saved.document).write(to: copy, options: .atomic)
        XCTAssertNoThrow(try registry.save(session.id))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
    }

    func testAgentSessionUsesRealUndoRedoAndDiskConflictDetection() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let registry = WorkspaceSessionRegistry()
        let service = AutomationService(rootURL: directory, sessions: registry)
        let opened = try service.execute(.init(operation: "session.open", arguments: ["document": .from(WorkspaceDocument(variables: ["a": 2]))]))
        let id = try XCTUnwrap(opened["id"].stringValue)
        let edited = try service.execute(.init(operation: "session.action", arguments: ["id": .string(id), "expression": .string("a -> a*3")]))
        XCTAssertEqual(edited["document"]["variables"]["a"], .number(6))
        let undone = try service.execute(.init(operation: "session.undo", arguments: ["id": .string(id)]))
        XCTAssertEqual(undone["document"]["variables"]["a"], .number(2))
        XCTAssertNotEqual(undone["document"]["revision"], opened["document"]["revision"])
        _ = try service.execute(.init(operation: "session.redo", arguments: ["id": .string(id)]))
        let saved = try service.execute(.init(operation: "session.save", arguments: ["id": .string(id), "path": .string("work.axiom")]))
        XCTAssertEqual(saved["dirty"], .bool(false))
        let file = directory.appendingPathComponent("work.axiom"), store = DocumentStore()
        var external = try store.load(from: file); let revision = external.revision
        external.title = "Edited in another client"
        _ = try store.save(external, to: file, expectedRevision: revision)
        XCTAssertThrowsError(try service.execute(.init(operation: "session.save", arguments: ["id": .string(id)])))
        XCTAssertEqual(try store.load(from: file).title, "Edited in another client")
    }
    func testTimerRunIsOneUndoTransactionAndReportsActualTicks() throws {
        let registry = WorkspaceSessionRegistry()
        let opened = try registry.open(WorkspaceDocument(variables: ["a": 0]))
        _ = try registry.startTimer(opened.id, expression: "a -> a+1", interval: 0.02, maximumTicks: 3)
        let finished = try waitForTimer(registry, id: opened.id)
        XCTAssertEqual(finished.timerTicks, 3)
        XCTAssertEqual(finished.document.variables["a"], 3)
        XCTAssertNil(finished.lastTimerError)
        let undone = try registry.undo(opened.id)
        XCTAssertEqual(undone.document.variables["a"], 0)
        XCTAssertFalse(undone.canUndo)
        XCTAssertEqual(try registry.undo(opened.id, redo: true).document.variables["a"], 3)
    }
    func testTimerStopsAtDomainErrorWithoutPartialVariableChanges() throws {
        let registry = WorkspaceSessionRegistry()
        let opened = try registry.open(WorkspaceDocument(variables: ["a": 0, "b": 0]))
        _ = try registry.startTimer(opened.id, expression: "a -> a+1; b -> 1/(2-a)", interval: 0.02)
        let finished = try waitForTimer(registry, id: opened.id)
        XCTAssertEqual(finished.timerTicks, 2)
        XCTAssertEqual(finished.document.variables["a"], 2)
        XCTAssertEqual(finished.document.variables["b"], 1)
        XCTAssertNotNil(finished.lastTimerError)
        XCTAssertEqual(try registry.undo(opened.id).document.variables["a"], 0)
    }
    private func waitForTimer(_ registry: WorkspaceSessionRegistry, id: UUID) throws -> WorkspaceSessionSnapshot {
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            let snapshot = try registry.get(id)
            if !snapshot.timerRunning { return snapshot }
            Thread.sleep(forTimeInterval: 0.01)
        }
        _ = try registry.stopTimer(id)
        XCTFail("Live timer did not finish its bounded work")
        return try registry.get(id)
    }
}
