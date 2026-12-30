import Foundation

/// Serial import requests retain their original batch boundaries and URL order.
/// Explicit repeats are requests, so the queue does not deduplicate them.
struct NativeImportQueue: Sendable {
    struct Batch: Equatable, Identifiable, Sendable {
        let id = UUID()
        let urls: [URL]
    }

    private(set) var active: Batch?
    private var waiting: [Batch] = []

    var hasWaitingBatches: Bool { !waiting.isEmpty }
    var waitingFileCount: Int { waiting.reduce(0) { $0 + $1.urls.count } }

    @discardableResult mutating func enqueue(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty else { return false }
        waiting.append(Batch(urls: urls))
        return true
    }

    mutating func beginNext() -> Batch? {
        guard active == nil, !waiting.isEmpty else { return nil }
        let batch = waiting.removeFirst()
        active = batch
        return batch
    }

    @discardableResult mutating func finish(_ id: UUID) -> Bool {
        guard active?.id == id else { return false }
        active = nil
        return true
    }

    /// Cancellation removes only requests already waiting. The active task
    /// keeps ownership until it finishes; a later explicit drop can queue anew.
    @discardableResult mutating func cancelWaiting() -> Int {
        let count = waitingFileCount
        waiting.removeAll()
        return count
    }
}
