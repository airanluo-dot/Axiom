import Foundation

/// Explicit Dormand–Prince 5(4), with Shampine's quartic continuous extension.
/// References: Dormand & Prince, J. Comput. Appl. Math. 6 (1980), 19–26;
/// Shampine, Mathematics of Computation 46 (1986), 135–150.
/// Coefficients checked against the primary SciPy implementation and manual:
/// https://github.com/scipy/scipy/blob/main/scipy/integrate/_ivp/rk.py
/// https://docs.scipy.org/doc/scipy/reference/generated/scipy.integrate.RK45.html
/// This implementation uses a weighted infinity norm, rather than an RMS norm.
public enum AdaptiveODE {
    public static func solve(from initialTime: Double, to endTime: Double, initialState: [Double],
                             options: ODEOptions = .init(), events: [ODEEvent] = [],
                             derivative: @escaping ODERightHandSide) throws -> ODEResult {
        try Task.checkCancellation()
        guard initialTime.isFinite, endTime.isFinite, (endTime - initialTime).isFinite,
              !initialState.isEmpty, initialState.allSatisfy(\.isFinite) else {
            throw NumericsError.invalidArgument("ODE requires finite times, a representable interval, and a nonempty finite initial state.")
        }
        guard events.allSatisfy({ !$0.id.isEmpty }), Set(events.map(\.id)).count == events.count else {
            throw NumericsError.invalidArgument("ODE event identifiers must be nonempty and unique.")
        }
        let tolerances = try options.absoluteTolerances(dimension: initialState.count)
        let solver = ODEIntegrator(initialTime: initialTime, endTime: endTime, state: initialState,
                                   options: options, absoluteTolerances: tolerances, events: events, derivative: derivative)
        return try solver.run()
    }

    /// Scalar convenience; event functions still receive a one-element state.
    public static func solveScalar(from initialTime: Double, to endTime: Double, initialValue: Double,
                                   options: ODEOptions = .init(), events: [ODEEvent] = [],
                                   derivative: @escaping @Sendable (Double, Double) throws -> Double) throws -> ODEResult {
        try solve(from: initialTime, to: endTime, initialState: [initialValue], options: options, events: events) { time, state in
            [try derivative(time, state[0])]
        }
    }
}

private struct ODEEvaluationFailure: Error {
    let reason: ODEStopReason
    let message: String
}

private final class ODEIntegrator {
    let initialTime: Double, endTime: Double, direction: Double
    let options: ODEOptions, absoluteTolerances: [Double]
    let events: [ODEEvent], derivative: ODERightHandSide
    var time: Double, state: [Double]
    var samples: [ODESample], steps: [ODEStep] = [], occurrences: [ODEEventOccurrence] = []
    var functionEvaluations = 0, eventEvaluations = 0, acceptedSteps = 0
    var lastEventTimes: [Double?]
    var diagnostics = ["Embedded estimates control local truncation error; they are not rigorous global error bounds.",
                       "Dormand–Prince is explicit and does not automatically detect or solve stiffness."]

    init(initialTime: Double, endTime: Double, state: [Double], options: ODEOptions,
         absoluteTolerances: [Double], events: [ODEEvent], derivative: @escaping ODERightHandSide) {
        self.initialTime = initialTime; self.endTime = endTime
        direction = endTime >= initialTime ? 1 : -1
        time = initialTime; self.state = state; self.options = options
        self.absoluteTolerances = absoluteTolerances; self.events = events; self.derivative = derivative
        samples = [ODESample(time: initialTime, state: state)]
        lastEventTimes = Array(repeating: nil, count: events.count)
        if !events.isEmpty {
            diagnostics.append("Events require continuous functions and are bracketed by accepted-step endpoints. Tangencies or multiple crossings inside one step may be missed; restrict maximumStep when resolving closely spaced events.")
        }
    }

    func run() throws -> ODEResult {
        var eventValues: [Double] = []
        do {
            for index in events.indices {
                let value = try evaluateEvent(index, at: time, state: state)
                eventValues.append(value)
                if value == 0 && events[index].direction == .any {
                    occurrences.append(occurrence(index: index, time: time, state: state, value: value,
                                                  bracket: [time, time], iterations: 0, crossing: .any))
                    lastEventTimes[index] = time
                }
            }
        } catch let failure as ODEEvaluationFailure { return finish(failure.reason, failure.message) }
        if occurrences.contains(where: \.terminal) { return finish(.terminalEvent, "A terminal event is zero at the initial point.") }
        if time == endTime { return finish(.reachedEnd, "The initial and requested final times coincide; no integration step was needed.") }

        var firstDerivative: [Double]
        do { firstDerivative = try evaluateDerivative(at: time, state: state) }
        catch let failure as ODEEvaluationFailure { return finish(failure.reason, failure.message) }
        let maximumStep = min(options.maximumStep ?? abs(endTime - initialTime), abs(endTime - initialTime))
        let suggestedStep: Double
        if let initialStep = options.initialStep { suggestedStep = initialStep }
        else { suggestedStep = try initialStep(derivative: firstDerivative) }
        var magnitude = min(maximumStep, suggestedStep)
        magnitude = max(options.minimumStep, magnitude)
        var previousRejected = false
        var lastFailure: String?

        while time != endTime {
            try Task.checkCancellation()
            if steps.count >= options.maximumSteps {
                let detail = lastFailure.map { " Last rejected trial: " + $0 } ?? ""
                return finish(.maximumSteps, "The limit of \(options.maximumSteps) attempted steps was reached before the requested endpoint.\(detail)")
            }
            let remaining = abs(endTime - time)
            let floor = max(options.minimumStep, floatingStepFloor(at: time))
            magnitude = min(magnitude, min(maximumStep, remaining))
            // The last clipped step may be shorter than minimumStep, but must
            // still advance the independent variable to a distinct number.
            if magnitude < floor && magnitude < remaining {
                let detail = lastFailure.map { " Last rejected trial: " + $0 } ?? ""
                return finish(.stepSizeUnderflow, "The required step is below minimumStep or floating-point time resolution. A singularity, stiffness or unattainable accuracy may be responsible.\(detail)")
            }
            let nextTime = magnitude >= remaining ? endTime : time + direction * magnitude
            let h = nextTime - time
            guard h.isFinite, h != 0, nextTime != time else {
                return finish(.stepSizeUnderflow, "No representable time advance remains at this step size.")
            }
            let trial: Trial
            do { trial = try attempt(to: nextTime, h: h, firstDerivative: firstDerivative) }
            catch let failure as ODEEvaluationFailure {
                steps.append(ODEStep(startTime: time, endTime: nextTime, stepSize: h, accepted: false,
                                     outputEndTime: nil, errorNorm: nil, estimatedAbsoluteError: nil, message: failure.message))
                magnitude = abs(h) * 0.2; previousRejected = true; lastFailure = failure.message
                continue
            }
            if trial.errorNorm > 1 || !trial.errorNorm.isFinite {
                let finiteNorm = trial.errorNorm.isFinite ? trial.errorNorm : nil
                let explanation = finiteNorm == nil ? "The normalized error is outside binary64 range." : "The embedded error exceeds the requested tolerance."
                steps.append(ODEStep(startTime: time, endTime: nextTime, stepSize: h, accepted: false,
                                     outputEndTime: nil, errorNorm: finiteNorm, estimatedAbsoluteError: trial.absoluteError, message: explanation))
                magnitude = abs(h) * factor(for: trial.errorNorm); previousRejected = true; lastFailure = explanation
                continue
            }

            var nextEventValues: [Double] = []
            var found: [ODEEventOccurrence] = []
            do {
                if !events.isEmpty {
                    let dense = try DenseStep(startTime: time, endTime: nextTime, initialState: state, finalState: trial.state, stages: trial.stages)
                    for index in events.indices {
                        let value = try evaluateEvent(index, at: nextTime, state: trial.state)
                        nextEventValues.append(value)
                        if eventValues[index] == 0 && value == 0 {
                            let warning = "Event '\(events[index].id)' is zero at both endpoints of an accepted step; it is not an isolated bracketed crossing."
                            if !diagnostics.contains(warning) { diagnostics.append(warning) }
                            continue
                        }
                        guard let crossing = crossing(from: eventValues[index], to: value),
                              events[index].direction == .any || events[index].direction == crossing else { continue }
                        let event = try locate(index: index, initialValue: eventValues[index], finalValue: value, crossing: crossing, dense: dense)
                        if lastEventTimes[index] != event.time { found.append(event) }
                    }
                }
            } catch let failure as ODEEvaluationFailure {
                steps.append(ODEStep(startTime: time, endTime: nextTime, stepSize: h, accepted: false,
                                     outputEndTime: nil, errorNorm: trial.errorNorm, estimatedAbsoluteError: trial.absoluteError, message: failure.message))
                return finish(failure.reason, failure.message)
            }
            found.sort { a, b in a.time == b.time ? a.index < b.index : (direction > 0 ? a.time < b.time : a.time > b.time) }
            let terminal = found.first(where: \.terminal)
            for event in found {
                if let terminal, direction * (event.time - terminal.time) > 0 { break }
                occurrences.append(event); lastEventTimes[event.index] = event.time
            }
            let committedTime = terminal?.time ?? nextTime
            steps.append(ODEStep(startTime: time, endTime: nextTime, stepSize: h, accepted: true,
                                 outputEndTime: committedTime, errorNorm: trial.errorNorm, estimatedAbsoluteError: trial.absoluteError, message: terminal == nil ? nil : "Step truncated at a terminal event using quartic dense output."))
            acceptedSteps += 1
            time = committedTime; state = terminal?.state ?? trial.state
            if samples.last?.time != time { samples.append(ODESample(time: time, state: state)) }
            if let terminal { return finish(.terminalEvent, "Terminal event '\(terminal.id)' stopped integration at t=\(terminal.time).") }
            firstDerivative = trial.stages[6] // First-same-as-last derivative reuse.
            eventValues = nextEventValues
            let growth = previousRejected ? min(1, factor(for: trial.errorNorm)) : factor(for: trial.errorNorm)
            magnitude = min(maximumStep, abs(h) * growth)
            previousRejected = false; lastFailure = nil
        }
        return finish(.reachedEnd, "The requested endpoint was reached with accepted local error estimates.")
    }

    private func finish(_ reason: ODEStopReason, _ message: String) -> ODEResult {
        let rejected = steps.count - acceptedSteps
        var notes = diagnostics
        if rejected >= 20 && rejected > acceptedSteps * 2 {
            notes.append("Many trials were rejected. This is not a stiffness proof; inspect the equation, tolerances and stopping diagnostic.")
        }
        return ODEResult(method: "Dormand–Prince 5(4)", initialTime: initialTime, requestedEndTime: endTime,
                         finalTime: time, finalState: state, samples: samples, steps: steps, events: occurrences,
                         attemptedSteps: steps.count, acceptedSteps: acceptedSteps, rejectedSteps: rejected,
                         functionEvaluations: functionEvaluations, eventEvaluations: eventEvaluations,
                         stopReason: reason, success: reason == .reachedEnd || reason == .terminalEvent,
                         message: message, diagnostics: notes)
    }

    private func evaluateDerivative(at time: Double, state: [Double]) throws -> [Double] {
        try Task.checkCancellation()
        functionEvaluations += 1
        let result: [Double]
        do { result = try derivative(time, state) }
        catch is CancellationError { throw CancellationError() }
        catch { throw ODEEvaluationFailure(reason: .derivativeFailure, message: "Derivative failed at t=\(time): \(error.localizedDescription)") }
        try Task.checkCancellation()
        guard result.count == state.count else { throw NumericsError.dimensionMismatch("ODE derivative must return exactly one entry per state component.") }
        guard result.allSatisfy(\.isFinite) else { throw ODEEvaluationFailure(reason: .nonFiniteDerivative, message: "Derivative is nonfinite at t=\(time).") }
        return result
    }

    private func evaluateEvent(_ index: Int, at time: Double, state: [Double]) throws -> Double {
        try Task.checkCancellation()
        eventEvaluations += 1
        let value: Double
        do { value = try events[index].function(time, state) }
        catch is CancellationError { throw CancellationError() }
        catch { throw ODEEvaluationFailure(reason: .eventFailure, message: "Event '\(events[index].id)' failed at t=\(time): \(error.localizedDescription)") }
        try Task.checkCancellation()
        guard value.isFinite else { throw ODEEvaluationFailure(reason: .eventFailure, message: "Event '\(events[index].id)' is nonfinite at t=\(time).") }
        return value
    }

    private struct Trial { let state: [Double]; let stages: [[Double]]; let absoluteError: [Double]; let errorNorm: Double }
    private func attempt(to nextTime: Double, h: Double, firstDerivative: [Double]) throws -> Trial {
        var stages = [firstDerivative]
        for stage in 1..<6 {
            try Task.checkCancellation()
            let stageState = try combined(state, stages: stages, weights: Tableau.a[stage], step: h)
            let stageTime = stage == 5 ? nextTime : time + h * Tableau.c[stage]
            stages.append(try evaluateDerivative(at: stageTime, state: stageState))
        }
        let candidate = try combined(state, stages: stages, weights: Tableau.b, step: h)
        stages.append(try evaluateDerivative(at: nextTime, state: candidate))
        let signedError = try combined(Array(repeating: 0, count: state.count), stages: stages, weights: Tableau.error, step: h)
        let absoluteError = signedError.map(abs)
        var norm = 0.0
        for index in state.indices {
            if index % 1024 == 0 { try Task.checkCancellation() }
            let reference = max(abs(state[index]), abs(candidate[index]))
            norm = max(norm, scaledMagnitude(absoluteError[index], reference: reference, component: index))
        }
        return Trial(state: candidate, stages: stages, absoluteError: absoluteError, errorNorm: norm)
    }

    /// Scaling the denominator before adding avoids atol + rtol*|y| overflow.
    private func scaledMagnitude(_ value: Double, reference: Double, component: Int) -> Double {
        let a = absoluteTolerances[component], r = options.relativeTolerance * reference, scale = max(a, r)
        return (abs(value) / scale) / (a / scale + r / scale)
    }

    private func initialStep(derivative: [Double]) throws -> Double {
        var stateLog = -Double.infinity, derivativeLog = -Double.infinity
        for index in state.indices {
            if index % 1024 == 0 { try Task.checkCancellation() }
            let a = absoluteTolerances[index], r = options.relativeTolerance * abs(state[index]), scale = max(a, r)
            let logScale = log(scale) + log(a / scale + r / scale)
            if state[index] != 0 { stateLog = max(stateLog, log(abs(state[index])) - logScale) }
            if derivative[index] != 0 { derivativeLog = max(derivativeLog, log(abs(derivative[index])) - logScale) }
        }
        let selected = stateLog < log(1e-5) || derivativeLog < log(1e-5) ? 1e-6 : exp(log(0.01) + stateLog - derivativeLog)
        return max(floatingStepFloor(at: time), min(abs(endTime - time), selected))
    }

    private func floatingStepFloor(at time: Double) -> Double {
        let neighbor = direction > 0 ? time.nextUp : time.nextDown
        return 10 * abs(neighbor - time)
    }
    private func factor(for norm: Double) -> Double {
        if norm == 0 { return 5 }
        if !norm.isFinite { return 0.2 }
        return min(5, max(0.2, 0.9 * pow(norm, -0.2)))
    }
    private func crossing(from first: Double, to last: Double) -> ODEEventDirection? {
        if first <= 0 && last >= 0 && (first < 0 || last > 0) { return .increasing }
        if first >= 0 && last <= 0 && (first > 0 || last < 0) { return .decreasing }
        return nil
    }

    private func occurrence(index: Int, time: Double, state: [Double], value: Double,
                            bracket: [Double], iterations: Int, crossing: ODEEventDirection) -> ODEEventOccurrence {
        ODEEventOccurrence(id: events[index].id, index: index, time: time, state: state, value: value,
                           timeBracket: bracket, iterations: iterations, crossingDirection: crossing,
                           terminal: events[index].terminal, atInitialPoint: time == initialTime)
    }

    private func locate(index: Int, initialValue: Double, finalValue: Double,
                        crossing: ODEEventDirection, dense: DenseStep) throws -> ODEEventOccurrence {
        if initialValue == 0 {
            return occurrence(index: index, time: dense.startTime, state: dense.initialState, value: 0,
                              bracket: [dense.startTime, dense.startTime], iterations: 0, crossing: crossing)
        }
        if finalValue == 0 {
            return occurrence(index: index, time: dense.endTime, state: dense.finalState, value: 0,
                              bracket: [dense.endTime, dense.endTime], iterations: 0, crossing: crossing)
        }
        var first = dense.startTime, last = dense.endTime
        var firstValue = initialValue, lastValue = finalValue
        var firstState = dense.initialState, lastState = dense.finalState
        for iteration in 0...options.maximumEventIterations {
            try Task.checkCancellation()
            let firstIsBetter = abs(firstValue) <= abs(lastValue)
            let bestTime = firstIsBetter ? first : last
            let bestValue = firstIsBetter ? firstValue : lastValue
            let bestState = firstIsBetter ? firstState : lastState
            let midpoint = first + (last - first) / 2
            if abs(last - first) <= options.eventTimeTolerance && abs(bestValue) <= options.eventValueTolerance {
                return occurrence(index: index, time: bestTime, state: bestState, value: bestValue,
                                  bracket: [min(first, last), max(first, last)], iterations: iteration, crossing: crossing)
            }
            if iteration == options.maximumEventIterations || midpoint == first || midpoint == last { break }
            let midpointState = try dense.value(at: midpoint)
            let value = try evaluateEvent(index, at: midpoint, state: midpointState)
            if value == 0 {
                return occurrence(index: index, time: midpoint, state: midpointState, value: value,
                                  bracket: [midpoint, midpoint], iterations: iteration + 1, crossing: crossing)
            }
            if (firstValue < 0 && value > 0) || (firstValue > 0 && value < 0) {
                last = midpoint; lastValue = value; lastState = midpointState
            } else { first = midpoint; firstValue = value; firstState = midpointState }
        }
        let residual = abs(firstValue) <= abs(lastValue) ? firstValue : lastValue
        throw ODEEvaluationFailure(reason: .eventLocationFailed,
                                   message: "Event '\(events[index].id)' could not meet both time and value tolerances before its iteration or floating-point resolution limit; residual=\(residual), bracket width=\(abs(last - first)). Discontinuous event functions are not zero crossings.")
    }
}

/// Apply a Runge–Kutta row without constructing h * sum(k), which can overflow
/// even when each time-scaled derivative is finite. Compensate short sums.
private func combined(_ base: [Double], stages: [[Double]], weights: [Double], step: Double) throws -> [Double] {
    var result = base
    for index in base.indices {
        if index % 1024 == 0 { try Task.checkCancellation() }
        var sum = base[index], correction = 0.0
        for stage in weights.indices where weights[stage] != 0 {
            let derivative = stages[stage][index], weight = weights[stage]
            var increment = (step * derivative) * weight
            if !increment.isFinite || (increment == 0 && step != 0 && derivative != 0) { increment = step * (derivative * weight) }
            let adjusted = increment - correction, next = sum + adjusted
            correction = (next - sum) - adjusted; sum = next
        }
        guard sum.isFinite else { throw ODEEvaluationFailure(reason: .nonFiniteState, message: "A Runge–Kutta trial or error estimate overflowed binary64.") }
        result[index] = sum
    }
    return result
}

private struct DenseStep {
    let startTime: Double, endTime: Double, initialState: [Double], finalState: [Double]
    let coefficients: [[Double]]
    init(startTime: Double, endTime: Double, initialState: [Double], finalState: [Double], stages: [[Double]]) throws {
        self.startTime = startTime; self.endTime = endTime; self.initialState = initialState; self.finalState = finalState
        let zeros = Array(repeating: 0.0, count: initialState.count)
        var coefficients: [[Double]] = []
        for power in 0..<4 {
            let weights = Tableau.dense.map { $0[power] }
            coefficients.append(try combined(zeros, stages: stages, weights: weights, step: endTime - startTime))
        }
        self.coefficients = coefficients
    }
    func value(at time: Double) throws -> [Double] {
        if time == startTime { return initialState }
        if time == endTime { return finalState }
        let fraction = (time - startTime) / (endTime - startTime)
        guard fraction.isFinite, (0...1).contains(fraction) else { throw ODEEvaluationFailure(reason: .eventLocationFailed, message: "Event interpolation left its accepted step.") }
        var state = initialState
        for index in state.indices {
            if index % 1024 == 0 { try Task.checkCancellation() }
            var value = coefficients[3][index]
            for power in stride(from: 2, through: 0, by: -1) { value = value * fraction + coefficients[power][index] }
            state[index] += fraction * value
        }
        guard state.allSatisfy(\.isFinite) else { throw ODEEvaluationFailure(reason: .eventLocationFailed, message: "Event interpolation produced a nonfinite state.") }
        return state
    }
}

private enum Tableau {
    static let c: [Double] = [0, 1.0/5, 3.0/10, 4.0/5, 8.0/9, 1]
    static let a: [[Double]] = [[], [1.0/5], [3.0/40, 9.0/40], [44.0/45, -56.0/15, 32.0/9],
                                [19372.0/6561, -25360.0/2187, 64448.0/6561, -212.0/729],
                                [9017.0/3168, -355.0/33, 46732.0/5247, 49.0/176, -5103.0/18656]]
    static let b: [Double] = [35.0/384, 0, 500.0/1113, 125.0/192, -2187.0/6784, 11.0/84]
    static let error: [Double] = [-71.0/57600, 0, 71.0/16695, -71.0/1920, 17253.0/339200, -22.0/525, 1.0/40]
    static let dense: [[Double]] = [
        [1, -8048581381.0/2820520608, 8663915743.0/2820520608, -12715105075.0/11282082432],
        [0, 0, 0, 0],
        [0, 131558114200.0/32700410799, -68118460800.0/10900136933, 87487479700.0/32700410799],
        [0, -1754552775.0/470086768, 14199869525.0/1410260304, -10690763975.0/1880347072],
        [0, 127303824393.0/49829197408, -318862633887.0/49829197408, 701980252875.0/199316789632],
        [0, -282668133.0/205662961, 2019193451.0/616988883, -1453857185.0/822651844],
        [0, 40617522.0/29380423, -110615467.0/29380423, 69997945.0/29380423]
    ]
}
