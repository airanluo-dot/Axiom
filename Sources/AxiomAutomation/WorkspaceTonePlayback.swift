import Foundation
import AxiomMath
import AxiomDocument

/// Ephemeral playback consent and selection. This value has no Codable
/// conformance and performs no audio I/O or expression evaluation.
public struct WorkspaceTonePlayback: Sendable {
    public static let maximumVoices = 64
    public private(set) var isMuted = true
    public private(set) var mutedBlockIDs = Set<UUID>()
    public private(set) var groups: [(blockID: UUID, tones: [MathTone])] = []
    private var documentID: UUID?

    public init() {}
    public var hasTones: Bool { groups.contains { !$0.tones.isEmpty } }
    public func count(for blockID: UUID) -> Int { groups.first { $0.blockID == blockID }?.tones.count ?? 0 }
    public func isItemMuted(_ blockID: UUID) -> Bool { isMuted || mutedBlockIDs.contains(blockID) }

    /// Only the already-returned values are inspected. Callbacks, random
    /// sources, conditions and discarded branches are never evaluated again.
    public mutating func update(document: WorkspaceDocument, evaluation: WorkspaceEvaluation) throws {
        if documentID != document.id { close(); documentID = document.id }
        let previouslyPlaying = Set(groups.filter { !isMuted && !mutedBlockIDs.contains($0.blockID) }.map(\.blockID))
        // If collection or cancellation fails, a subsequent click must not
        // resume the previous revision's frequencies.
        groups.removeAll(keepingCapacity: false)
        var next: [(blockID: UUID, tones: [MathTone])] = []
        var invalidated: String?
        var remaining = 100_000
        func collect(_ value: MathValue, depth: Int, into tones: inout [MathTone]) throws {
            try Task.checkCancellation()
            remaining -= 1
            guard remaining >= 0, depth < 128 else { throw MathError.resourceLimit("Tone playback selection exceeds the value budget") }
            if case .tone(let tone) = value { tones.append(tone) }
            else if case .list(let values) = value {
                for value in values { try collect(value, depth: depth + 1, into: &tones) }
            }
        }
        do {
            for block in document.blocks where block.enabled && block.kind == .expression {
                guard let result = evaluation.results[block.id] else {
                    if previouslyPlaying.contains(block.id) { invalidated = "A playing tone no longer has a valid result" }
                    continue
                }
                if let error = result.error {
                    if previouslyPlaying.contains(block.id) { invalidated = error }
                    continue
                }
                if let value = result.value {
                    var tones: [MathTone] = []
                    try collect(value, depth: 0, into: &tones)
                    if !tones.isEmpty { next.append((block.id, tones)) }
                }
            }
            groups = next
            let present = Set(groups.map(\.blockID))
            mutedBlockIDs.formIntersection(present)
            if !isMuted {
                // Only previously authorized, still-valid blocks may continue
                // without another explicit click. Slider updates keep their ID.
                mutedBlockIDs.formUnion(present.subtracting(previouslyPlaying))
                if present.isSubset(of: mutedBlockIDs) { isMuted = true }
            }
            if let invalidated {
                isMuted = true
                throw MathError.domain("Tone playback stopped: " + invalidated)
            }
            if !isMuted { _ = try playingTones() }
        } catch {
            isMuted = true
            throw error
        }
    }

    public mutating func mute() { isMuted = true }

    public mutating func setMuted(_ muted: Bool) throws {
        if muted || !hasTones { isMuted = true; return }
        // Unmuting restores a partial selection. If every individual item
        // was muted, the explicit global play command selects all again.
        if groups.allSatisfy({ mutedBlockIDs.contains($0.blockID) }) { mutedBlockIDs.removeAll() }
        isMuted = false
        do { _ = try playingTones() }
        catch { isMuted = true; throw error }
    }

    /// A click while globally muted explicitly starts only the selected item.
    /// Subsequent clicks toggle that item's mute independently.
    public mutating func toggleItem(_ blockID: UUID) throws {
        guard count(for: blockID) > 0 else { return }
        if isMuted {
            mutedBlockIDs.formUnion(groups.map(\.blockID))
            mutedBlockIDs.remove(blockID)
            isMuted = false
        } else if !mutedBlockIDs.insert(blockID).inserted {
            mutedBlockIDs.remove(blockID)
        }
        if groups.allSatisfy({ mutedBlockIDs.contains($0.blockID) }) { isMuted = true }
        do { _ = try playingTones() }
        catch { isMuted = true; throw error }
    }

    public func playingTones() throws -> [MathTone] {
        guard !isMuted else { return [] }
        var result: [MathTone] = []
        for group in groups where !mutedBlockIDs.contains(group.blockID) {
            guard group.tones.count <= Self.maximumVoices - result.count else {
                throw MathError.resourceLimit("At most 64 tone voices can play at once; mute individual items to select fewer voices")
            }
            result.append(contentsOf: group.tones)
        }
        return result
    }

    public mutating func close() {
        isMuted = true; groups.removeAll(); mutedBlockIDs.removeAll(); documentID = nil
    }
}
