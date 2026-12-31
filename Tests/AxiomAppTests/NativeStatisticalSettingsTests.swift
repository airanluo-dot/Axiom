import Foundation
import XCTest
import AxiomMath
import AxiomPlot
import AxiomDocument
import AxiomAutomation
@testable import AxiomApp

final class NativeStatisticalSettingsTests: XCTestCase {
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
}
