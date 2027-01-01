import Foundation
import Dispatch
import AxiomDocument

public struct WorkspaceSessionSnapshot: Codable, Sendable {
    public var id: UUID
    public var document: WorkspaceDocument
    public var path: String?
    public var diskRevision: UUID?
    public var dirty: Bool
    public var canUndo: Bool
    public var canRedo: Bool
    public var timerRunning: Bool
    public var timerTicks: Int
    public var lastTimerError: String?
    public var sliderRunning: Bool
    public var sliderBlockID: UUID?
    public var sliderState: SliderAnimationState?
    public var sliderTicks: Int
    public var lastSliderError: String?
}

/// Process-local, explicitly opened workspaces for long-lived CLI/MCP clients.
/// Every entry and timer callback is protected by the same lock. Computation is
/// delegated to WorkspaceEvaluator; no transport owns alternative mathematics.
public final class WorkspaceSessionRegistry: @unchecked Sendable {
    private struct Entry {
        var history: DocumentHistory
        var url: URL?
        var diskRevision: UUID?
        var original: WorkspaceDocument?
        var timer: DispatchSourceTimer?
        var timerToken: UUID?
        var actionClock: WorkspaceActionClock?
        var timerTicks = 0
        var timerRecordedUndo = false
        var lastTimerError: String?
        var activeSliderID: UUID?
        var sliderState: SliderAnimationState?
        var sliderTicks = 0
        var lastSliderError: String?
    }
    private var entries: [UUID: Entry] = [:]
    private let lock = NSLock()
    private let timerQueue = DispatchQueue(label: "io.github.airanluo-dot.Axiom.agent-timers", qos: .userInitiated)
    private let animationClockFactory: @Sendable () -> WorkspaceActionClock

    public init() { animationClockFactory = { WorkspaceActionClock() } }
    init(animationClockFactory: @escaping @Sendable () -> WorkspaceActionClock) {
        self.animationClockFactory = animationClockFactory
    }
    deinit { for entry in entries.values { entry.timer?.cancel() } }

    private func snapshot(_ id: UUID, _ entry: Entry) -> WorkspaceSessionSnapshot {
        .init(id: id, document: entry.history.current, path: entry.url?.path,
              diskRevision: entry.diskRevision, dirty: entry.diskRevision != entry.history.current.revision,
              canUndo: entry.history.canUndo, canRedo: entry.history.canRedo,
              timerRunning: entry.timer != nil && entry.activeSliderID == nil,
              timerTicks: entry.timerTicks, lastTimerError: entry.lastTimerError,
              sliderRunning: entry.timer != nil && entry.activeSliderID != nil,
              sliderBlockID: entry.activeSliderID ?? entry.sliderState?.blockID,
              sliderState: entry.sliderState, sliderTicks: entry.sliderTicks, lastSliderError: entry.lastSliderError)
    }
    private func entry(_ id: UUID) throws -> Entry {
        guard let result = entries[id] else { throw AutomationError.invalidArgument("Unknown workspace session: \(id)") }
        return result
    }
    private func stop(_ entry: inout Entry, preserveSliderState: Bool = false) {
        entry.timer?.cancel(); entry.timer = nil; entry.timerToken = nil; entry.actionClock = nil
        entry.activeSliderID = nil
        if !preserveSliderState { entry.sliderState = nil }
    }
    public func open(_ document: WorkspaceDocument, at url: URL? = nil) throws -> WorkspaceSessionSnapshot {
        let valid = try document.validated()
        lock.lock(); defer { lock.unlock() }
        let id = UUID(), entry = Entry(history: DocumentHistory(valid), url: url, diskRevision: url == nil ? nil : valid.revision,
                                      original: url == nil ? nil : valid)
        entries[id] = entry
        return snapshot(id, entry)
    }
    public func get(_ id: UUID) throws -> WorkspaceSessionSnapshot {
        lock.lock(); defer { lock.unlock() }; return try snapshot(id, entry(id))
    }
    public func list() -> [WorkspaceSessionSnapshot] {
        lock.lock(); defer { lock.unlock() }
        return entries.keys.sorted { $0.uuidString < $1.uuidString }.compactMap { id in entries[id].map { snapshot(id, $0) } }
    }
    public func edit(_ id: UUID, expectedRevision: UUID? = nil, transform: (WorkspaceDocument) throws -> WorkspaceDocument) throws -> WorkspaceSessionSnapshot {
        lock.lock(); defer { lock.unlock() }
        var entry = try entry(id)
        if let expectedRevision, expectedRevision != entry.history.current.revision {
            throw DocumentError.conflict(expected: expectedRevision, actual: entry.history.current.revision)
        }
        let replacement = try transform(entry.history.current).validated()
        stop(&entry)
        if replacement != entry.history.current {
            var updated = replacement; updated.revision = UUID()
            entry.history.replace(with: updated)
        }
        entries[id] = entry; return snapshot(id, entry)
    }
    public func undo(_ id: UUID, redo: Bool = false) throws -> WorkspaceSessionSnapshot {
        lock.lock(); defer { lock.unlock() }
        var entry = try entry(id); stop(&entry)
        if redo { entry.history.redo(renewRevision: true) } else { entry.history.undo(renewRevision: true) }
        entries[id] = entry; return snapshot(id, entry)
    }
    public func save(_ id: UUID, to destination: URL? = nil, expectedDiskRevision: UUID? = nil) throws -> WorkspaceSessionSnapshot {
        lock.lock(); defer { lock.unlock() }
        var entry = try entry(id)
        guard let url = destination ?? entry.url else { throw AutomationError.invalidArgument("A new session needs a destination path to save") }
        let expected = expectedDiskRevision ?? (url == entry.url ? entry.diskRevision : nil)
        let saved = try DocumentStore().save(entry.history.current, to: url, expectedRevision: expected,
                                             original: url == entry.url ? entry.original : nil)
        entry.history.acknowledgeSave(revision: saved.revision)
        entry.url = url; entry.diskRevision = saved.revision; entry.original = saved
        entries[id] = entry; return snapshot(id, entry)
    }
    public func close(_ id: UUID, discardUnsaved: Bool = false) throws {
        lock.lock(); defer { lock.unlock() }
        var entry = try entry(id)
        guard discardUnsaved || entry.diskRevision == entry.history.current.revision else {
            throw AutomationError.invalidArgument("Session has unsaved changes. Save it or explicitly set discardUnsaved=true.")
        }
        stop(&entry); entries.removeValue(forKey: id)
    }
    public func startTimer(_ id: UUID, expression: String, interval: Double, maximumTicks: Int? = nil, mathModules: [any MathFunctionModule] = []) throws -> WorkspaceSessionSnapshot {
        guard interval.isFinite, (0.02...86_400).contains(interval), maximumTicks.map({ $0 > 0 }) ?? true else { throw AutomationError.invalidArgument("Timer interval must be 0.02...86400 seconds and maximumTicks, when supplied, must be positive") }
        lock.lock(); defer { lock.unlock() }
        var entry = try entry(id)
        // Syntax checks cannot invent an elapsed first dt or consume a random event.
        try WorkspaceEvaluator.validateAction(expression, in: entry.history.current, mathModules: mathModules)
        stop(&entry)
        let token = UUID(), timer = DispatchSource.makeTimerSource(queue: timerQueue)
        entry.timer = timer; entry.timerToken = token; entry.timerTicks = 0
        entry.actionClock = WorkspaceActionClock()
        entry.timerRecordedUndo = false; entry.lastTimerError = nil
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self] in self?.tick(id, token: token, expression: expression, maximumTicks: maximumTicks, mathModules: mathModules) }
        entries[id] = entry; timer.resume()
        return snapshot(id, entry)
    }
    public func stopTimer(_ id: UUID) throws -> WorkspaceSessionSnapshot {
        lock.lock(); defer { lock.unlock() }
        var entry = try entry(id)
        guard entry.activeSliderID == nil else { throw AutomationError.invalidArgument("A slider animation is running; use session.slider.stop") }
        stop(&entry, preserveSliderState: true); entries[id] = entry; return snapshot(id, entry)
    }

    public func startSlider(_ id: UUID, blockID: UUID, interval: Double = 0.04,
                            maximumTicks: Int? = nil, resume: Bool = true,
                            mathModules: [any MathFunctionModule] = []) throws -> WorkspaceSessionSnapshot {
        guard interval.isFinite, (0.02...86_400).contains(interval), maximumTicks.map({ $0 > 0 }) ?? true else {
            throw AutomationError.invalidArgument("Animation interval must be 0.02...86400 seconds and maximumTicks, when supplied, must be positive")
        }
        lock.lock(); defer { lock.unlock() }
        var entry = try entry(id)
        let previous = resume && entry.sliderState?.blockID == blockID ? entry.sliderState : nil
        let initial = try WorkspaceSliders.advance(blockID: blockID, in: entry.history.current,
            elapsedSeconds: 0, state: previous, mathModules: mathModules)
        stop(&entry)
        entry.sliderState = initial.state; entry.sliderTicks = 0; entry.lastSliderError = nil
        entry.timerRecordedUndo = false
        if initial.completed {
            entries[id] = entry
            return snapshot(id, entry)
        }
        let token = UUID(), timer = DispatchSource.makeTimerSource(queue: timerQueue)
        entry.timer = timer; entry.timerToken = token; entry.activeSliderID = blockID
        entry.actionClock = animationClockFactory()
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self] in
            self?.tickSlider(id, token: token, blockID: blockID, maximumTicks: maximumTicks, mathModules: mathModules)
        }
        entries[id] = entry; timer.resume()
        return snapshot(id, entry)
    }

    public func stopSlider(_ id: UUID) throws -> WorkspaceSessionSnapshot {
        lock.lock(); defer { lock.unlock() }
        var entry = try entry(id)
        guard entry.timer == nil || entry.activeSliderID != nil else {
            throw AutomationError.invalidArgument("An action timer is running; use session.timer.stop")
        }
        stop(&entry, preserveSliderState: true)
        entries[id] = entry; return snapshot(id, entry)
    }

    private func tickSlider(_ id: UUID, token: UUID, blockID: UUID, maximumTicks: Int?, mathModules: [any MathFunctionModule]) {
        lock.lock(); defer { lock.unlock() }
        guard var entry = entries[id], entry.timerToken == token, entry.activeSliderID == blockID else { return }
        do {
            guard var clock = entry.actionClock, entry.sliderTicks < Int.max else {
                throw AutomationError.invalidArgument("The slider animation clock is unavailable or exhausted")
            }
            let tick = try clock.tick()
            guard let milliseconds = tick.context.elapsedMilliseconds else {
                throw AutomationError.invalidArgument("The animation clock did not measure an elapsed duration")
            }
            let advanced = try WorkspaceSliders.advance(blockID: blockID, in: entry.history.current,
                elapsedSeconds: milliseconds / 1000, state: entry.sliderState, mathModules: mathModules)
            try clock.commit(tick)
            if advanced.document != entry.history.current {
                var changed = advanced.document; changed.revision = UUID()
                entry.history.replace(with: changed, recordUndo: !entry.timerRecordedUndo)
                entry.timerRecordedUndo = true
            }
            entry.sliderState = advanced.state; entry.actionClock = clock; entry.sliderTicks += 1
            if advanced.completed || maximumTicks.map({ entry.sliderTicks >= $0 }) == true {
                stop(&entry, preserveSliderState: true)
            }
        } catch {
            entry.lastSliderError = error.localizedDescription
            stop(&entry, preserveSliderState: true)
        }
        entries[id] = entry
    }
    private func tick(_ id: UUID, token: UUID, expression: String, maximumTicks: Int?, mathModules: [any MathFunctionModule]) {
        lock.lock(); defer { lock.unlock() }
        guard var entry = entries[id], entry.timerToken == token else { return }
        do {
            guard var clock = entry.actionClock, entry.timerTicks < Int.max else { throw AutomationError.invalidArgument("The action timer state is unavailable or exhausted") }
            let tick = try clock.tick()
            var next = try WorkspaceEvaluator.performAction(expression, in: entry.history.current, context: tick.context, mathModules: mathModules)
            try clock.commit(tick)
            if next != entry.history.current {
                next.revision = UUID()
                entry.history.replace(with: next, recordUndo: !entry.timerRecordedUndo)
                entry.timerRecordedUndo = true
            }
            entry.actionClock = clock
            entry.timerTicks += 1
            if let maximumTicks, entry.timerTicks >= maximumTicks { stop(&entry) }
        } catch { entry.lastTimerError = error.localizedDescription; stop(&entry) }
        entries[id] = entry
    }
}

extension AutomationService {
    func sessionOperation(_ request: AutomationRequest) throws -> JSONValue {
        guard let sessions else { throw AutomationError.notSupported("Workspace sessions require a long-lived host: use axiom serve, MCP stdio, or inject a WorkspaceSessionRegistry into AutomationService.") }
        let a = request.arguments
        if request.operation == "session.open" {
            if let path = a["path"]?.stringValue {
                let url = try resolvedURL(path)
                return try .from(sessions.open(DocumentStore().load(from: url), at: url))
            }
            let document = try a["document"]?.decode(WorkspaceDocument.self) ?? WorkspaceDocument(title: a.string("title", default: "Untitled"))
            return try .from(sessions.open(document))
        }
        if request.operation == "session.list" { return try .from(sessions.list()) }
        guard let id = UUID(uuidString: try a.string("id")) else { throw AutomationError.invalidArgument("id must be a session UUID") }
        switch request.operation {
        case "session.get": return try .from(sessions.get(id))
        case "session.close":
            try sessions.close(id, discardUnsaved: a["discardUnsaved"]?.boolValue ?? false)
            return .object(["closed": .bool(true)])
        case "session.undo": return try .from(sessions.undo(id))
        case "session.redo": return try .from(sessions.undo(id, redo: true))
        case "session.save":
            let destination = try a["path"].map { try resolvedURL($0.decode(String.self)) }
            let expected = try sessionRevision(a, key: "expectedDiskRevision")
            return try .from(sessions.save(id, to: destination, expectedDiskRevision: expected))
        case "session.timer.start":
            let limit = a["maximumTicks"] == nil ? nil : try a.integer("maximumTicks", range: 1...1_000_000)
            return try .from(sessions.startTimer(id, expression: a.string("expression"), interval: a.number("interval", default: 1), maximumTicks: limit, mathModules: mathModules))
        case "session.timer.stop": return try .from(sessions.stopTimer(id))
        case "session.slider.start":
            guard let blockID = UUID(uuidString: try a.string("blockID")) else { throw AutomationError.invalidArgument("blockID must be a UUID") }
            let limit = a["maximumTicks"] == nil ? nil : try a.integer("maximumTicks", range: 1...1_000_000)
            if let resume = a["resume"], resume.boolValue == nil { throw AutomationError.invalidArgument("resume must be a Boolean") }
            return try .from(sessions.startSlider(id, blockID: blockID, interval: a.number("interval", default: 0.04),
                maximumTicks: limit, resume: a["resume"]?.boolValue ?? true, mathModules: mathModules))
        case "session.slider.stop": return try .from(sessions.stopSlider(id))
        case "session.edit", "session.action":
            return try .from(sessions.edit(id, expectedRevision: sessionRevision(a, key: "expectedRevision")) { document in
                var arguments = a
                arguments.removeValue(forKey: "id"); arguments.removeValue(forKey: "path")
                if let blockID = arguments.removeValue(forKey: "blockID") { arguments["id"] = blockID }
                arguments["document"] = try .from(document)
                let operation = request.operation == "session.edit" ? "document.edit" : "document.action"
                return try execute(.init(operation: operation, arguments: arguments)).decode(WorkspaceDocument.self)
            })
        default: throw AutomationError.unknownOperation(request.operation)
        }
    }
    private func sessionRevision(_ arguments: [String: JSONValue], key: String) throws -> UUID? {
        guard let value = arguments[key] else { return nil }
        guard let string = value.stringValue, let id = UUID(uuidString: string) else { throw AutomationError.invalidArgument("\(key) must be a UUID") }
        return id
    }
}
