import Foundation
import XCTest
@testable import AxiomNumerics

final class AdaptiveODETests: XCTestCase {
    func testExponentialMatchesAnalyticSolutionAndReportsRejectedTrials() throws {
        let accurate = try AdaptiveODE.solveScalar(from: 0, to: 2, initialValue: 1,
            options: .init(absoluteTolerance: 1e-12, relativeTolerance: 1e-10, initialStep: 2)) { _, y in y }
        let loose = try AdaptiveODE.solveScalar(from: 0, to: 2, initialValue: 1,
            options: .init(absoluteTolerance: 1e-6, relativeTolerance: 1e-4, initialStep: 2)) { _, y in y }
        XCTAssertTrue(accurate.success)
        XCTAssertEqual(accurate.stopReason, .reachedEnd)
        XCTAssertEqual(accurate.finalTime, 2)
        XCTAssertEqual(accurate.finalState[0], exp(2), accuracy: 3e-8)
        XCTAssertLessThan(abs(accurate.finalState[0] - exp(2)), abs(loose.finalState[0] - exp(2)) / 10)
        XCTAssertGreaterThan(accurate.rejectedSteps, 0)
        XCTAssertGreaterThan(accurate.acceptedSteps, loose.acceptedSteps)
        XCTAssertEqual(accurate.attemptedSteps, accurate.acceptedSteps + accurate.rejectedSteps)
        XCTAssertEqual(accurate.samples.count, accurate.acceptedSteps + 1)
        XCTAssertEqual(accurate.functionEvaluations, 1 + 6 * accurate.attemptedSteps)
        for step in accurate.steps where step.accepted {
            XCTAssertLessThanOrEqual(try XCTUnwrap(step.errorNorm), 1)
            XCTAssertEqual(step.outputEndTime, step.endTime)
        }
        let decoded = try JSONDecoder().decode(ODEResult.self, from: JSONEncoder().encode(accurate))
        XCTAssertEqual(decoded, accurate)
    }

    func testVectorHarmonicOscillatorPreservesAnalyticPhaseAndEnergy() throws {
        let end = 20 * Double.pi
        let result = try AdaptiveODE.solve(from: 0, to: end, initialState: [1, 0],
            options: .init(absoluteTolerance: 1e-12, relativeTolerance: 1e-10, componentAbsoluteTolerances: [1e-12, 1e-12])) { _, y in [y[1], -y[0]] }
        XCTAssertTrue(result.success)
        XCTAssertEqual(result.finalState[0], 1, accuracy: 2e-8)
        XCTAssertEqual(result.finalState[1], 0, accuracy: 2e-8)
        for sample in result.samples {
            XCTAssertEqual(sample.state.count, 2)
            let energy = sample.state[0] * sample.state[0] + sample.state[1] * sample.state[1]
            XCTAssertEqual(energy, 1, accuracy: 4e-8)
            XCTAssertEqual(sample.state[0], cos(sample.time), accuracy: 2e-8)
            XCTAssertEqual(sample.state[1], -sin(sample.time), accuracy: 2e-8)
        }
    }

    func testBackwardIntegrationAndEventDirectionFollowTraversal() throws {
        let plain = try AdaptiveODE.solveScalar(from: 2, to: 0, initialValue: exp(2),
            options: .init(absoluteTolerance: 1e-12, relativeTolerance: 1e-10)) { _, y in y }
        XCTAssertTrue(plain.success)
        XCTAssertEqual(plain.finalState[0], 1, accuracy: 5e-9)
        XCTAssertTrue(plain.steps.allSatisfy { $0.stepSize < 0 })
        let crossing = ODEEvent(id: "decreasing along traversal", direction: .decreasing, terminal: true) { _, y in y[0] - 2 }
        let ignored = ODEEvent(id: "wrong direction", direction: .increasing, terminal: true) { _, y in y[0] - 2 }
        let stopped = try AdaptiveODE.solveScalar(from: 2, to: 0, initialValue: exp(2),
            options: .init(absoluteTolerance: 1e-12, relativeTolerance: 1e-10), events: [crossing, ignored]) { _, y in y }
        XCTAssertTrue(stopped.success)
        XCTAssertEqual(stopped.stopReason, .terminalEvent)
        XCTAssertEqual(stopped.finalTime, log(2), accuracy: 3e-9)
        XCTAssertEqual(stopped.events.map(\.id), ["decreasing along traversal"])
        XCTAssertEqual(stopped.events.first?.crossingDirection, .decreasing)
    }

    func testTerminalProjectileEventIgnoresInitialZeroInOppositeDirection() throws {
        let impact = ODEEvent(id: "ground", direction: .decreasing, terminal: true) { _, y in y[0] }
        let options = ODEOptions(absoluteTolerance: 1e-11, relativeTolerance: 1e-10, initialStep: 0.1, maximumStep: 0.4)
        let result = try AdaptiveODE.solve(from: 0, to: 5, initialState: [0, 10], options: options, events: [impact]) { _, y in [y[1], -9.8] }
        XCTAssertTrue(result.success)
        XCTAssertEqual(result.stopReason, .terminalEvent)
        XCTAssertEqual(result.finalTime, 20 / 9.8, accuracy: 3e-10)
        XCTAssertEqual(result.finalState[0], 0, accuracy: 1e-10)
        XCTAssertEqual(result.finalState[1], -10, accuracy: 3e-9)
        let event = try XCTUnwrap(result.events.first)
        XCTAssertFalse(event.atInitialPoint)
        XCTAssertLessThanOrEqual(abs(event.value), options.eventValueTolerance)
        XCTAssertLessThanOrEqual(event.timeBracket[0], event.time)
        XCTAssertGreaterThanOrEqual(event.timeBracket[1], event.time)
        XCTAssertLessThanOrEqual(event.timeBracket[1] - event.timeBracket[0], options.eventTimeTolerance)
        let lastStep = try XCTUnwrap(result.steps.last)
        XCTAssertEqual(lastStep.outputEndTime, result.finalTime)
        XCTAssertGreaterThanOrEqual(lastStep.endTime, result.finalTime)
    }

    func testQuarticDenseEventStateAgreesWithExponentialNotLinearInterpolation() throws {
        let event = ODEEvent(id: "double", direction: .increasing, terminal: true) { _, y in y[0] - 2 }
        let result = try AdaptiveODE.solveScalar(from: 0, to: 2, initialValue: 1,
            options: .init(absoluteTolerance: 1e-12, relativeTolerance: 1e-10, initialStep: 0.3, maximumStep: 0.4), events: [event]) { _, y in y }
        XCTAssertEqual(result.stopReason, .terminalEvent)
        XCTAssertEqual(result.finalTime, log(2), accuracy: 3e-9)
        XCTAssertEqual(result.finalState[0], 2, accuracy: 1e-10)
        XCTAssertEqual(result.finalState[0], exp(result.finalTime), accuracy: 5e-9)
        XCTAssertGreaterThan(try XCTUnwrap(result.events.first).iterations, 0)
    }

    func testNonterminalEventsContinueAndInitialRootsAreNotDuplicated() throws {
        let zeros = ODEEvent(id: "sine") { time, _ in sin(time) }
        let result = try AdaptiveODE.solveScalar(from: 0, to: 7, initialValue: 0,
            options: .init(maximumStep: 0.2), events: [zeros]) { _, _ in 1 }
        XCTAssertEqual(result.stopReason, .reachedEnd)
        XCTAssertEqual(result.events.count, 3)
        guard result.events.count == 3 else { return }
        XCTAssertEqual(result.events[0].time, 0)
        XCTAssertTrue(result.events[0].atInitialPoint)
        XCTAssertEqual(result.events[1].time, Double.pi, accuracy: 1e-9)
        XCTAssertEqual(result.events[2].time, 2 * Double.pi, accuracy: 1e-9)
        XCTAssertEqual(result.finalState[0], 7, accuracy: 1e-12)
    }

    func testStepLimitAndSingularityReturnHonestFinitePartialResults() throws {
        let limited = try AdaptiveODE.solveScalar(from: 0, to: 1, initialValue: 0,
            options: .init(initialStep: 0.1, maximumStep: 0.1, maximumSteps: 2)) { _, _ in 1 }
        XCTAssertFalse(limited.success)
        XCTAssertEqual(limited.stopReason, .maximumSteps)
        XCTAssertEqual(limited.attemptedSteps, 2)
        XCTAssertEqual(limited.finalTime, 0.2, accuracy: 1e-14)
        XCTAssertLessThan(limited.finalTime, limited.requestedEndTime)
        let singular = try AdaptiveODE.solveScalar(from: 0, to: 2, initialValue: 1,
            options: .init(minimumStep: 1e-12, maximumSteps: 10_000)) { _, y in y * y }
        // y=1/(1-t) ceases to exist at t=1; a step cap is not convergence.
        XCTAssertFalse(singular.success)
        XCTAssertEqual(singular.stopReason, .stepSizeUnderflow)
        XCTAssertLessThan(singular.finalTime, 1.01)
        XCTAssertTrue(singular.finalState.allSatisfy(\.isFinite))
        XCTAssertNoThrow(try JSONEncoder().encode(singular))
        let undefined = try AdaptiveODE.solveScalar(from: 0, to: 1, initialValue: 1) { _, _ in .infinity }
        XCTAssertFalse(undefined.success)
        XCTAssertEqual(undefined.stopReason, .nonFiniteDerivative)
        XCTAssertEqual(undefined.attemptedSteps, 0)
        XCTAssertEqual(undefined.functionEvaluations, 1)
    }

    func testDiscontinuousEventSignJumpIsNotFalselyReportedAsAZero() throws {
        let jump = ODEEvent(id: "jump", terminal: true) { time, _ in time < 0.5 ? -1 : 1 }
        let result = try AdaptiveODE.solveScalar(from: 0, to: 1, initialValue: 0,
            options: .init(initialStep: 1, maximumStep: 1), events: [jump]) { _, _ in 0 }
        XCTAssertFalse(result.success)
        XCTAssertEqual(result.stopReason, .eventLocationFailed)
        XCTAssertTrue(result.events.isEmpty)
        XCTAssertEqual(result.finalTime, 0)
        XCTAssertTrue(result.message.contains("residual="))
    }

    func testComponentTolerancesSupportStatesWithDifferentPhysicalScales() throws {
        let result = try AdaptiveODE.solve(from: 0, to: 1, initialState: [1e20, 1e-12],
            options: .init(relativeTolerance: 1e-10, componentAbsoluteTolerances: [1e8, 1e-23])) { _, y in [y[0], -y[1]] }
        XCTAssertTrue(result.success)
        XCTAssertEqual(result.finalState[0] / 1e20, exp(1), accuracy: 5e-9)
        XCTAssertEqual(result.finalState[1], 1e-12 / exp(1), accuracy: 5e-21)
        let largeInterval = try AdaptiveODE.solveScalar(from: 0, to: 1e308, initialValue: 0,
            options: .init(initialStep: 1e308)) { _, _ in 1e-308 }
        XCTAssertTrue(largeInterval.success)
        XCTAssertEqual(largeInterval.finalState[0], 1, accuracy: 1e-14)
    }

    func testInvalidDimensionsOptionsAndZeroLengthInterval() throws {
        XCTAssertThrowsError(try AdaptiveODE.solve(from: 0, to: 1, initialState: [1, 2]) { _, _ in [1] }) { error in
            guard case NumericsError.dimensionMismatch = error else { return XCTFail("Unexpected error: \(error)") }
        }
        XCTAssertThrowsError(try AdaptiveODE.solveScalar(from: 0, to: 1, initialValue: .nan) { _, y in y })
        XCTAssertThrowsError(try AdaptiveODE.solveScalar(from: 0, to: 1, initialValue: 1, options: .init(maximumStep: 0)) { _, y in y })
        XCTAssertThrowsError(try AdaptiveODE.solveScalar(from: 0, to: 1, initialValue: 1, options: .init(componentAbsoluteTolerances: [1e-10, 1e-10])) { _, y in y })
        let same = try AdaptiveODE.solveScalar(from: 3, to: 3, initialValue: 7) { _, _ in throw NumericsError.invalidArgument("The derivative must not be called") }
        XCTAssertTrue(same.success)
        XCTAssertEqual(same.finalState, [7])
        XCTAssertEqual(same.functionEvaluations, 0)
        XCTAssertEqual(same.samples.count, 1)
    }
}

@MainActor final class AdaptiveODECancellationTests: XCTestCase {
    func testCancellationDuringAnActualAdaptiveSolvePropagates() async throws {
        let operation = Task.detached { () throws -> Bool in
            do {
                _ = try AdaptiveODE.solveScalar(from: 0, to: 20, initialValue: 1, options: .init(maximumStep: 0.01)) { time, y in
                    if time > 0.25 { withUnsafeCurrentTask { $0?.cancel() } }
                    return y
                }
                return false
            } catch is CancellationError { return true }
        }
        let cancelled = try await operation.value
        XCTAssertTrue(cancelled)
    }

    func testCallbackCancellationIsNotReturnedAsNumericalFailure() {
        XCTAssertThrowsError(try AdaptiveODE.solveScalar(from: 0, to: 1, initialValue: 1) { _, _ in throw CancellationError() }) { error in
            XCTAssertTrue(error is CancellationError)
        }
        let event = ODEEvent(id: "cancel") { _, _ in throw CancellationError() }
        XCTAssertThrowsError(try AdaptiveODE.solveScalar(from: 0, to: 1, initialValue: 1, events: [event]) { _, y in y }) { error in
            XCTAssertTrue(error is CancellationError)
        }
    }
}
