import Foundation
import AxiomMath
import AxiomDocument

public struct ResolvedSlider: Codable, Equatable, Sendable {
    public let blockID: UUID
    public let variable: String
    public let minimum: Double
    public let maximum: Double
    public let step: Double
    public let value: Double
    public let period: Double
    public let mode: SliderAnimationMode
    public let direction: SliderAnimationDirection
}

/// A runtime continuation, not automatically running document metadata. The
/// unquantized fraction is independent of the displayed value: many short
/// ticks can accumulate through a coarse step without stopping the animation.
public struct SliderAnimationState: Codable, Equatable, Sendable {
    public let blockID: UUID
    public let variable: String
    public let mode: SliderAnimationMode
    public let initialDirection: SliderAnimationDirection
    public let direction: SliderAnimationDirection
    public let minimum: Double
    public let maximum: Double
    public let fraction: Double
    public let lastValue: Double
    public let completed: Bool
    public var position: Double { minimum + fraction * (maximum - minimum) }
}

public struct SliderAdvanceResult: Codable, Equatable, Sendable {
    public var document: WorkspaceDocument
    public let slider: ResolvedSlider
    public let state: SliderAnimationState
    public let completed: Bool
    public let elapsedSeconds: Double
}

public enum WorkspaceSliders {
    public static func resolve(blockID: UUID, in document: WorkspaceDocument,
                               mathModules: [any MathFunctionModule] = []) throws -> ResolvedSlider {
        _ = try document.validated()
        let engine = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        return try resolve(blockID: blockID, in: document, engine: engine)
    }

    static func resolve(blockID: UUID, in document: WorkspaceDocument, engine: MathEngine) throws -> ResolvedSlider {
        try Task.checkCancellation()
        guard let block = document.blocks.first(where: { $0.id == blockID }), block.enabled,
              block.kind == .slider, let slider = block.slider else {
            throw AutomationError.invalidArgument("blockID must identify an enabled slider")
        }
        _ = try slider.validated()
        let name = try MathEngine.validatedIdentifier(slider.variable)
        func number(_ expression: String?, fallback: Double, label: String) throws -> Double {
            guard let source = SliderConfiguration.expression(expression) else { return fallback }
            do {
                let number = try engine.evaluate(source).requireReal()
                guard number.isFinite else { throw MathError.domain("The result is not finite") }
                return number
            } catch is CancellationError { throw CancellationError() }
            catch let error as MathError {
                if case .resourceLimit = error { throw error }
                throw AutomationError.invalidArgument("Slider \(name) \(label): \(error.localizedDescription)")
            } catch {
                throw AutomationError.invalidArgument("Slider \(name) \(label): \(error.localizedDescription)")
            }
        }
        let minimum = try number(slider.minimumExpression, fallback: slider.minimum, label: "minimum")
        let maximum = try number(slider.maximumExpression, fallback: slider.maximum, label: "maximum")
        let step = try number(slider.stepExpression, fallback: slider.step, label: "step")
        guard minimum < maximum, (maximum - minimum).isFinite, step > 0, step.isFinite else {
            throw AutomationError.invalidArgument("Slider \(name) needs finite increasing resolved bounds, a finite range width, and a positive finite step")
        }
        guard slider.value >= minimum, slider.value <= maximum else {
            throw AutomationError.invalidArgument("Slider \(name) value \(slider.value) is outside resolved bounds [\(minimum), \(maximum)]")
        }
        return .init(blockID: blockID, variable: name, minimum: minimum, maximum: maximum,
                     step: step, value: slider.value, period: slider.period,
                     mode: slider.resolvedMode, direction: slider.resolvedDirection)
    }

    public static func validate(_ document: WorkspaceDocument, mathModules: [any MathFunctionModule] = []) throws {
        guard document.blocks.contains(where: { $0.enabled && $0.kind == .slider }) else { return }
        let engine = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        try validate(document, engine: engine)
    }

    static func validate(_ document: WorkspaceDocument, engine: MathEngine) throws {
        for block in document.blocks where block.enabled && block.kind == .slider {
            _ = try resolve(blockID: block.id, in: document, engine: engine)
        }
    }

    /// Returns a fresh continuation without advancing or quantizing a value.
    public static func initialState(for slider: ResolvedSlider) -> SliderAnimationState {
        state(slider, fraction: (slider.value - slider.minimum) / (slider.maximum - slider.minimum),
              direction: slider.direction, value: slider.value, completed: false)
    }

    /// Stateless mathematical advancement. Live hosts measure elapsedSeconds with
    /// their shared monotonic clock; a command may explicitly advance a chosen
    /// duration without pretending that its request was a real scheduled tick.
    public static func advance(blockID: UUID, in document: WorkspaceDocument,
                               elapsedSeconds: Double, state previous: SliderAnimationState? = nil,
                               mathModules: [any MathFunctionModule] = []) throws -> SliderAdvanceResult {
        guard elapsedSeconds.isFinite, elapsedSeconds >= 0 else {
            throw AutomationError.invalidArgument("elapsedSeconds must be a finite nonnegative duration")
        }
        let slider = try resolve(blockID: blockID, in: document, mathModules: mathModules)
        let prior = previous ?? initialState(for: slider)
        try validate(prior, for: slider)
        let width = slider.maximum - slider.minimum
        let fraction: Double
        if prior.minimum == slider.minimum, prior.maximum == slider.maximum {
            fraction = prior.fraction
        } else {
            // Dynamic bounds preserve the unsnapped mathematical position. They
            // never silently clamp an obsolete continuation into a new interval.
            let position = prior.position
            guard position >= slider.minimum, position <= slider.maximum else {
                throw AutomationError.invalidArgument("The unsnapped animation position is outside the changed slider bounds; start a new run from the current value")
            }
            fraction = (position - slider.minimum) / width
        }
        guard elapsedSeconds > 0, !prior.completed else {
            let unchanged = state(slider, fraction: fraction, direction: prior.direction,
                                  value: slider.value, completed: prior.completed)
            return .init(document: document, slider: slider, state: unchanged,
                         completed: unchanged.completed, elapsedSeconds: elapsedSeconds)
        }

        var nextFraction: Double
        var direction = prior.direction
        var completed = false
        switch slider.mode {
        case .loop:
            let start = direction == .forward ? fraction : 1 - fraction
            let increment = elapsedSeconds.truncatingRemainder(dividingBy: slider.period) / slider.period
            let progress = (start + increment).truncatingRemainder(dividingBy: 1)
            nextFraction = direction == .forward ? progress : 1 - progress
        case .pingPong:
            let start = direction == .forward ? fraction : 2 - fraction
            let increment: Double
            if slider.period <= Double.greatestFiniteMagnitude / 2 {
                let cycle = 2 * slider.period
                increment = elapsedSeconds.truncatingRemainder(dividingBy: cycle) / slider.period
            } else {
                increment = elapsedSeconds / slider.period
            }
            let phase = (start + increment).truncatingRemainder(dividingBy: 2)
            if phase < 1 {
                nextFraction = phase; direction = .forward
            } else {
                nextFraction = 2 - phase; direction = .reverse
            }
        case .once:
            let remaining = direction == .forward ? 1 - fraction : fraction
            if elapsedSeconds >= remaining * slider.period {
                nextFraction = direction == .forward ? 1 : 0
                completed = true
            } else {
                let increment = elapsedSeconds / slider.period
                nextFraction = fraction + (direction == .forward ? increment : -increment)
            }
        }
        nextFraction = min(1, max(0, nextFraction))
        let raw = slider.minimum + nextFraction * width
        let value = quantized(raw, in: slider)
        let candidate = try WorkspaceEvaluator.replacingVariableUnchecked(slider.variable, value: value, in: document)
        let finalEngine = try WorkspaceEvaluator.makeEngine(candidate, mathModules: mathModules).0
        // A slider can change another slider's bounds, or its own bounds through
        // a function. The complete candidate must be valid before any write.
        try validate(candidate, engine: finalEngine)
        let finalSlider = try resolve(blockID: blockID, in: candidate, engine: finalEngine)
        let finalFraction: Double
        if finalSlider.minimum == slider.minimum, finalSlider.maximum == slider.maximum {
            finalFraction = nextFraction
        } else {
            guard raw >= finalSlider.minimum, raw <= finalSlider.maximum else {
                throw AutomationError.invalidArgument("The candidate's dynamic bounds exclude its unsnapped animation position; no value was published")
            }
            finalFraction = (raw - finalSlider.minimum) / (finalSlider.maximum - finalSlider.minimum)
            // A moving endpoint may cease to be terminal after the candidate is
            // applied. Completion refers to the actual resulting range.
            completed = completed && (direction == .forward ? finalFraction == 1 : finalFraction == 0)
        }
        let continuation = state(finalSlider, fraction: finalFraction, direction: direction,
                                 value: value, completed: completed)
        return .init(document: candidate, slider: finalSlider, state: continuation,
                     completed: completed, elapsedSeconds: elapsedSeconds)
    }

    private static func state(_ slider: ResolvedSlider, fraction: Double, direction: SliderAnimationDirection,
                              value: Double, completed: Bool) -> SliderAnimationState {
        .init(blockID: slider.blockID, variable: slider.variable, mode: slider.mode,
              initialDirection: slider.direction, direction: direction, minimum: slider.minimum,
              maximum: slider.maximum, fraction: fraction, lastValue: value, completed: completed)
    }

    private static func validate(_ state: SliderAnimationState, for slider: ResolvedSlider) throws {
        guard state.blockID == slider.blockID, state.variable == slider.variable,
              state.mode == slider.mode, state.initialDirection == slider.direction,
              state.lastValue == slider.value else {
            throw AutomationError.invalidArgument("The animation continuation does not match the slider's current identity, mode, direction or value; start a new run")
        }
        guard [state.minimum, state.maximum, state.fraction, state.lastValue].allSatisfy(\.isFinite),
              state.minimum < state.maximum, (state.maximum - state.minimum).isFinite,
              (0...1).contains(state.fraction), !state.completed || state.mode == .once,
              state.mode == .pingPong || state.direction == state.initialDirection else {
            throw AutomationError.invalidArgument("Invalid animation continuation")
        }
        if state.completed {
            let endpoint = state.direction == .forward ? 1.0 : 0.0
            guard state.fraction == endpoint, state.minimum == slider.minimum, state.maximum == slider.maximum else {
                throw AutomationError.invalidArgument("A completed one-shot animation must retain its terminal endpoint and bounds; start a new run after changing them")
            }
        }
    }

    private static func quantized(_ position: Double, in slider: ResolvedSlider) -> Double {
        if position <= slider.minimum { return slider.minimum }
        if position >= slider.maximum { return slider.maximum }
        // A quotient such as (x-min)/step can overflow for a valid tiny step.
        // Remainder-based rounding keeps both the original interval and endpoints.
        let remainder = (position - slider.minimum).truncatingRemainder(dividingBy: slider.step)
        let rounded: Double
        if remainder < slider.step / 2 { rounded = position - remainder }
        else { rounded = position + (slider.step - remainder) }
        return min(slider.maximum, max(slider.minimum, rounded))
    }
}
