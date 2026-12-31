import Foundation
import Synchronization
import XCTest
import AxiomMath
import AxiomDocument
import AxiomPlot
@testable import AxiomAutomation

private final class ExportObservations: Sendable {
    private let definitions = Mutex(0)
    private let colors = Mutex([Double]())
    func next() -> Int64 { definitions.withLock { $0 += 1; return Int64($0) } }
    func painted(_ value: Double) { colors.withLock { $0.append(value) } }
    var definitionCount: Int { definitions.withLock { $0 } }
    var colorArguments: [Double] { colors.withLock { $0 } }
}

private struct ExportObservationModule: MathFunctionModule {
    let observations: ExportObservations
    var failDefinition = false
    let identifier = "spatial-export-capture"
    func install(into engine: inout MathEngine) throws {
        engine.registerFunction(name: "exportHeight") { [observations, failDefinition] _ in
            let value = observations.next()
            if failDefinition { throw MathError.resourceLimit("Export capture budget exhausted") }
            return .exact(Rational(value))
        }
        engine.registerFunction(name: "exportColor") { [observations] values in
            guard values.count == 1 else { throw MathError.domain("One color argument is required") }
            let value = try values[0].requireReal()
            observations.painted(value)
            return .color(try MathColor(space: .rgb, components: [30 * value, 0, 0]))
        }
    }
}

final class SpatialExportCaptureTests: XCTestCase {
    private func graph(kind: BlockKind = .plot3D, source: String = "z=h") -> MathBlock {
        .init(kind: kind, source: source, style: .init(colorExpression: "exportColor(h)", colorScope: .objects))
    }

    func testCallerCaptureSharesSpatialBlocksAndNextPassReadsFreshDefinitions() throws {
        let observations = ExportObservations()
        let module = ExportObservationModule(observations: observations)
        let first = graph(), second = graph(source: "x=h")
        let document = WorkspaceDocument(blocks: [MathBlock(source: "h=exportHeight()"), first, second])
        let bounds = PlotBounds3D(xMin: -3, xMax: 3, yMin: -3, yMax: 3, zMin: -3, zMax: 3)
        for expected in [1.0, 2.0] {
            let engine = try WorkspaceEvaluator.makeEngine(document, mathModules: [module]).0
            for (block, coordinate) in [(first, 2), (second, 0)] {
                let scene = try SpatialPlotRendering.scene(block, document: document, bounds: bounds,
                    mathModules: [module], meshResolution: 4, preparedEngine: engine)
                let points = scene.surfaces.flatMap { $0.mesh.vertices }
                XCTAssertFalse(points.isEmpty)
                XCTAssertTrue(points.allSatisfy { abs((coordinate == 0 ? $0.x : $0.z) - expected) <= 1e-13 })
                XCTAssertTrue(scene.surfaces.flatMap { $0.palette.colors }.allSatisfy {
                    abs($0.red - 30 * expected / 255) <= 1e-14
                })
            }
            XCTAssertEqual(observations.definitionCount, Int(expected))
        }
        XCTAssertEqual(observations.colorArguments, [1, 1, 2, 2])
    }

    func testCallerCaptureIsSharedBetweenTwoAndThreeDimensionalPreparation() throws {
        let observations = ExportObservations()
        let module = ExportObservationModule(observations: observations)
        let plane = graph(), curve = graph(kind: .plot2D, source: "y=h")
        let document = WorkspaceDocument(blocks: [MathBlock(source: "h=exportHeight()"), plane, curve])
        let engine = try WorkspaceEvaluator.makeEngine(document, mathModules: [module]).0
        let bounds = PlotBounds2D(xMin: -2, xMax: 2, yMin: -2, yMax: 2)
        let prepared = try WorkspaceStatisticalPlotter.prepare(source: curve.source, document: document,
            mathModules: [module], preparedEngine: engine)
        let line = try ColorPlotRendering.scene(expression: curve.source, document: document, bounds: bounds,
            style: curve.style, mathModules: [module], prepared: prepared)
        let surface = try SpatialPlotRendering.scene(plane, document: document,
            bounds: .init(xMin: -2, xMax: 2, yMin: -2, yMax: 2, zMin: -2, zMax: 2),
            mathModules: [module], meshResolution: 4, preparedEngine: engine)
        XCTAssertFalse(line.lines.isEmpty)
        XCTAssertTrue(line.lines.allSatisfy { abs($0.start.y - 1) <= 1e-13 && abs($0.end.y - 1) <= 1e-13 })
        XCTAssertTrue(line.lines.allSatisfy { abs($0.first.red - 30.0 / 255) <= 1e-14 && abs($0.second.red - 30.0 / 255) <= 1e-14 })
        XCTAssertFalse(surface.surfaces.flatMap { $0.mesh.vertices }.isEmpty)
        XCTAssertTrue(surface.surfaces.flatMap { $0.mesh.vertices }.allSatisfy { abs($0.z - 1) <= 1e-13 })
        XCTAssertEqual(observations.definitionCount, 1)
        XCTAssertEqual(observations.colorArguments, [1, 1])
    }

    func testPreparationDoesNotReplaceResourceFailureWithEmptyGeometry() throws {
        let observations = ExportObservations()
        let module = ExportObservationModule(observations: observations, failDefinition: true)
        let block = graph()
        let document = WorkspaceDocument(blocks: [MathBlock(source: "h=exportHeight()"), block])
        XCTAssertThrowsError(try SpatialPlotRendering.scene(block, document: document, bounds: .init(),
            mathModules: [module], meshResolution: 4)) { error in
            guard case MathError.resourceLimit(let message) = error else {
                return XCTFail("Expected the original resource error, got \(error)")
            }
            XCTAssertTrue(message.contains("Export capture budget exhausted"))
        }
        XCTAssertEqual(observations.definitionCount, 1)
        XCTAssertTrue(observations.colorArguments.isEmpty)
    }

    func testCancellationStopsBeforeCapturingDefinitions() async throws {
        let observations = ExportObservations()
        let module = ExportObservationModule(observations: observations)
        let block = graph()
        let document = WorkspaceDocument(blocks: [MathBlock(source: "h=exportHeight()"), block])
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try SpatialPlotRendering.scene(block, document: document, bounds: .init(),
                mathModules: [module], meshResolution: 4)
        }
        do { _ = try await task.value; XCTFail("Cancelled export preparation returned geometry") }
        catch is CancellationError { }
        XCTAssertEqual(observations.definitionCount, 0)
        XCTAssertTrue(observations.colorArguments.isEmpty)
    }
}

extension SpatialExportCaptureTests {
    func testMixedExportReadsOneDefinitionAcrossBlocksAndRefreshesOnNextExport() throws {
        let observations = ExportObservations()
        let modules = [ExportObservationModule(observations: observations)]
        let style = BlockStyle(colorExpression: "exportColor(h)")
        let flat = MathBlock(kind: .plot2D, source: "(0,h)", style: style)
        let spatial = MathBlock(kind: .plot3D, source: "(t,0,h)", style: style, plotKind: "curve")
        let document = WorkspaceDocument(blocks: [MathBlock(source: "h=exportHeight()"), flat, spatial])
        for iteration in 1...2 {
            var context = PlotExportContext(document: document, mathModules: modules)
            XCTAssertEqual(observations.definitionCount, iteration - 1)
            let prepared = try WorkspaceStatisticalPlotter.prepare(source: flat.source,
                document: document, mathModules: modules, preparedEngine: context.engine())
            let first = try ColorPlotRendering.scene(expression: flat.source, document: document, bounds: .init(),
                style: style, mathModules: modules, prepared: prepared)
            let second = try SpatialPlotRendering.scene(spatial, document: document, bounds: .init(),
                mathModules: modules, curveSamples: 8, preparedEngine: context.engine())
            XCTAssertEqual(first.dots.map(\.point), [Point2D(x: 0, y: Double(iteration))])
            XCTAssertEqual(try XCTUnwrap(first.dots.first).color.red, 30 * Double(iteration) / 255, accuracy: 1e-14)
            let curve = try XCTUnwrap(second.curves.first)
            XCTAssertFalse(curve.curve.segments.isEmpty)
            XCTAssertTrue(curve.curve.segments.joined().allSatisfy { $0.z == Double(iteration) })
            XCTAssertEqual(try XCTUnwrap(curve.palette.colors.first).red, 30 * Double(iteration) / 255, accuracy: 1e-14)
            XCTAssertEqual(observations.definitionCount, iteration)
            XCTAssertEqual(observations.colorArguments.count, 2 * iteration)
        }
    }
}

#if os(macOS)
import CoreGraphics
import ImageIO

extension SpatialExportCaptureTests {
    func testActualMixedPDFAndSpatialPNGKeepOneMeasurementPerExport() throws {
        let observations = ExportObservations()
        let modules = [ExportObservationModule(observations: observations)]
        let style = BlockStyle(colorExpression: "exportColor(h)")
        let flat = MathBlock(kind: .plot2D, source: "(0,h)", style: style)
        let spatial = MathBlock(kind: .plot3D, source: "(t,0,h)", style: style, plotKind: "curve")
        let document = WorkspaceDocument(blocks: [MathBlock(source: "h=exportHeight()"), flat, spatial])
        let pdf = try PlotRendering.rasterOrPDF(format: "pdf", document: document, expression: nil,
                                               bounds: .init(), mathModules: modules)
        let provider = try XCTUnwrap(CGDataProvider(data: pdf as CFData))
        let pages = try XCTUnwrap(CGPDFDocument(provider))
        XCTAssertGreaterThanOrEqual(pages.numberOfPages, 2)
        XCTAssertEqual(observations.definitionCount, 1)
        XCTAssertEqual(observations.colorArguments.count, 2)
        let png = try PlotRendering.rasterOrPDF(format: "png", document: document, expression: nil,
                                               bounds: .init(), blockID: spatial.id, mathModules: modules)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 1200)
        XCTAssertEqual(image.height, 900)
        XCTAssertEqual(observations.definitionCount, 2)
        XCTAssertEqual(observations.colorArguments.count, 3)
        if let path = ProcessInfo.processInfo.environment["AXIOM_RENDER_FIXTURE_OUTPUT"] {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try pdf.write(to: folder.appendingPathComponent("mixed-plots.pdf"))
            try png.write(to: folder.appendingPathComponent("spatial-curve.png"))
        }
    }
}
#endif
