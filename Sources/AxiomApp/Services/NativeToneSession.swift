#if os(macOS)
import Foundation
import Observation
import AxiomDocument
import AxiomAutomation

/// One view/window owns this session. It is deliberately absent from document
/// coding, autosave, undo and cross-window shared settings.
@MainActor @Observable
final class NativeToneSession {
    private(set) var selection = WorkspaceTonePlayback()
    private(set) var lastError: String?
    @ObservationIgnored private let player = NativeTonePlayer()

    func update(document: WorkspaceDocument, evaluation: WorkspaceEvaluation) {
        do {
            try selection.update(document: document, evaluation: evaluation)
            try apply()
        } catch { fail(error) }
    }

    func toggleGlobal() {
        do {
            try selection.setMuted(!selection.isMuted)
            try apply()
            lastError = nil
        } catch { fail(error) }
    }

    func toggleItem(_ id: UUID) {
        do {
            try selection.toggleItem(id)
            try apply()
            lastError = nil
        } catch { fail(error) }
    }

    func mute() {
        player.stop(); selection.mute(); lastError = nil
    }

    func close() {
        player.stop()
        selection.close()
        lastError = nil
    }

    private func apply() throws {
        let tones = try selection.playingTones()
        if tones.isEmpty { player.stop() }
        else { try player.play(tones) }
    }

    private func fail(_ error: Error) {
        player.stop()
        selection.mute()
        lastError = error.localizedDescription
    }
}
#endif
