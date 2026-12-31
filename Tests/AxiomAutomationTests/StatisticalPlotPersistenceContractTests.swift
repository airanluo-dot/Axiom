import Foundation
import Synchronization
import XCTest
import AxiomMath
import AxiomNumerics
import AxiomPlot
import AxiomDocument
@testable import AxiomAutomation

final class StatisticalPlotPersistenceContractTests: XCTestCase {
    private final class Counter: Sendable {
        private let storage = Mutex(0)
        func next() -> Int { storage.withLock { $0 += 1; return $0 } }
        var value: Int { storage.withLock { $0 } }
    }
    private struct ObservationsModule: MathFunctionModule {
        let calls: Counter
        let identifier = "statistical-persistence-observations"
        func install(into engine: inout MathEngine) throws {
            engine.registerFunction(name: "observations") { [calls] _ in
                let count = calls.next()
                return .list([.exact(Rational(Int64(count))), .exact(Rational(Int64(2 * count)))])
            }
        }
    }

    private func selected(_ block: MathBlock, document: WorkspaceDocument,
                          options: JSONValue? = nil) throws -> JSONValue {
        var arguments: [String: JSONValue] = ["document": try .from(document), "blockID": .string(block.id.uuidString)]
        arguments["statisticalOptions"] = options
        return try AutomationService().execute(.init(operation: "plot2d", arguments: arguments))
    }

    func testBlockIdentitySelectsItsOwnOptionsAndDocumentViewport() throws {
        let source = "histogram([0,0,1,3],2)"
        let first = MathBlock(kind: .plot2D, source: source, statisticalPlot: .init())
        let second = MathBlock(kind: .plot2D, source: source,
            statisticalPlot: .init(alignment: "left", scale: "density"))
        var document = WorkspaceDocument(blocks: [first, second])
        document.settings.xMin = -2; document.settings.xMax = 6
        document.settings.yMin = -1; document.settings.yMax = 7
        let unchanged = document
        let output = try selected(second, document: document)
        let plot = try output["statistical"].decode(StatisticalPlotGeometry.self)
        let histogram = try XCTUnwrap(plot.chart.histogram)
        XCTAssertEqual(histogram.alignment, .left)
        XCTAssertEqual(histogram.scale, .density)
        XCTAssertEqual(histogram.bins.map(\.height), [0.375,0.125])
        XCTAssertEqual(output["bounds"]["xMin"], .number(-2))
        XCTAssertEqual(output["bounds"]["yMax"], .number(7))
        XCTAssertEqual(document, unchanged)
    }

    func testExplicitPartialOptionsReplaceRatherThanMergeStoredSettings() throws {
        let block = MathBlock(kind: .plot2D, source: "histogram([0,0,1,3],2)",
            statisticalPlot: .init(alignment: "left", scale: "density", position: "binned",
                                   excludeOutliers: false, verticalOffset: 4, boxHeight: 2))
        let document = WorkspaceDocument(blocks: [block])
        let output = try selected(block, document: document, options: .object(["scale": .string("relative")]))
        let plot = try output["statistical"].decode(StatisticalPlotGeometry.self)
        let histogram = try XCTUnwrap(plot.chart.histogram)
        XCTAssertEqual(histogram.alignment, .center)
        XCTAssertEqual(histogram.scale, .relative)
        XCTAssertEqual(histogram.bins.map(\.height), [0.5,0.25,0.25])
        XCTAssertEqual(plot.chart.configuration.position, "exact")
        XCTAssertEqual(plot.chart.configuration.verticalOffset, 1)
        XCTAssertEqual(document.blocks[0].statisticalPlot?.alignment, "left")
    }

    func testInvalidAndAmbiguousBlockSelectionDoesNotChooseAnotherSource() throws {
        let block = MathBlock(kind: .plot2D, source: "histogram([1])")
        let note = MathBlock(kind: .note, source: "histogram([2])")
        let document = WorkspaceDocument(blocks: [block, note])
        let service = AutomationService()
        let invalidArguments: [[String: JSONValue]] = [
            ["document": try .from(document), "blockID": .string(block.id.uuidString), "expression": .string("x")],
            ["document": try .from(document), "blockID": .string(note.id.uuidString)],
            ["document": try .from(document), "blockID": .string(UUID().uuidString)],
            ["blockID": .string(block.id.uuidString)]
        ]
        for arguments in invalidArguments {
            XCTAssertThrowsError(try service.execute(.init(operation: "plot2d", arguments: arguments)))
        }
    }

    func testInvalidConfigurationDoesNotOverwriteAnExistingExport() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("preserved.svg"), original = Data("original destination".utf8)
        try original.write(to: url)
        let block = MathBlock(kind: .plot2D, source: "boxplot([1])", statisticalPlot: .init(boxHeight: 0))
        let document = WorkspaceDocument(blocks: [block])
        let arguments: [String: JSONValue] = ["document": try .from(document), "blockID": .string(block.id.uuidString),
            "format": .string("svg"), "destination": .string(url.path)]
        XCTAssertThrowsError(try AutomationService().execute(.init(operation: "export", arguments: arguments)))
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testCollapsedWhiskersStayLinesAndDoNotConsumeAnotherDotColor() throws {
        let scene = try ColorPlotRendering.scene(expression: "boxplot([0,0,0,0,1,1,3])",
            document: .init(), bounds: .init(), style: .init(colorExpression: "rgb(10*x,10*y,0)"),
            mathModules: [])
        XCTAssertEqual(scene.polygons.count, 1)
        XCTAssertEqual(scene.dots.map(\.point), [.init(x: 3, y: 1)])
        XCTAssertEqual(scene.dots[0].color.red, 30.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(scene.dots[0].color.green, 10.0 / 255, accuracy: 1e-14)
        XCTAssertTrue(scene.lines.allSatisfy { $0.start != $0.end })
    }

    func testConfiguredExportReusesActualDefinitionsForSampleAndObjectColors() throws {
        for scope in [PlotColorScope.samples, .objects] {
            let calls = Counter(), module = ObservationsModule(calls: calls)
            let document = WorkspaceDocument(blocks: [MathBlock(source: "L=observations()")])
            let scene = try ColorPlotRendering.scene(expression: "histogram(L)", document: document,
                bounds: .init(), style: .init(colorExpression: "rgb(sum(L),0,0)", colorScope: scope),
                mathModules: [module], statisticalConfiguration: .init(scale: "relative"))
            XCTAssertEqual(calls.value, 1, "Data definitions must not execute again to choose colors")
            XCTAssertEqual(scene.polygons.count, 2)
            XCTAssertTrue(scene.polygons.allSatisfy { abs($0.color.red - 3.0 / 255) <= 1e-14 })
            XCTAssertTrue(scene.polygons.allSatisfy { $0.points.map(\.y).max() == 0.5 })
        }
    }

    func testStatisticalExportKeepsUnselectedDataBranchesUnevaluated() throws {
        let calls = Counter(), module = ObservationsModule(calls: calls)
        let scene = try ColorPlotRendering.scene(
            expression: "if(false,histogram(observations()),dotplot([1]))",
            document: .init(), bounds: .init(), style: .init(), mathModules: [module])
        XCTAssertEqual(calls.value, 0)
        XCTAssertEqual(scene.dots.map(\.point), [.init(x: 1, y: 1)])
        XCTAssertTrue(scene.polygons.isEmpty)
    }

    @MainActor func testCancelledStatisticalExportDoesNotReturnAPartialDrawing() async {
        let task = Task {
            try PlotRendering.svg(expression: "histogram([0,1,2])", document: .init(), bounds: .init())
        }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Cancelled export returned a drawing")
        } catch is CancellationError {
        } catch {
            XCTFail("Cancellation changed into another error: \(error)")
        }
    }
}
