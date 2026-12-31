import Foundation
import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class WorkspaceTonePlaybackTests: XCTestCase {
    private func refresh(_ state: inout WorkspaceTonePlayback, _ document: WorkspaceDocument) throws {
        try state.update(document: document, evaluation: WorkspaceEvaluator.evaluate(document))
    }

    func testOpeningAndReopeningADocumentAlwaysStartsMuted() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "tone(400,1/4)")])
        var state = WorkspaceTonePlayback()
        try refresh(&state, document)
        XCTAssertTrue(state.hasTones); XCTAssertTrue(state.isMuted)
        XCTAssertEqual(try state.playingTones(), [])
        try state.setMuted(false)
        XCTAssertEqual(try state.playingTones().count, 1)
        let reopened = try DocumentCodec.decode(DocumentCodec.encode(document))
        var reopenedState = WorkspaceTonePlayback()
        try refresh(&reopenedState, reopened)
        XCTAssertTrue(reopenedState.isMuted)
        XCTAssertEqual(try reopenedState.playingTones(), [])
        XCTAssertEqual(try state.playingTones().count, 1)
        state.close()
        XCTAssertFalse(state.hasTones); XCTAssertTrue(state.isMuted)
    }

    func testPerItemPlaybackAndGlobalMuteAreIndependent() throws {
        let first = MathBlock(source: "tone(400,1/4)"), second = MathBlock(source: "tone(1000,1/2)")
        let document = WorkspaceDocument(blocks: [first,second])
        var state = WorkspaceTonePlayback()
        try refresh(&state, document)
        try state.toggleItem(first.id)
        XCTAssertEqual(try state.playingTones().map(\.frequency), [400])
        XCTAssertTrue(state.isItemMuted(second.id))
        try state.toggleItem(second.id)
        XCTAssertEqual(try state.playingTones().map(\.frequency), [400,1000])
        try state.toggleItem(first.id)
        XCTAssertEqual(try state.playingTones().map(\.frequency), [1000])
        state.mute()
        XCTAssertEqual(try state.playingTones(), [])
        try state.setMuted(false)
        XCTAssertEqual(try state.playingTones().map(\.frequency), [1000])
    }

    func testCurrentVariableValuesUpdateWithoutGrantingNewConsent() throws {
        let block = MathBlock(source: "tone(f,1/4)")
        var document = WorkspaceDocument(blocks: [block], variables: ["f":400])
        var state = WorkspaceTonePlayback()
        try refresh(&state, document)
        document.variables["f"] = 800; document.revision = UUID()
        try refresh(&state, document)
        XCTAssertTrue(state.isMuted)
        try state.setMuted(false)
        XCTAssertEqual(try state.playingTones().map(\.frequency), [800])
        document.variables["f"] = 1000; document.revision = UUID()
        try refresh(&state, document)
        XCTAssertEqual(try state.playingTones().map(\.frequency), [1000])
    }

    func testAnErrorInAPlayingExpressionStopsAndRevokesConsent() throws {
        var document = WorkspaceDocument(blocks: [MathBlock(source: "tone(400,1/4)")])
        var state = WorkspaceTonePlayback()
        try refresh(&state, document); try state.setMuted(false)
        document.blocks[0].source = "tone(0)"; document.revision = UUID()
        XCTAssertThrowsError(try refresh(&state, document))
        XCTAssertTrue(state.isMuted)
        XCTAssertEqual(try state.playingTones(), [])
        document.blocks[0].source = "tone(400,1/4)"; document.revision = UUID()
        try refresh(&state, document)
        XCTAssertTrue(state.isMuted)
        XCTAssertEqual(try state.playingTones(), [])
    }

    func testDisabledRemovedAndDifferentDocumentsCannotKeepPlaying() throws {
        let block = MathBlock(source: "tone(400,1/4)")
        var document = WorkspaceDocument(blocks: [block])
        var state = WorkspaceTonePlayback()
        try refresh(&state, document); try state.setMuted(false)
        document.blocks[0].enabled = false
        try refresh(&state, document)
        XCTAssertEqual(try state.playingTones(), [])
        document.blocks.removeAll()
        try refresh(&state, document)
        XCTAssertEqual(try state.playingTones(), [])
        let other = WorkspaceDocument(blocks: [block])
        try refresh(&state, other)
        XCTAssertTrue(state.isMuted)
        XCTAssertEqual(try state.playingTones(), [])
    }

    func testRenderBudgetDoesNotSilentlyDropVoices() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "tone(repeat(400,65),1/4)")])
        var state = WorkspaceTonePlayback()
        try refresh(&state, document)
        XCTAssertEqual(state.count(for: document.blocks[0].id), 65)
        XCTAssertThrowsError(try state.setMuted(false)) {
            XCTAssertEqual(($0 as? MathError)?.code, "resource_limit")
        }
        XCTAssertTrue(state.isMuted)
        XCTAssertEqual(try state.playingTones(), [])
        let supported = WorkspaceDocument(blocks: [MathBlock(source: "tone(repeat(400,64),1/4)")])
        try refresh(&state, supported); try state.setMuted(false)
        XCTAssertEqual(try state.playingTones().count, 64)
    }

    func testNestedValuesPreserveEveryToneAndIgnoreUnrelatedScalars() throws {
        let block = MathBlock(source: "[1,[tone(400,1/4),tone(1000,1/2)],true]")
        let document = WorkspaceDocument(blocks: [block])
        var state = WorkspaceTonePlayback()
        try refresh(&state, document)
        XCTAssertEqual(state.count(for: block.id), 2)
        try state.setMuted(false)
        XCTAssertEqual(try state.playingTones().map(\.frequency), [400,1000])
    }

    func testInvalidMutedItemDoesNotReplayOrStopAnotherSelectedItem() throws {
        let first = MathBlock(source: "tone(400,1/4)")
        var document = WorkspaceDocument(blocks: [first,MathBlock(source: "tone(1000,1/2)")])
        var state = WorkspaceTonePlayback()
        try refresh(&state, document); try state.toggleItem(first.id)
        document.blocks[1].source = "tone(0)"; document.revision = UUID()
        try refresh(&state, document)
        XCTAssertFalse(state.isMuted)
        XCTAssertEqual(try state.playingTones().map(\.frequency), [400])
    }

    func testNewOrRestoredItemsDoNotInheritAnUnrelatedItemPlaybackGrant() throws {
        let first = MathBlock(source: "tone(400,1/4)")
        let another = MathBlock(source: "tone(900,1/4)")
        var document = WorkspaceDocument(blocks: [first])
        var state = WorkspaceTonePlayback()
        try refresh(&state, document)
        try state.toggleItem(first.id)
        document.blocks.append(another)
        try refresh(&state, document)
        XCTAssertEqual(try state.playingTones().map(\.frequency), [400])
        XCTAssertTrue(state.isItemMuted(another.id))
        document.blocks[0].enabled = false
        try refresh(&state, document)
        XCTAssertTrue(state.isMuted)
        document.blocks[0].enabled = true
        try refresh(&state, document)
        XCTAssertTrue(try state.playingTones().isEmpty)
        try state.toggleItem(another.id)
        XCTAssertEqual(try state.playingTones().map(\.frequency), [900])
        try state.toggleItem(another.id)
        XCTAssertTrue(state.isMuted)
        try state.setMuted(false)
        XCTAssertEqual(try state.playingTones().map(\.frequency), [400, 900])
    }

    func testChangingTheLastSignalToANumberRevokesPlayback() throws {
        var document = WorkspaceDocument(blocks: [MathBlock(source: "tone(440)")])
        var state = WorkspaceTonePlayback()
        try refresh(&state, document)
        try state.setMuted(false)
        document.blocks[0].source = "440"
        try refresh(&state, document)
        XCTAssertTrue(state.isMuted)
        document.blocks[0].source = "tone(880)"
        try refresh(&state, document)
        XCTAssertTrue(try state.playingTones().isEmpty)
    }
}
