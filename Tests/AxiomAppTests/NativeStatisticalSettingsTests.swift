import Foundation
import Synchronization
import XCTest
import AxiomMath
import AxiomPlot
import AxiomDocument
import AxiomAutomation
@testable import AxiomApp

final class NativeStatisticalSettingsTests: XCTestCase {

    private final class Counter: Sendable {
        private let storage = Mutex(0)
        func next() -> Int { storage.withLock { $0 += 1; return $0 } }
        var value: Int { storage.withLock { $0 } }
    }
    private struct ObservationsModule: MathFunctionModule {
        let calls: Counter
        let identifier = "native-statistical-color-context"
        func install(into engine: inout MathEngine) throws {
            engine.registerFunction(name: "observations") { [calls] _ in
                let n = calls.next()
                return .list([.exact(Rational(Int64(n))), .exact(Rational(Int64(2 * n)))])
            }
        }
    }
    private func prepared(_ source: String) throws -> (Counter, WorkspaceDocument, WorkspacePlotPreparation) {
        let calls = Counter()
        let document = WorkspaceDocument(blocks: [MathBlock(source: "L=observations()")])
        let result = try WorkspaceStatisticalPlotter.prepare(source: source, document: document,
            mathModules: [ObservationsModule(calls: calls)])
        return (calls, document, result)
    }
    private func inspected(_ block: MathBlock) throws -> StatisticalPlotGeometry {
        let saved = try DocumentCodec.encode(WorkspaceDocument(blocks: [block]))
        let document = try DocumentCodec.decode(saved)
        guard case .statistics(let series) = try NativePlotWorkflow.inspect(document.blocks[0], in: document) else {
            throw NSError(domain: "NativeStatisticalSettingsTests", code: 1)
        }
        return try XCTUnwrap(series.members.first?.geometry)
    }

    func testNativeInspectorUsesReopenedHistogramSettings() throws {
        let block = MathBlock(kind: .plot2D, source: "histogram([0,0,1,3],2)",
            statisticalPlot: .init(alignment: "left", scale: "density"))
        let result = try inspected(block)
        XCTAssertEqual(result.chart.histogram?.bins.map(\.height), [0.375,0.125])
        XCTAssertEqual(result.chart.histogram?.bins.map(\.lower), [0,2])
        XCTAssertEqual(result.source.data.count, 4)
    }

    func testNativeInspectorUsesReopenedDotAndBoxSettings() throws {
        let dots = try inspected(MathBlock(kind: .plot2D, source: "dotplot([0.2,0.2,1.2])",
            statisticalPlot: .init(position: "binned")))
        XCTAssertEqual(dots.chart.dotplot?.points.map(\.x), [0,0,1])
        XCTAssertEqual(dots.chart.dotplot?.points.map(\.stack), [1,2,1])
        let box = try inspected(MathBlock(kind: .plot2D, source: "boxplot([0,0,0,0,1,1,3])",
            statisticalPlot: .init(excludeOutliers: false, verticalOffset: 4, boxHeight: 2)))
        XCTAssertEqual(box.chart.boxplot?.upperWhisker, 3)
        XCTAssertEqual(box.chart.boxplot?.outliers, [])
        XCTAssertEqual(box.chart.boxplot?.identifiedOutlierCount, 1)
        XCTAssertEqual(box.region.polygons.first?.map(\.y), [3,3,5,5])
    }

    func testStatisticalDotPolicyRetainsOriginalPaletteAndStationaryCurvePolicy() throws {
        let curve = Curve2D(segments: [[.init(x: 0, y: 1), .init(x: 0, y: 1)], [.init(x: 3, y: 1)]])
        let red = NativePlotColor(try MathColor(space: .rgb, components: [255,0,0]), opacity: 1)
        let green = NativePlotColor(try MathColor(space: .rgb, components: [0,255,0]), opacity: 1)
        let blue = NativePlotColor(try MathColor(space: .rgb, components: [0,0,255]), opacity: 1)
        let colors = NativePlotColorMapping(groups: [[red,green],[blue]], additional: [], diagnostics: [])
        let statistics = try NativePlotColors.drawing2D(curve, colors: colors, bounds: .init(), singleVertexDotsOnly: true)
        XCTAssertEqual(statistics.dots.map(\.point), [.init(x: 3, y: 1)])
        XCTAssertEqual(statistics.dots.map(\.color), [blue])
        XCTAssertEqual(colors.groups.map(\.count), [2,1])
        let stationary = try NativePlotColors.drawing2D(curve, colors: colors, bounds: .init())
        XCTAssertEqual(stationary.dots.map(\.color), [red,green,blue])
    }

    func testConfiguredPreviewRetainsTheOriginalSourceAndRejectsInvalidSettings() throws {
        let source = "histogram([0,0,1,3],2)"
        let document = WorkspaceDocument()
        let preview = try NativePlotWorkflow.preview(source, in: document,
            statisticalConfiguration: .init(alignment: "left", scale: "density"))
        XCTAssertTrue(preview.contains("4 个观测值"))
        XCTAssertThrowsError(try NativePlotWorkflow.preview(source, in: document,
            statisticalConfiguration: .init(boxHeight: 0)))
        XCTAssertTrue(document.blocks.isEmpty)
    }

    func testNativeStatisticalColorsReuseThePreparedDefinitions() throws {
        for scope in [PlotColorScope.samples, .objects] {
            let (calls, document, preparation) = try prepared("histogram(L)")
            let plan = try XCTUnwrap(preparation.statisticalPlan)
            let statistics = try WorkspaceStatisticalPlotter.series2D(plan: plan,
                options: .init(configuration: .init(scale: "relative")))
            let regions = WorkspaceStatisticalPlotter.regionSeries(statistics)
            let result = try NativePlotSeriesColors.region2D(regions,
                style: .init(colorExpression: "rgb(sum(L),0,0)", colorScope: scope),
                document: document, preparedEngine: preparation.engine)
            XCTAssertEqual(calls.value, 1)
            let member = try XCTUnwrap(result.visibleMembers.first)
            XCTAssertEqual(member.geometry.polygons.count, 2)
            XCTAssertEqual(member.colors.additional.count, 2)
            XCTAssertTrue(member.colors.additional.allSatisfy { abs($0.red - 3.0 / 255) <= 1e-14 })
            XCTAssertTrue(member.geometry.polygons.allSatisfy { $0.map(\.y).max() == 0.5 })
        }
    }

    func testNativeCurveColorsReuseThePreparedDefinitions() throws {
        let source = "y=x+sum(L)"
        for scope in [PlotColorScope.samples, .objects] {
            let (calls, document, preparation) = try prepared(source)
            let curves = try WorkspacePlotter.curveSeries2D(source: source, document: document,
                bounds: .init(), preparedEngine: preparation.engine)
            let result = try NativePlotSeriesColors.curve2D(curves,
                style: .init(colorExpression: "rgb(sum(L),0,0)", colorScope: scope),
                document: document, preparedEngine: preparation.engine)
            XCTAssertEqual(calls.value, 1)
            let member = try XCTUnwrap(result.visibleMembers.first)
            let colors = member.colors.groups.flatMap { $0 }
            XCTAssertFalse(colors.isEmpty)
            XCTAssertTrue(colors.allSatisfy { abs($0.red - 3.0 / 255) <= 1e-14 })
            let points = member.geometry.segments.flatMap { $0 }
            XCTAssertFalse(points.isEmpty)
            XCTAssertTrue(points.allSatisfy { abs(($0.y - $0.x) - 3) <= 1e-12 })
        }
    }

    func testNativeInequalityColorsReuseThePreparedDefinitions() throws {
        let source = "y<=sum(L)"
        for scope in [PlotColorScope.samples, .objects] {
            let (calls, document, preparation) = try prepared(source)
            let regions = try WorkspacePlotter.regionSeries2D(source: source, document: document,
                bounds: .init(), preparedEngine: preparation.engine)
            let result = try NativePlotSeriesColors.region2D(regions,
                style: .init(colorExpression: "rgb(sum(L),0,0)", colorScope: scope),
                document: document, preparedEngine: preparation.engine)
            XCTAssertEqual(calls.value, 1)
            let member = try XCTUnwrap(result.visibleMembers.first)
            XCTAssertFalse(member.geometry.polygons.isEmpty)
            let colors = member.colors.groups.flatMap { $0 } + member.colors.additional
            XCTAssertFalse(colors.isEmpty)
            XCTAssertTrue(colors.allSatisfy { abs($0.red - 3.0 / 255) <= 1e-14 })
        }
    }

    func testNativePrimitiveColorsReuseThePreparedDefinitions() throws {
        let source = "triangle((0,0),(sum(L),0),(0,1))"
        for scope in [PlotColorScope.samples, .objects] {
            let (calls, document, preparation) = try prepared(source)
            let primitives = try WorkspacePrimitivePlotter.evaluate(source: source, document: document,
                dimension: 2, bounds2D: .init(), preparedEngine: preparation.engine)
            let result = try NativePrimitivePlotColors.twoDimensional(primitives.series,
                style: .init(colorExpression: "rgb(sum(L),0,0)", colorScope: scope),
                document: document, preparedEngine: preparation.engine)
            XCTAssertEqual(calls.value, 1)
            let member = try XCTUnwrap(result.visibleMembers.first)
            XCTAssertEqual(member.geometry.polygons.first?.map(\.x).max(), 3)
            let colors = member.colors.groups.flatMap { $0 } + member.colors.additional
            XCTAssertFalse(colors.isEmpty)
            XCTAssertTrue(colors.allSatisfy { abs($0.red - 3.0 / 255) <= 1e-14 })
        }
    }

}
