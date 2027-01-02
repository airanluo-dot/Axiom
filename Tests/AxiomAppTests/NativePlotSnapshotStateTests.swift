import Foundation
import XCTest
import AxiomAutomation
import AxiomDocument
import AxiomMath
import AxiomPlot
@testable import AxiomApp

final class NativePlotSnapshotStateTests: XCTestCase {
    private func document() -> WorkspaceDocument {
        WorkspaceDocument(blocks: [MathBlock(kind: .plot2D, source: "y=x"),
                                   MathBlock(kind: .plot2D, source: "y=4")],
                          settings: .init(xMin: 0, xMax: 4, yMin: 0, yMax: 8))
    }

    private func sample(_ document: WorkspaceDocument) throws -> Curve2D {
        let block = try XCTUnwrap(document.blocks.first(where: { $0.kind == .plot2D }))
        let settings = document.settings
        let bounds = PlotBounds2D(xMin: settings.xMin, xMax: settings.xMax,
                                  yMin: settings.yMin, yMax: settings.yMax)
        let series = try WorkspacePlotter.curveSeries2D(source: block.source, document: document,
                                                       bounds: bounds, samples: 8)
        return try XCTUnwrap(series.members.first?.geometry)
    }

    private func report(_ document: WorkspaceDocument) throws -> NativePlotInspectionResult {
        let block = try XCTUnwrap(document.blocks.first(where: { $0.kind == .plot2D }))
        return .init(analysis: try NativePlotWorkflow.inspect(block, in: document))
    }

    private func intersection(_ result: NativePlotInspectionResult?) throws -> FunctionFeaturePoint {
        guard case .function(let analysis) = try XCTUnwrap(result?.analysis) else {
            throw NSError(domain: "NativePlotSnapshotStateTests", code: 1)
        }
        return try XCTUnwrap(analysis.comparisons.first?.points.first)
    }

    func testExternalSourceEditWithSameRevisionInvalidatesGraphTraceAndIntersectionsBeforeNewWorkStarts() throws {
        let before = document()
        var after = before
        after.blocks[0].source = "y=2x"
        XCTAssertEqual(after.id, before.id)
        XCTAssertEqual(after.revision, before.revision)
        let beforeInput = NativePlotInspectionInput(document: before, selectedID: before.blocks[0].id)
        let afterInput = NativePlotInspectionInput(document: after, selectedID: after.blocks[0].id)
        var graphs = NativePlotSnapshotState<WorkspaceDocument, Curve2D>()
        var inspections = NativePlotSnapshotState<NativePlotInspectionInput, NativePlotInspectionResult>()
        let oldGraph = graphs.begin(before), oldInspection = inspections.begin(beforeInput)
        let oldCurve = try sample(before), oldReport = try report(before)
        XCTAssertTrue(graphs.complete(oldCurve, for: oldGraph))
        XCTAssertTrue(inspections.complete(oldReport, for: oldInspection))
        let oldPoint = try intersection(inspections.current(for: beforeInput))
        XCTAssertEqual(oldPoint.exactX, "4")
        XCTAssertEqual(oldPoint.exactY, "4")
        XCTAssertTrue(try XCTUnwrap(graphs.current(for: before)).segments.joined().contains(Point2D(x: 2, y: 2)))

        // SwiftUI can redraw the new input before it schedules the replacement
        // .task. Read-time gating must already hide every old derived value.
        XCTAssertNil(graphs.current(for: after))
        XCTAssertNil(inspections.current(for: afterInput))
        let newGraph = graphs.begin(after), newInspection = inspections.begin(afterInput)
        XCTAssertFalse(graphs.complete(oldCurve, for: oldGraph))
        XCTAssertFalse(inspections.complete(oldReport, for: oldInspection))
        XCTAssertTrue(graphs.complete(try sample(after), for: newGraph))
        XCTAssertTrue(inspections.complete(try report(after), for: newInspection))
        let point = try intersection(inspections.current(for: afterInput))
        XCTAssertEqual(point.exactX, "2")
        XCTAssertEqual(point.exactY, "4")
        XCTAssertTrue(point.isProven)
        let current = try XCTUnwrap(graphs.current(for: after))
        XCTAssertTrue(current.segments.joined().contains(Point2D(x: 2, y: 4)))
        XCTAssertFalse(current.segments.joined().contains(Point2D(x: 2, y: 2)))
    }

    func testUnchangedRevisionParameterEditAndInspectorSelectionUseFreshInputs() throws {
        var before = document()
        before.blocks[0].source = "y=a*x"
        before.variables["a"] = 1
        var state = NativePlotSnapshotState<WorkspaceDocument, Curve2D>()
        let first = state.begin(before)
        XCTAssertTrue(state.complete(try sample(before), for: first))
        var after = before
        after.variables["a"] = 2
        XCTAssertEqual(after.revision, before.revision)
        XCTAssertNil(state.current(for: after))
        let second = state.begin(after)
        XCTAssertTrue(state.complete(try sample(after), for: second))
        XCTAssertTrue(try XCTUnwrap(state.current(for: after)).segments.joined().contains(Point2D(x: 2, y: 4)))

        let input = NativePlotInspectionInput(document: after, selectedID: after.blocks[0].id)
        var inspector = NativePlotSnapshotState<NativePlotInspectionInput, NativePlotInspectionResult>()
        let request = inspector.begin(input)
        XCTAssertTrue(inspector.complete(try report(after), for: request))
        XCTAssertNil(inspector.current(for: .init(document: after, selectedID: after.blocks[1].id)))
        after.settings.xMax = 1
        XCTAssertNil(inspector.current(for: .init(document: after, selectedID: after.blocks[0].id)))
    }

    func testCancellationAndSameInputRestartRejectLateResults() throws {
        let document = document(), curve = try sample(document)
        var state = NativePlotSnapshotState<WorkspaceDocument, Curve2D>()
        let cancelled = state.begin(document)
        XCTAssertTrue(state.isPending(for: document))
        state.cancel()
        XCTAssertFalse(state.complete(curve, for: cancelled))
        XCTAssertNil(state.current(for: document))
        XCTAssertFalse(state.isPending(for: document))
        let active = state.begin(document)
        XCTAssertNotEqual(active, cancelled)
        XCTAssertFalse(state.complete(curve, for: cancelled))
        XCTAssertTrue(state.complete(curve, for: active))
        XCTAssertEqual(state.current(for: document)?.segments, curve.segments)
    }

    func testUndoRedoAndIndependentWindowsCannotShareOldResults() throws {
        let original = document()
        var changed = original
        changed.blocks[0].source = "y=2x"
        var history = DocumentHistory(original)
        history.replace(with: changed)
        var firstWindow = NativePlotSnapshotState<WorkspaceDocument, Curve2D>()
        var secondWindow = NativePlotSnapshotState<WorkspaceDocument, Curve2D>()
        let firstRequest = firstWindow.begin(history.current)
        let secondRequest = secondWindow.begin(original)
        let changedCurve = try sample(changed), originalCurve = try sample(original)
        XCTAssertTrue(firstWindow.complete(changedCurve, for: firstRequest))
        XCTAssertTrue(secondWindow.complete(originalCurve, for: secondRequest))
        history.undo()
        XCTAssertEqual(history.current, original)
        XCTAssertNil(firstWindow.current(for: history.current))
        XCTAssertEqual(secondWindow.current(for: original)?.segments, originalCurve.segments)
        let undoRequest = firstWindow.begin(history.current)
        XCTAssertTrue(firstWindow.complete(try sample(history.current), for: undoRequest))
        history.redo()
        XCTAssertEqual(history.current, changed)
        XCTAssertNil(firstWindow.current(for: history.current))
        XCTAssertFalse(firstWindow.complete(changedCurve, for: firstRequest))
        let redoRequest = firstWindow.begin(history.current)
        XCTAssertTrue(firstWindow.complete(try sample(history.current), for: redoRequest))
        XCTAssertEqual(firstWindow.current(for: changed)?.segments, changedCurve.segments)
        XCTAssertEqual(secondWindow.current(for: original)?.segments, originalCurve.segments)
    }

    func testThreeDimensionalInputHidesOldGeometryButPreservesCameraOnlyReuse() throws {
        var original = WorkspaceDocument(blocks: [MathBlock(kind: .plot3D, source: "z=x+y")])
        let bounds = PlotBounds3D(xMin: 0, xMax: 2, yMin: 0, yMax: 2, zMin: 0, zMax: 8)
        let mesh = try WorkspacePlotter.mesh3D(source: original.blocks[0].source, document: original,
                                              bounds: bounds, resolution: 2)
        XCTAssertTrue(mesh.vertices.contains(Point3D(x: 1, y: 1, z: 2)))
        let input = NativeCameraSession.geometryInput(original)
        var state = NativePlotSnapshotState<WorkspaceDocument, Mesh3D>()
        let request = state.begin(input)
        XCTAssertTrue(state.complete(mesh, for: request))
        let moved = try WorkspaceCameras.move(in: original, horizontalDegrees: 15)
        XCTAssertEqual(state.current(for: NativeCameraSession.geometryInput(moved))?.vertices, mesh.vertices)
        original.blocks[0].source = "z=2x+y"
        XCTAssertNil(state.current(for: NativeCameraSession.geometryInput(original)))
        let replacement = state.begin(NativeCameraSession.geometryInput(original))
        let newMesh = try WorkspacePlotter.mesh3D(source: original.blocks[0].source, document: original,
                                                 bounds: bounds, resolution: 2)
        XCTAssertTrue(state.complete(newMesh, for: replacement))
        XCTAssertTrue(try XCTUnwrap(state.current(for: NativeCameraSession.geometryInput(original)))
            .vertices.contains(Point3D(x: 1, y: 1, z: 3)))
        XCTAssertFalse(state.complete(mesh, for: request))
        var secondDocument = moved
        secondDocument.id = UUID()
        XCTAssertNil(state.current(for: NativeCameraSession.geometryInput(secondDocument)))
    }
}
