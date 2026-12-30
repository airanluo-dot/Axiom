import Foundation
import XCTest
import AxiomMath
import AxiomNumerics
import AxiomPlot
import AxiomDocument
import AxiomAutomation
@testable import AxiomApp

final class NativeODEResultTests: XCTestCase {
    private func calculate(_ arguments: [String: JSONValue], document: WorkspaceDocument = .init()) throws -> (NativeODESolution, JSONValue, WorkspaceDocument) {
        var arguments = arguments
        arguments["document"] = try .from(document)
        let request = AutomationRequest(operation: "ode", arguments: arguments)
        let result = try AutomationService().execute(request)
        return (try NativeODESolution(value: result, request: request), result, document)
    }

    func testTerminalEventSavesOnlyActualSamplesAndTheCompleteOriginalResult() throws {
        let (solution, original, document) = try calculate([
            "expression": .string("1"), "y0": .number(0), "upper": .number(10), "maximumStep": .number(0.3),
            "events": .array([.object(["id": .string("stop"), "expression": .string("y-2"), "terminal": .bool(true)])])
        ])
        let result = try XCTUnwrap(solution.adaptive)
        XCTAssertEqual(result.stopReason, .terminalEvent)
        let insertion = try solution.insertion(in: document, plot: .timeSeries(states: [0]), fitBounds: true)
        XCTAssertEqual(insertion.expectedRevision, document.revision)
        let table = try XCTUnwrap(insertion.blocks.first?.table)
        XCTAssertEqual(table.rows.count, result.samples.count)
        XCTAssertEqual(try table.numericColumn(0), result.samples.map(\.time))
        XCTAssertEqual(try table.numericColumn(1), result.samples.map { $0.state[0] })
        let lastTime = try XCTUnwrap(try table.numericColumn(0).last)
        XCTAssertLessThan(lastTime, 10)
        let status = try XCTUnwrap(insertion.blocks.first(where: { $0.title == "ODE 停止状态" })?.table)
        XCTAssertEqual(status.rows[0][1], "terminalEvent")
        let events = try XCTUnwrap(insertion.blocks.first(where: { $0.title == "ODE 已定位事件" })?.table)
        XCTAssertEqual(events.rows.count, result.events.count)
        XCTAssertEqual(events.rows[0][0], "stop")
        let note = try XCTUnwrap(insertion.blocks.first(where: { $0.kind == .note })?.source)
        let encoded = try XCTUnwrap(note.components(separatedBy: "```json\n").last?.components(separatedBy: "\n```").first)
        let audit = try JSONDecoder().decode(JSONValue.self, from: Data(encoded.utf8))
        XCTAssertEqual(audit["result"], original)
        XCTAssertEqual(audit["request"], try .from(solution.request))
        var saved = document; saved.blocks += insertion.blocks
        let decoded = try DocumentCodec.decode(DocumentCodec.encode(saved))
        XCTAssertEqual(decoded, saved)
        let graph = try XCTUnwrap(saved.blocks.first(where: { $0.kind == .plot2D }))
        let curve = try WorkspacePlotter.curve2D(source: graph.source, document: saved, bounds: .init())
        XCTAssertEqual(curve.segments[0].count, result.samples.count)
        XCTAssertEqual(curve.segments[0].map(\.x), result.samples.map(\.time))
        let bounds = try XCTUnwrap(insertion.bounds)
        XCTAssertLessThanOrEqual(bounds.xMin, result.initialTime)
        XCTAssertGreaterThanOrEqual(bounds.xMax, result.finalTime)
    }

    func testIncompleteSolveRetainsItsActualStopAndDoesNotAddTheRequestedEndpoint() throws {
        let (solution, _, document) = try calculate(["expression": .string("1"), "y0": .number(0), "upper": .number(100),
            "initialStep": .number(0.01), "maximumStep": .number(0.01), "maximumSteps": .number(1)])
        let result = try XCTUnwrap(solution.adaptive)
        XCTAssertFalse(result.success)
        XCTAssertEqual(result.stopReason, .maximumSteps)
        let inserted = try solution.insertion(in: document)
        let samples = try XCTUnwrap(inserted.blocks.first?.table)
        XCTAssertEqual(samples.rows.count, result.samples.count)
        let last = try XCTUnwrap(try samples.numericColumn(0).last)
        XCTAssertEqual(last, result.finalTime)
        XCTAssertNotEqual(last, 100)
        let status = try XCTUnwrap(inserted.blocks.first(where: { $0.title == "ODE 停止状态" })?.table)
        XCTAssertEqual(status.rows[0][1], "maximumSteps")
        XCTAssertEqual(status.rows[0][2], "false")
        XCTAssertNil(inserted.bounds)
    }

    func testAllSystemStatesSurviveAndSavedPhaseCurvesUseTheirExactReturnedRows() throws {
        let existing = WorkspaceDocument(variables: ["ode_1_reserved": 4])
        let (solution, _, document) = try calculate([
            "expressions": .array([.string("1"), .string("2"), .string("3")]),
            "stateNames": .array([.string("samples"), .string("method"), .string("event_time")]),
            "initialState": .array([.number(0), .number(1), .number(2)]), "variable": .string("t"), "upper": .number(0.5)
        ], document: existing)
        let insertion = try solution.insertion(in: document, plot: .phase3D(x: 0, y: 1, z: 2), fitBounds: true)
        let table = try XCTUnwrap(insertion.blocks.first?.table)
        XCTAssertEqual(table.columns.count, 4)
        XCTAssertTrue(table.columns.allSatisfy { $0.hasPrefix("ode_2_") })
        var saved = document; saved.blocks += insertion.blocks
        _ = try WorkspaceEvaluator.makeEngine(saved)
        let allColumns = saved.blocks.compactMap(\.table).flatMap(\.columns)
        XCTAssertEqual(allColumns.count, Set(allColumns).count)
        let graph = try XCTUnwrap(saved.blocks.first(where: { $0.kind == .plot3D }))
        XCTAssertEqual(graph.plotKind, "curve")
        let curve = try WorkspacePlotter.curve3D(source: graph.source, document: saved)
        XCTAssertEqual(curve.segments[0].map { [$0.x, $0.y, $0.z] }, solution.samples.map(\.state))
        XCTAssertNotNil(insertion.bounds?.zMin)
        XCTAssertNotNil(insertion.bounds?.zMax)
    }

    func testFixedStepBackwardResultsKeepOrderWithoutInventingAStopReport() throws {
        let (solution, _, document) = try calculate(["expression": .string("1"), "x0": .number(2), "y0": .number(2),
            "upper": .number(0), "method": .string("rk4"), "steps": .number(2)])
        XCTAssertNil(solution.adaptive)
        let insertion = try solution.insertion(in: document, plot: .timeSeries(states: [0]), fitBounds: true)
        let table = try XCTUnwrap(insertion.blocks.first?.table)
        XCTAssertEqual(try table.numericColumn(0), [2, 1, 0])
        XCTAssertEqual(try table.numericColumn(1), [2, 1, 0])
        let status = try XCTUnwrap(insertion.blocks.first(where: { $0.title == "ODE 停止状态" })?.table)
        XCTAssertEqual(status.rows[0][1], "notReported")
        XCTAssertEqual(status.rows[0][2], "notReported")
        var saved = document; saved.blocks += insertion.blocks
        let graph = try XCTUnwrap(saved.blocks.first(where: { $0.kind == .plot2D }))
        let curve = try WorkspacePlotter.curve2D(source: graph.source, document: saved, bounds: .init())
        XCTAssertEqual(curve.segments[0].map(\.x), [2, 1, 0])
    }

    func testStaleContextAndPolylineNameCollisionCannotCreateMisleadingPlots() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "polyline(p)=p")])
        let (solution, original, _) = try calculate(["expression": .string("1"), "y0": .number(0), "upper": .number(1)], document: document)
        XCTAssertNoThrow(try solution.insertion(in: document))
        XCTAssertThrowsError(try solution.insertion(in: document, plot: .timeSeries(states: [0])))
        var changed = document; changed.revision = UUID()
        XCTAssertThrowsError(try solution.insertion(in: changed))
        var corrupted = try XCTUnwrap(original.objectValue)
        corrupted["finalTime"] = .number(999)
        XCTAssertThrowsError(try NativeODESolution(value: .object(corrupted), request: solution.request))
    }

    func testPublicPlotDTOAndAtomicDocumentTransitionMatchTheNativeAdapter() throws {
        let input = JSONValue.object(["kind": .string("timeSeries"), "states": .array([.number(0)])])
        let selection = try input.decode(ODEPlotSelection.self)
        XCTAssertEqual(selection, .timeSeries(states: [0]))
        XCTAssertEqual(try JSONValue.from(selection), input)
        let (solution, _, document) = try calculate(["expression": .string("1"), "y0": .number(2), "upper": .number(0.5)])
        let insertion = try solution.insertion(in: document, plot: selection, fitBounds: true)
        let encodedInsertion = try JSONValue.from(insertion)
        let portableInsertion = try encodedInsertion.decode(ODEWorkspaceInsertion.self)
        let updated = try portableInsertion.applying(to: document)
        XCTAssertNotEqual(updated.revision, document.revision)
        XCTAssertEqual(updated.blocks, insertion.blocks)
        XCTAssertEqual(updated.settings.xMin, insertion.bounds?.xMin)
        XCTAssertTrue(document.blocks.isEmpty)
        XCTAssertThrowsError(try portableInsertion.applying(to: updated))
        let invalid = ODEWorkspaceInsertion(blocks: [], expectedRevision: document.revision,
            bounds: ODEPlotBounds(xMin: 1, xMax: 1, yMin: -1, yMax: 1))
        XCTAssertThrowsError(try invalid.applying(to: document))
    }
}
