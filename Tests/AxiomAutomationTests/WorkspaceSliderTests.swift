import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class WorkspaceSliderTests: XCTestCase {
    private func document(value: Double = 2, minimum: Double = 0, maximum: Double = 10,
                          step: Double = 0.25, period: Double = 4,
                          mode: SliderAnimationMode = .loop,
                          direction: SliderAnimationDirection = .forward) -> WorkspaceDocument {
        let slider = SliderConfiguration(minimum: minimum, maximum: maximum, step: step,
            value: value, period: period, animationMode: mode, animationDirection: direction)
        return WorkspaceDocument(blocks: [MathBlock(kind: .slider, slider: slider)], variables: ["a": value])
    }

    func testDynamicBoundsUseFunctionsDefinitionsAngleModeAndRegisteredModules() throws {
        var source = document(value: 1)
        source.settings.angleMode = "degrees"
        source.variables["b"] = 100
        source.blocks += [MathBlock(source: "b=3"), MathBlock(source: "f(t)=2*t+sin(30)")]
        source.blocks[0].slider?.minimumExpression = "-f(b)"
        source.blocks[0].slider?.maximumExpression = "f(b)"
        source.blocks[0].slider?.stepExpression = "cos(60)/10"
        let resolved = try WorkspaceSliders.resolve(blockID: source.blocks[0].id, in: source)
        XCTAssertEqual(resolved.minimum, -6.5, accuracy: 1e-12)
        XCTAssertEqual(resolved.maximum, 6.5, accuracy: 1e-12)
        XCTAssertEqual(resolved.step, 0.05, accuracy: 1e-15)
        source.blocks[0].slider?.maximumExpression = "sliderScale(b)"
        let withModule = try WorkspaceSliders.resolve(blockID: source.blocks[0].id, in: source,
                                                     mathModules: [SliderScaleModule()])
        XCTAssertEqual(withModule.maximum, 12)
        let edited = try WorkspaceEvaluator.replacingVariable("b", value: 4, in: source, mathModules: [SliderScaleModule()])
        let changed = try WorkspaceSliders.resolve(blockID: source.blocks[0].id, in: edited, mathModules: [SliderScaleModule()])
        XCTAssertEqual(changed.maximum, 16)
        XCTAssertTrue(edited.blocks[1].source.hasPrefix("b="))
    }

    func testLoopReverseAndManyPeriodsMatchAnalyticalPositions() throws {
        let forward = document()
        let result = try WorkspaceSliders.advance(blockID: forward.blocks[0].id, in: forward, elapsedSeconds: 4_000_000.5)
        // Width 10 / 4 s, starting at 2: 0.5 s adds exactly 1.25.
        XCTAssertEqual(result.slider.value, 3.25)
        let reverse = document(direction: .reverse)
        let backward = try WorkspaceSliders.advance(blockID: reverse.blocks[0].id, in: reverse, elapsedSeconds: 4_000_000.5)
        XCTAssertEqual(backward.slider.value, 0.75)
        let endpoint = document(value: 10)
        let zero = try WorkspaceSliders.advance(blockID: endpoint.blocks[0].id, in: endpoint, elapsedSeconds: 0)
        XCTAssertEqual(zero.document, endpoint)
        XCTAssertEqual(zero.slider.value, 10)
        let wrapped = try WorkspaceSliders.advance(blockID: endpoint.blocks[0].id, in: endpoint, elapsedSeconds: 4)
        XCTAssertEqual(wrapped.slider.value, 0)
    }

    func testPingPongReflectsAcrossMultipleEndpointsAndPreservesCurrentDirection() throws {
        let source = document(value: 8, period: 10, mode: .pingPong)
        let bounced = try WorkspaceSliders.advance(blockID: source.blocks[0].id, in: source, elapsedSeconds: 20_000_005)
        XCTAssertEqual(bounced.slider.value, 7)
        XCTAssertEqual(bounced.state.direction, .reverse)
        let resumed = try WorkspaceSliders.advance(blockID: source.blocks[0].id, in: bounced.document,
            elapsedSeconds: 25, state: bounced.state)
        XCTAssertEqual(resumed.slider.value, 2)
        XCTAssertEqual(resumed.state.direction, .reverse)
        let reverse = document(value: 2, period: 10, mode: .pingPong, direction: .reverse)
        let reflected = try WorkspaceSliders.advance(blockID: reverse.blocks[0].id, in: reverse, elapsedSeconds: 5)
        XCTAssertEqual(reflected.slider.value, 3)
        XCTAssertEqual(reflected.state.direction, .forward)
        let top = try WorkspaceSliders.advance(blockID: source.blocks[0].id, in: source, elapsedSeconds: 2)
        XCTAssertEqual(top.slider.value, 10)
        XCTAssertEqual(top.state.direction, .reverse)
        let bottom = try WorkspaceSliders.advance(blockID: source.blocks[0].id, in: top.document, elapsedSeconds: 10, state: top.state)
        XCTAssertEqual(bottom.slider.value, 0)
        XCTAssertEqual(bottom.state.direction, .forward)
    }

    func testOnceStopsAtTrueEndpointEvenWhenStepDoesNotDivideRange() throws {
        let source = document(value: 2, step: 3, mode: .once)
        let result = try WorkspaceSliders.advance(blockID: source.blocks[0].id, in: source, elapsedSeconds: 1_000_000)
        XCTAssertEqual(result.slider.value, 10)
        XCTAssertTrue(result.completed)
        let after = try WorkspaceSliders.advance(blockID: source.blocks[0].id, in: result.document,
            elapsedSeconds: 1_000_000, state: result.state)
        XCTAssertEqual(after.document, result.document)
        XCTAssertEqual(after.state, result.state)
        let reverse = document(value: 2, mode: .once, direction: .reverse)
        let endpoint = try WorkspaceSliders.advance(blockID: reverse.blocks[0].id, in: reverse, elapsedSeconds: 1)
        XCTAssertEqual(endpoint.slider.value, 0)
        XCTAssertTrue(endpoint.completed)
    }

    func testSubstepFramesAndPauseKeepUnsampledProgressRatherThanRestartAtVisibleValue() throws {
        var source = document(value: 0, maximum: 1, step: 0.5, period: 1, mode: .once)
        var state: SliderAnimationState?
        let id = source.blocks[0].id
        for index in 1...16 {
            let next = try WorkspaceSliders.advance(blockID: id, in: source, elapsedSeconds: 1.0 / 16, state: state)
            source = next.document; state = next.state
            XCTAssertEqual(next.state.fraction, Double(index) / 16)
            if index == 2 {
                XCTAssertEqual(next.slider.value, 0)
                let paused = try WorkspaceSliders.advance(blockID: id, in: source, elapsedSeconds: 0, state: state)
                XCTAssertEqual(paused.state, state)
                XCTAssertEqual(paused.document, source)
            }
        }
        XCTAssertEqual(source.variables["a"], 1)
        XCTAssertTrue(try XCTUnwrap(state).completed)
    }

    func testLargeCoordinateOffsetAccumulatesFractionBeforeBinary64Projection() throws {
        var source = document(value: 1e16, minimum: 1e16, maximum: 1e16 + 4, step: 1, period: 4, mode: .once)
        let id = source.blocks[0].id
        var state: SliderAnimationState?
        for _ in 0..<3 {
            let next = try WorkspaceSliders.advance(blockID: id, in: source, elapsedSeconds: 0.5, state: state)
            source = next.document; state = next.state
        }
        XCTAssertEqual(try XCTUnwrap(state).fraction, 0.375)
        XCTAssertEqual(source.variables["a"], 1e16 + 2)
    }

    func testDynamicBoundsRebaseTheUnsappedPositionAndRejectInvalidRanges() throws {
        var source = document(value: 2)
        source.variables["b"] = 10
        source.blocks[0].slider?.maximumExpression = "b"
        let first = try WorkspaceSliders.advance(blockID: source.blocks[0].id, in: source, elapsedSeconds: 0.5)
        var expanded = first.document; expanded.variables["b"] = 20
        let next = try WorkspaceSliders.advance(blockID: source.blocks[0].id, in: expanded,
            elapsedSeconds: 0.5, state: first.state)
        // Old true position 3.25 plus 20/4 * 0.5 = 5.75.
        XCTAssertEqual(next.slider.value, 5.75)
        for expression in ["0", "-1", "sqrt(-1)", "[1,2]", "missingBound"] {
            var invalid = source; invalid.blocks[0].slider?.maximumExpression = expression
            XCTAssertThrowsError(try WorkspaceSliders.resolve(blockID: source.blocks[0].id, in: invalid), expression)
        }
        for expression in ["0", "-1", "[1]", "1/0"] {
            var invalid = source; invalid.blocks[0].slider?.stepExpression = expression
            XCTAssertThrowsError(try WorkspaceSliders.resolve(blockID: source.blocks[0].id, in: invalid), expression)
        }
        XCTAssertThrowsError(try WorkspaceSliders.advance(blockID: source.blocks[0].id, in: source, elapsedSeconds: -1))
        XCTAssertThrowsError(try WorkspaceSliders.advance(blockID: source.blocks[0].id, in: source, elapsedSeconds: .infinity))

        // Display rounding alone cannot hide a newly excluded true position.
        var feedback = document(value: 0, maximum: 2, step: 1, period: 2, mode: .once)
        feedback.blocks[0].slider?.minimumExpression = "a"
        XCTAssertThrowsError(try WorkspaceSliders.advance(blockID: feedback.blocks[0].id, in: feedback, elapsedSeconds: 0.75))
        XCTAssertEqual(feedback.variables["a"], 0)

        var movingEndpoint = document(value: 0, maximum: 2, step: 0.25, period: 2, mode: .once)
        movingEndpoint.blocks[0].slider?.maximumExpression = "a+2"
        let moving = try WorkspaceSliders.advance(blockID: movingEndpoint.blocks[0].id, in: movingEndpoint, elapsedSeconds: 2)
        XCTAssertEqual(moving.slider.value, 2)
        XCTAssertEqual(moving.slider.maximum, 4)
        XCTAssertFalse(moving.completed)
        XCTAssertEqual(moving.state.fraction, 0.5)
    }

    func testAtomicActionsCheckFinalDynamicBoundsIndependentlyOfAssignmentOrder() throws {
        var source = document(value: 1)
        source.variables["b"] = 2
        source.blocks[0].slider?.maximumExpression = "b"
        for action in ["a->4,b->5", "b->5,a->4"] {
            let changed = try WorkspaceEvaluator.performAction(action, in: source)
            XCTAssertEqual(changed.variables["a"], 4)
            XCTAssertEqual(changed.variables["b"], 5)
            XCTAssertEqual(changed.blocks[0].slider?.value, 4)
        }
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("a->4,b->3", in: source))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("b->0", in: source))
        XCTAssertEqual(source.variables, ["a": 1, "b": 2])
        XCTAssertNil(source.actionState)
    }

    func testExpressionResourceLimitsAndCancellationDoNotBecomeInvalidBounds() async throws {
        var source = document()
        source.blocks[0].slider?.maximumExpression = "sliderBudget(1)"
        XCTAssertThrowsError(try WorkspaceSliders.resolve(blockID: source.blocks[0].id, in: source, mathModules: [SliderBudgetModule()])) { error in
            guard let mathError = error as? MathError, case .resourceLimit = mathError else {
                return XCTFail("Expected the original resource limit, got \(error)")
            }
        }
        let input = source
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try WorkspaceSliders.resolve(blockID: input.blocks[0].id, in: input)
        }
        do { _ = try await task.value; XCTFail("Cancelled resolution must stop") }
        catch is CancellationError { }
    }
}

private struct SliderScaleModule: MathFunctionModule {
    let identifier = "test.slider-scale"
    func install(into engine: inout MathEngine) throws {
        engine.registerFunction(name: "sliderScale") { values in .real(4 * (try values[0].requireReal())) }
    }
}

private struct SliderBudgetModule: MathFunctionModule {
    let identifier = "test.slider-budget"
    func install(into engine: inout MathEngine) throws {
        engine.registerFunction(name: "sliderBudget") { _ in throw MathError.resourceLimit("Bound evaluation budget exhausted") }
    }
}
