import Foundation
import AxiomDocument

/// Identifies the selected analysis and every document input that can affect it.
/// Revisions are cooperative writer metadata, not a content identity.
struct NativePlotInspectionInput: Equatable, Sendable {
    let document: WorkspaceDocument
    let selectedID: UUID?
}

struct NativePlotSnapshotRequest<Input: Equatable & Sendable>: Equatable, Sendable {
    let input: Input
    fileprivate let generation = UUID()
}

/// The view reads through `current(for:)` even before its replacement task starts.
/// A cancelled or superseded worker can therefore never make an old graph,
/// intersection or coordinate visible for new input. Each window owns its state.
struct NativePlotSnapshotState<Input: Equatable & Sendable, Value: Sendable>: Sendable {
    private var request: NativePlotSnapshotRequest<Input>?
    private var value: Value?

    mutating func begin(_ input: Input) -> NativePlotSnapshotRequest<Input> {
        let next = NativePlotSnapshotRequest(input: input)
        request = next
        value = nil
        return next
    }

    @discardableResult
    mutating func complete(_ value: Value, for request: NativePlotSnapshotRequest<Input>) -> Bool {
        guard self.request == request else { return false }
        self.value = value
        return true
    }

    func current(for input: Input) -> Value? {
        request?.input == input ? value : nil
    }

    func isPending(for input: Input) -> Bool {
        request?.input == input && value == nil
    }

    mutating func cancel() {
        request = nil
        value = nil
    }
}

struct NativePlotInspectionResult: Sendable {
    var analysis: NativePlotWorkflow.Inspection?
    var error: String?
}
