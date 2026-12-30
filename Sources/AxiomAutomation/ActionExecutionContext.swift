import Foundation
import AxiomMath
import AxiomDocument

/// Transient inputs supplied by a real event. Only WorkspaceActionClock can
/// construct a timer context: a client cannot label a chosen interval as dt.
public struct WorkspaceActionContext: Sendable, Equatable {
    public let elapsedMilliseconds: Double?
    public let index: Int?
    public static let manual = WorkspaceActionContext(elapsedMilliseconds: nil, index: nil)

    fileprivate init(elapsedMilliseconds: Double?, index: Int?) {
        self.elapsedMilliseconds = elapsedMilliseconds; self.index = index
    }

    public static func click(index: Int) throws -> Self {
        guard (1...100_000).contains(index) else { throw AutomationError.invalidArgument("A clicked list index must be in 1...100000") }
        return .init(elapsedMilliseconds: nil, index: index)
    }

    var bindings: [String: MathValue] {
        var values: [String: MathValue] = [:]
        if let elapsedMilliseconds { values["dt"] = .real(elapsedMilliseconds) }
        if let index { values["index"] = .integer(Int64(index)) }
        return values
    }
}

/// A tick is measured before computation, then committed only after the action
/// succeeds. Failed or stale work never advances the last committed instant.
public struct WorkspaceActionTick: Sendable {
    public let context: WorkspaceActionContext
    fileprivate let clockID: UUID
    fileprivate let previous: Duration
    fileprivate let observed: Duration
    fileprivate let generation: UInt64
}

/// The same continuous monotonic clock is used by native and Agent timers.
/// ContinuousClock includes time while the machine is asleep; wall-clock edits
/// do not affect dt. Its private epoch is never written to a document.
/// https://developer.apple.com/documentation/swift/continuousclock
public struct WorkspaceActionClock: Sendable {
    private let id: UUID
    private let readNow: @Sendable () -> Duration
    private var previous: Duration
    private var generation: UInt64 = 0

    public init() {
        let origin = ContinuousClock.now
        self.init(readNow: { origin.duration(to: ContinuousClock.now) })
    }

    /// An internal clock source permits exact scheduler-independent tests.
    init(readNow: @escaping @Sendable () -> Duration) {
        id = UUID(); self.readNow = readNow; previous = .zero
    }

    public func tick() throws -> WorkspaceActionTick {
        try Task.checkCancellation()
        let observed = readNow()
        guard observed >= previous else { throw AutomationError.invalidArgument("The monotonic action clock moved backwards") }
        let elapsed = observed - previous
        let parts = elapsed.components
        let milliseconds = Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1_000_000_000_000_000
        guard milliseconds.isFinite, milliseconds >= 0 else { throw AutomationError.invalidArgument("Elapsed action time is outside the supported range") }
        return .init(context: .init(elapsedMilliseconds: milliseconds, index: nil), clockID: id, previous: previous, observed: observed, generation: generation)
    }

    public mutating func commit(_ tick: WorkspaceActionTick) throws {
        guard tick.clockID == id, tick.generation == generation, tick.previous == previous, tick.observed >= previous else {
            throw AutomationError.invalidArgument("The action tick belongs to a different or already advanced clock")
        }
        guard generation < UInt64.max else { throw MathError.resourceLimit("The action timer clock sequence is exhausted") }
        previous = tick.observed; generation += 1
    }
}

struct ActionEventEvaluation {
    let engine: MathEngine
    let context: WorkspaceActionContext
    let nextState: ActionExecutionState

    init(engine: MathEngine, document: WorkspaceDocument, context: WorkspaceActionContext) throws {
        let seed = UInt64(document.settings.randomSeed ?? "0") ?? 0
        let existing = try document.actionState?.validated()
        let position = existing.flatMap { UInt64($0.seed) == seed ? UInt64($0.executionIndex) : nil } ?? 0
        guard position < UInt64.max else { throw MathError.resourceLimit("The action event sequence is exhausted; choose a new document random seed or explicitly reset actionState") }
        self.engine = engine.actionEventEngine(executionIndex: position)
        self.context = context
        self.nextState = .init(seed: String(seed), executionIndex: String(position + 1),
                               lastTimerElapsedMilliseconds: context.elapsedMilliseconds ?? existing?.lastTimerElapsedMilliseconds)
    }

    func evaluate(_ source: String, locals: [String: MathValue] = [:], namespace: String) throws -> MathValue {
        try engine.evaluateScoped(source, localBindings: locals, contextBindings: context.bindings, randomNamespace: namespace)
    }
    func evaluate(_ expression: MathExpression, locals: [String: MathValue] = [:], namespace: String) throws -> MathValue {
        try engine.evaluateScoped(expression, localBindings: locals, contextBindings: context.bindings, randomNamespace: namespace)
    }
}

extension AutomationService {
    func actionContext(_ value: JSONValue?) throws -> WorkspaceActionContext {
        guard let value else { return .manual }
        guard case .object(let fields) = value, Set(fields.keys).isSubset(of: ["index"]) else {
            throw AutomationError.invalidArgument("Action context accepts only an optional clicked index; timer dt must come from a live monotonic clock")
        }
        guard fields["index"] != nil else { return .manual }
        return try .click(index: fields.integer("index", range: 1...100_000))
    }
}
