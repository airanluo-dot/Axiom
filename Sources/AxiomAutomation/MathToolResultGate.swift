import Foundation

/// Associates completed tool results with the exact editable input that made
/// them. A historical result may remain visible, but it cannot be inserted
/// after edits, cancellation, or a newer (even invalid) calculation attempt.
public struct MathToolResultGate<Input: Equatable & Sendable>: Sendable {
    public struct Request: Equatable, Sendable {
        public let id: UUID
        public let input: Input
    }

    private var active: Request?
    private var completedInput: Input?

    public init() {}

    public mutating func begin(for input: Input) -> Request {
        let request = Request(id: UUID(), input: input)
        active = request
        completedInput = nil
        return request
    }

    public func isCurrent(_ request: Request) -> Bool { active == request }

    @discardableResult
    public mutating func complete(_ request: Request, currentInput: Input, allowsInsertion: Bool = true) -> Bool {
        guard active == request, request.input == currentInput else { return false }
        active = nil
        completedInput = allowsInsertion ? request.input : nil
        return true
    }

    public func canInsert(for input: Input) -> Bool { active == nil && completedInput == input }

    /// The view can render an edit before onChange runs. canInsert performs the
    /// same equality check immediately; this also invalidates queued completions.
    @discardableResult
    public mutating func inputChanged(to input: Input) -> Bool {
        if let active, active.input != input { invalidate(); return true }
        if let completedInput, completedInput != input { invalidate(); return true }
        return false
    }

    public mutating func invalidate() {
        active = nil
        completedInput = nil
    }
}
