import XCTest
import AxiomDocument
@testable import AxiomAutomation

final class SliderOperationTests: XCTestCase {
    private func workspace(value: Double = 0, mode: SliderAnimationMode = .loop,
                           period: Double = 5) -> WorkspaceDocument {
        let slider = SliderConfiguration(minimum: 0, maximum: 10, step: 0.25,
            value: value, period: period, animationMode: mode)
        return WorkspaceDocument(blocks: [MathBlock(kind: .slider, slider: slider)], variables: ["a": value])
    }

    func testAPIAdvanceCarriesTheSameStateAndHonorsDocumentCompareAndSwap() throws {
        let source = workspace(value: 2, mode: .once, period: 4)
        let service = AutomationService()
        let arguments: [String: JSONValue] = ["document": try .from(source),
            "blockID": .string(source.blocks[0].id.uuidString), "elapsedSeconds": .number(2),
            "expectedRevision": .string(source.revision.uuidString)]
        let resolved = try service.execute(.init(operation: "slider.resolve", arguments: arguments)).decode(ResolvedSlider.self)
        XCTAssertEqual(resolved.value, 2)
        let output = try service.execute(.init(operation: "slider.advance", arguments: arguments)).decode(SliderAdvanceResult.self)
        XCTAssertEqual(output.slider.value, 7)
        XCTAssertFalse(output.completed)
        XCTAssertNotEqual(output.document.revision, source.revision)
        XCTAssertEqual(try JSONDecoder().decode(SliderAdvanceResult.self, from: JSONEncoder().encode(output)), output)
        var next = arguments
        next["document"] = try .from(output.document)
        next["state"] = try .from(output.state)
        XCTAssertThrowsError(try service.execute(.init(operation: "slider.advance", arguments: next)))
        next["expectedRevision"] = .string(output.document.revision.uuidString)
        let endpoint = try service.execute(.init(operation: "slider.advance", arguments: next)).decode(SliderAdvanceResult.self)
        XCTAssertEqual(endpoint.slider.value, 10)
        XCTAssertTrue(endpoint.completed)
        var staleState = arguments; staleState["state"] = try .from(output.state)
        XCTAssertThrowsError(try service.execute(.init(operation: "slider.advance", arguments: staleState)))
    }

    func testPathAdvanceSavesDynamicFormulasAndMCPResolvesTheSavedContext() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var source = workspace(period: 10)
        source.variables["b"] = 20
        source.blocks[0].slider?.maximumExpression = "b"
        let store = DocumentStore(), url = directory.appendingPathComponent("slider.axiom")
        let saved = try store.save(source, to: url)
        let service = AutomationService(rootURL: directory)
        let output = try service.execute(.init(operation: "slider.advance", arguments: [
            "path": .string("slider.axiom"), "blockID": .string(saved.blocks[0].id.uuidString),
            "elapsedSeconds": .number(1), "expectedRevision": .string(saved.revision.uuidString)
        ])).decode(SliderAdvanceResult.self)
        XCTAssertEqual(output.slider.value, 2)
        let disk = try store.load(from: url)
        XCTAssertEqual(disk, output.document)
        XCTAssertEqual(disk.blocks[0].slider?.maximumExpression, "b")

        var connection = MCPConnection(service: service)
        _ = connection.handle(.object(["jsonrpc": .string("2.0"), "id": .number(1), "method": .string("initialize"),
            "params": .object(["protocolVersion": .string("2025-11-25"), "clientInfo": .object(["name": .string("slider-test"), "version": .string("1")]), "capabilities": .object([:])])]))
        _ = connection.handle(.object(["jsonrpc": .string("2.0"), "method": .string("notifications/initialized")]))
        let called = connection.handle(.object(["jsonrpc": .string("2.0"), "id": .number(2), "method": .string("tools/call"),
            "params": .object(["name": .string("slider.resolve"), "arguments": .object([
                "path": .string("slider.axiom"), "blockID": .string(saved.blocks[0].id.uuidString)
            ])])]))
        let response = try XCTUnwrap(called)
        XCTAssertEqual(response["result"]["isError"], .bool(false))
        // MCP exposes object results directly in structuredContent. Only
        // scalar/array operation results require the additional result key.
        let resolved = try response["result"]["structuredContent"].decode(ResolvedSlider.self)
        XCTAssertEqual(resolved.maximum, 20)
        XCTAssertEqual(resolved.value, 2)
        XCTAssertEqual(resolved.blockID, saved.blocks[0].id)
        let rendered = try XCTUnwrap(response["result"]["content"].arrayValue?.first?["text"].stringValue)
        XCTAssertEqual(try JSONDecoder().decode(ResolvedSlider.self, from: Data(rendered.utf8)), resolved)
    }

    func testLiveAnimationUsesMeasuredDurationAndOneUndoForTheRun() throws {
        let registry = WorkspaceSessionRegistry(animationClockFactory: {
            let source = SliderTestClock(step: .seconds(1))
            return WorkspaceActionClock(readNow: { source.next() })
        })
        let source = workspace()
        let opened = try registry.open(source)
        _ = try registry.startSlider(opened.id, blockID: source.blocks[0].id, interval: 0.02, maximumTicks: 3)
        let finished = try waitForSlider(registry, id: opened.id)
        // Three observed seconds; using the scheduled 0.02 s would give 0.12.
        XCTAssertEqual(finished.document.variables["a"], 6)
        XCTAssertEqual(finished.sliderTicks, 3)
        XCTAssertFalse(finished.timerRunning)
        XCTAssertNil(finished.lastSliderError)
        let undone = try registry.undo(opened.id)
        XCTAssertEqual(undone.document.variables["a"], 0)
        XCTAssertNil(undone.sliderState)
        XCTAssertFalse(undone.canUndo)
        let redone = try registry.undo(opened.id, redo: true)
        XCTAssertEqual(redone.document.variables["a"], 6)
        XCTAssertFalse(redone.sliderRunning)
    }

    func testSessionPauseKeepsPingPongDirectionAndResumeUsesAFreshClockOrigin() throws {
        let registry = WorkspaceSessionRegistry(animationClockFactory: {
            let source = SliderTestClock(step: .seconds(3))
            return WorkspaceActionClock(readNow: { source.next() })
        })
        let source = workspace(value: 8, mode: .pingPong, period: 10)
        let opened = try registry.open(source)
        _ = try registry.startSlider(opened.id, blockID: source.blocks[0].id, interval: 0.02, maximumTicks: 1)
        let paused = try waitForSlider(registry, id: opened.id)
        XCTAssertEqual(paused.document.variables["a"], 9)
        XCTAssertEqual(paused.sliderState?.direction, .reverse)
        _ = try registry.stopSlider(opened.id)
        _ = try registry.startSlider(opened.id, blockID: source.blocks[0].id, interval: 0.02, maximumTicks: 1)
        let continued = try waitForSlider(registry, id: opened.id)
        XCTAssertEqual(continued.document.variables["a"], 6)
        XCTAssertEqual(continued.sliderState?.direction, .reverse)
        let beforeResume = try registry.undo(opened.id)
        XCTAssertEqual(beforeResume.document.variables["a"], 9)
        XCTAssertNil(beforeResume.sliderState)
        XCTAssertEqual(try registry.undo(opened.id).document.variables["a"], 8)
    }

    func testDynamicFailureStopsBeforePublishingAnInvalidTick() throws {
        let registry = WorkspaceSessionRegistry(animationClockFactory: {
            let source = SliderTestClock(step: .seconds(1))
            return WorkspaceActionClock(readNow: { source.next() })
        })
        var source = workspace(period: 10)
        source.blocks[0].slider?.stepExpression = "1/(3-a)"
        let opened = try registry.open(source)
        _ = try registry.startSlider(opened.id, blockID: source.blocks[0].id, interval: 0.02)
        let failed = try waitForSlider(registry, id: opened.id)
        XCTAssertEqual(failed.document.variables["a"], 2)
        XCTAssertEqual(failed.sliderTicks, 2)
        XCTAssertNotNil(failed.lastSliderError)
        XCTAssertEqual(failed.sliderState?.lastValue, 2)
        XCTAssertEqual(try registry.undo(opened.id).document.variables["a"], 0)
    }

    private func waitForSlider(_ registry: WorkspaceSessionRegistry, id: UUID) throws -> WorkspaceSessionSnapshot {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            let snapshot = try registry.get(id)
            if !snapshot.sliderRunning { return snapshot }
            Thread.sleep(forTimeInterval: 0.01)
        }
        _ = try registry.stopSlider(id)
        XCTFail("The bounded live animation did not finish")
        return try registry.get(id)
    }
}

private final class SliderTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private let step: Duration
    private var value = Duration.zero
    init(step: Duration) { self.step = step }
    func next() -> Duration { lock.lock(); defer { lock.unlock() }; value += step; return value }
}
