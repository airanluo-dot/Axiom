import XCTest
@testable import AxiomDocument

final class WorkspaceReloadDecisionTests: XCTestCase {
    func testCleanReloadAdoptsContentEvenWhenRevisionDidNotChange() {
        let original = WorkspaceDocument(blocks: [MathBlock(source: "y=x")])
        var external = original
        external.blocks[0].source = "y=2x"
        let decision = WorkspaceReloadDecision(current: original, incoming: external, previous: original)
        XCTAssertEqual(original.revision, external.revision)
        XCTAssertEqual(decision.workspace, external)
        XCTAssertNil(decision.externalChange)
    }

    func testConflictingLocalAndExternalEditsPreserveBothFullDocuments() {
        let original = WorkspaceDocument(blocks: [MathBlock(source: "x+1")])
        var local = original
        local.title = "尚未保存的课堂笔记"
        var external = original
        external.blocks[0].source = "x+2"
        let decision = WorkspaceReloadDecision(current: local, incoming: external, previous: original)
        XCTAssertEqual(decision.workspace, local)
        XCTAssertEqual(decision.externalChange, external)
        XCTAssertEqual(local.revision, external.revision)
    }

    func testLaterMatchingDiskSnapshotResolvesTheOlderPendingConflict() {
        let original = WorkspaceDocument(title: "original")
        var local = original
        local.title = "local"
        var oldExternal = original
        oldExternal.title = "obsolete external"
        let conflict = WorkspaceReloadDecision(current: local, incoming: oldExternal, previous: original)
        XCTAssertEqual(conflict.externalChange, oldExternal)

        // Another writer makes the disk agree with the live workspace before
        // the user answers the conflict alert. The old choice must disappear.
        let latest = WorkspaceReloadDecision(current: conflict.workspace, incoming: local, previous: oldExternal)
        XCTAssertEqual(latest.workspace, local)
        XCTAssertNil(latest.externalChange)
    }

    func testNewConflictReplacesOnlyThePendingExternalChoice() {
        let original = WorkspaceDocument(title: "original")
        var local = original
        local.title = "local"
        var firstExternal = original
        firstExternal.title = "first external"
        var secondExternal = original
        secondExternal.title = "newest external"
        let first = WorkspaceReloadDecision(current: local, incoming: firstExternal, previous: original)
        let second = WorkspaceReloadDecision(current: first.workspace, incoming: secondExternal, previous: firstExternal)
        XCTAssertEqual(second.workspace, local)
        XCTAssertEqual(second.externalChange, secondExternal)
        XCTAssertNotEqual(second.externalChange, first.externalChange)
    }

    func testAdoptableSnapshotClearsEarlierConflictAfterLocalUndo() {
        let original = WorkspaceDocument(title: "original")
        var local = original
        local.title = "local"
        var external = original
        external.title = "external"
        let first = WorkspaceReloadDecision(current: local, incoming: external, previous: original)
        XCTAssertNotNil(first.externalChange)

        // The user undoes the local edit; the next coordinated read can now be
        // adopted. No stale conflict may continue blocking the save snapshot.
        let afterUndo = WorkspaceReloadDecision(current: original, incoming: external, previous: original)
        XCTAssertEqual(afterUndo.workspace, external)
        XCTAssertNil(afterUndo.externalChange)
    }

    func testInitialReadKeepsExistingNoPreviousSnapshotSemantics() {
        let placeholder = WorkspaceDocument()
        let loaded = WorkspaceDocument(title: "saved", variables: ["a": 4])
        let decision = WorkspaceReloadDecision(current: placeholder, incoming: loaded, previous: nil)
        XCTAssertEqual(decision.workspace, loaded)
        XCTAssertNil(decision.externalChange)
    }

    func testConflictingReloadDoesNotChangeTheExistingUndoHistory() {
        let original = WorkspaceDocument(title: "original")
        var local = original
        local.title = "local"
        var external = original
        external.title = "external"
        var history = DocumentHistory(original)
        history.replace(with: local)
        let decision = WorkspaceReloadDecision(current: history.current, incoming: external, previous: original)
        XCTAssertEqual(decision.workspace, history.current)
        XCTAssertEqual(decision.externalChange, external)
        XCTAssertTrue(history.canUndo)
        history.undo()
        XCTAssertEqual(history.current, original)
        history.redo()
        XCTAssertEqual(history.current, local)
    }
}
