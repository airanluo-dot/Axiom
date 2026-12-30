import Foundation

public typealias ODERightHandSide = @Sendable (Double, [Double]) throws -> [Double]
public typealias ODEEventFunction = @Sendable (Double, [Double]) throws -> Double

/// Tolerances control an embedded local error estimate, not a rigorous global
/// error bound. `maximumSteps` limits all attempted steps, including rejections.
public struct ODEOptions: Codable, Sendable, Equatable {
    public var absoluteTolerance: Double
    public var relativeTolerance: Double
    public var componentAbsoluteTolerances: [Double]?
    public var initialStep: Double?
    public var minimumStep: Double
    public var maximumStep: Double?
    public var maximumSteps: Int
    public var eventTimeTolerance: Double
    public var eventValueTolerance: Double
    public var maximumEventIterations: Int

    public init(absoluteTolerance: Double = 1e-10, relativeTolerance: Double = 1e-8,
                componentAbsoluteTolerances: [Double]? = nil, initialStep: Double? = nil,
                minimumStep: Double = 0, maximumStep: Double? = nil, maximumSteps: Int = 100_000,
                eventTimeTolerance: Double = 1e-10, eventValueTolerance: Double = 1e-10,
                maximumEventIterations: Int = 100) {
        self.absoluteTolerance = absoluteTolerance; self.relativeTolerance = relativeTolerance
        self.componentAbsoluteTolerances = componentAbsoluteTolerances; self.initialStep = initialStep
        self.minimumStep = minimumStep; self.maximumStep = maximumStep; self.maximumSteps = maximumSteps
        self.eventTimeTolerance = eventTimeTolerance; self.eventValueTolerance = eventValueTolerance
        self.maximumEventIterations = maximumEventIterations
    }

    func absoluteTolerances(dimension: Int) throws -> [Double] {
        guard absoluteTolerance.isFinite, absoluteTolerance > 0,
              relativeTolerance.isFinite, relativeTolerance >= 0, relativeTolerance < 1,
              minimumStep.isFinite, minimumStep >= 0,
              (1...1_000_000).contains(maximumSteps),
              eventTimeTolerance.isFinite, eventTimeTolerance > 0,
              eventValueTolerance.isFinite, eventValueTolerance > 0,
              (1...1_000).contains(maximumEventIterations) else {
            throw NumericsError.invalidArgument("ODE requires finite positive absolute/event tolerances, 0 <= relativeTolerance < 1, a nonnegative minimumStep, and positive step/iteration limits (at most 1000000/1000).")
        }
        if let initialStep, !initialStep.isFinite || initialStep <= 0 {
            throw NumericsError.invalidArgument("ODE initialStep must be finite and positive.")
        }
        if let maximumStep, !maximumStep.isFinite || maximumStep <= 0 || maximumStep < minimumStep {
            throw NumericsError.invalidArgument("ODE maximumStep must be finite, positive and no smaller than minimumStep.")
        }
        if let values = componentAbsoluteTolerances {
            guard values.count == dimension, values.allSatisfy({ $0.isFinite && $0 > 0 }) else {
                throw NumericsError.dimensionMismatch("Provide one finite positive absolute tolerance per state component.")
            }
            return values
        }
        return Array(repeating: absoluteTolerance, count: dimension)
    }
}

/// Direction describes the change in g along the requested integration
/// traversal. Backward integration therefore reverses chronological crossings.
public enum ODEEventDirection: String, Codable, Sendable { case any, increasing, decreasing }

public struct ODEEvent: Sendable {
    public let id: String
    public let direction: ODEEventDirection
    public let terminal: Bool
    public let function: ODEEventFunction
    public init(id: String, direction: ODEEventDirection = .any, terminal: Bool = false,
                function: @escaping ODEEventFunction) {
        self.id = id; self.direction = direction; self.terminal = terminal; self.function = function
    }
}

public struct ODESample: Codable, Sendable, Equatable {
    public let time: Double
    public let state: [Double]
}

public struct ODEStep: Codable, Sendable, Equatable {
    public let startTime: Double
    /// The endpoint attempted by the Runge–Kutta formula, before event stopping.
    public let endTime: Double
    public let stepSize: Double
    /// True only when this trial is committed to the returned solution.
    public let accepted: Bool
    /// May be earlier than endTime for a terminal event; nil for rejected trials.
    public let outputEndTime: Double?
    /// Infinity norm of component errors divided by atol + rtol * max(|y0|,|y1|).
    /// Nil means a finite estimate could not be computed, never a zero error.
    public let errorNorm: Double?
    public let estimatedAbsoluteError: [Double]?
    public let message: String?
}

public struct ODEEventOccurrence: Codable, Sendable, Equatable {
    public let id: String
    public let index: Int
    public let time: Double
    public let state: [Double]
    public let value: Double
    /// Ordered time bracket for the zero of the numerical interpolant.
    public let timeBracket: [Double]
    public let iterations: Int
    public let crossingDirection: ODEEventDirection
    public let terminal: Bool
    public let atInitialPoint: Bool
}

public enum ODEStopReason: String, Codable, Sendable {
    case reachedEnd, terminalEvent, maximumSteps, stepSizeUnderflow
    case nonFiniteDerivative, nonFiniteState, derivativeFailure, eventFailure, eventLocationFailed
}

public struct ODEResult: Codable, Sendable, Equatable {
    public let method: String
    public let initialTime: Double
    public let requestedEndTime: Double
    public let finalTime: Double
    public let finalState: [Double]
    /// Initial state and committed endpoints, including a terminal-event point.
    public let samples: [ODESample]
    public let steps: [ODEStep]
    public let events: [ODEEventOccurrence]
    public let attemptedSteps: Int
    public let acceptedSteps: Int
    public let rejectedSteps: Int
    public let functionEvaluations: Int
    public let eventEvaluations: Int
    public let stopReason: ODEStopReason
    public let success: Bool
    public let message: String
    public let diagnostics: [String]
}
