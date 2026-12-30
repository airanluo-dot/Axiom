import Foundation

/// Portable action-event state, restored with the document by undo/redo.
/// executionIndex is the next event position, not a count of random samples.
/// Decimal text keeps UInt64 values intact in JSON clients using binary64.
public struct ActionExecutionState: Codable, Equatable, Sendable {
    public var seed: String
    public var executionIndex: String
    public var lastTimerElapsedMilliseconds: Double?

    public init(seed: String = "0", executionIndex: String = "0", lastTimerElapsedMilliseconds: Double? = nil) {
        self.seed = seed
        self.executionIndex = executionIndex
        self.lastTimerElapsedMilliseconds = lastTimerElapsedMilliseconds
    }

    public func validated() throws -> Self {
        for (name, text) in [("seed", seed), ("executionIndex", executionIndex)] {
            guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }), UInt64(text) != nil else {
                throw DocumentError.invalid("Action state " + name + " must be decimal UInt64 text")
            }
        }
        if let elapsed = lastTimerElapsedMilliseconds, !elapsed.isFinite || elapsed < 0 {
            throw DocumentError.invalid("An action's measured elapsed milliseconds must be finite and nonnegative")
        }
        return self
    }
}
