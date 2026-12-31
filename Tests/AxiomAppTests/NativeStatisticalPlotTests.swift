import Foundation
import XCTest
import AxiomMath
import AxiomPlot
import AxiomDocument
import AxiomAutomation
@testable import AxiomApp

final class NativeStatisticalPlotTests: XCTestCase {
    private func series(_ source: String, in document: WorkspaceDocument = .init()) throws -> PlotSeries<StatisticalPlotGeometry> {
        let prepared = try WorkspaceStatisticalPlotter.prepare(source: source, document: document)
        let plan = try XCTUnwrap(prepared.statisticalPlan)
        return try WorkspaceStatisticalPlotter.series2D(plan: plan)
    }

    func testInspectorAndPreviewUseActualStatisticalMetadata() throws {
        for name in ["histogram", "dotplot", "boxplot"] {
            let block = MathBlock(kind: .plot2D, source: name + "(L)")
            let document = WorkspaceDocument(blocks: [MathBlock(source: "L=[0,1,2]"), block])
            guard case .statistics(let result) = try NativePlotWorkflow.inspect(block, in: document) else {
                XCTFail("Statistical observations were sent to scalar derivative analysis"); continue
            }
            let geometry = try XCTUnwrap(result.members.first?.geometry)
            XCTAssertEqual(geometry.source.kind.rawValue, name)
            XCTAssertEqual(geometry.source.data.count, 3)
            XCTAssertTrue(try NativePlotWorkflow.preview(block.source, in: document).contains("3 个观测值"))
            XCTAssertEqual(geometry.chart.histogram?.sampleCount ?? geometry.chart.dotplot?.sampleCount ?? geometry.chart.boxplot?.sampleCount, 3)
        }
    }

    func testFamilyColorsKeepFailedPathsAndActualDotPositions() throws {
        let result = try series("[histogram([0,1]),histogram([1],0),dotplot([1.1,1.1,1.6])]")
        let style = BlockStyle(colorExpression: "[rgb(255,0,0),rgb(0,255,0),rgb(0,0,255)]", colorScope: .objects)
        let presentation = try NativePlotSeriesColors.region2D(WorkspaceStatisticalPlotter.regionSeries(result),
                                                               style: style, document: .init())
        XCTAssertEqual(presentation.visibleMembers.map(\.path), [[1],[3]])
        XCTAssertTrue(presentation.diagnostics.contains { $0.contains("[2]") })
        let histogram = presentation.visibleMembers[0], dots = presentation.visibleMembers[1]
        XCTAssertTrue(histogram.colors.additional.allSatisfy { $0.red == 1 && $0.blue == 0 })
        let drawing = try NativePlotColors.drawing2D(dots.geometry.boundary, colors: dots.colors, bounds: .init())
        XCTAssertEqual(drawing.dots.map(\.point), [.init(x: 1.1, y: 1), .init(x: 1.1, y: 2), .init(x: 1.6, y: 1)])
        XCTAssertTrue(drawing.groups.isEmpty)
        XCTAssertTrue(drawing.dots.allSatisfy { $0.color.blue == 1 && $0.color.red == 0 })
        XCTAssertNil(dots.geometry.boundary.parameters)
    }

    func testExactBoxOutlierRemainsADisconnectedNativeDot() throws {
        let result = try series("boxplot([0,0,0,0,1,1,5/2+10^-30])")
        let member = try XCTUnwrap(NativePlotSeriesColors.region2D(WorkspaceStatisticalPlotter.regionSeries(result),
            style: .init(), document: .init()).visibleMembers.first)
        let drawing = try NativePlotColors.drawing2D(member.geometry.boundary, colors: member.colors, bounds: .init())
        XCTAssertTrue(drawing.dots.contains { $0.point == .init(x: 2.5, y: 1) })
        XCTAssertTrue(drawing.groups.flatMap { $0 }.allSatisfy { $0.start.x <= 1 && $0.end.x <= 1 })
        XCTAssertEqual(member.geometry.polygons.count, 1)
        XCTAssertEqual(result.members[0].geometry?.chart.boxplot?.upperWhisker, 1)
        XCTAssertEqual(result.members[0].geometry?.chart.boxplot?.identifiedOutlierCount, 1)
    }

    func testHistogramClippingPreservesOriginalFillColors() throws {
        let result = try series("histogram([0,1,2])")
        let member = try XCTUnwrap(NativePlotSeriesColors.region2D(WorkspaceStatisticalPlotter.regionSeries(result),
            style: .init(colorExpression: "rgb(50*(x+1),40*y,0)"), document: .init()).visibleMembers.first)
        let polygon = try XCTUnwrap(member.geometry.polygons.first)
        let clipped = try PlotRendering.clipPolygon(polygon, bounds: .init(xMin: 0.1, xMax: 0.25, yMin: 0, yMax: 2))
        XCTAssertEqual(clipped.count, 4)
        XCTAssertEqual(member.colors.additional[0].red, 50.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(member.colors.additional[0].green, 20.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(polygon.map(\.x), [-0.5,0.5,0.5,-0.5])
        XCTAssertTrue(clipped.allSatisfy { (0.1...0.25).contains($0.x) })
    }

    func testStatisticalSelectionKeepsPointAndFunctionInspection() throws {
        let point = MathBlock(kind: .plot2D, source: "(1/3,2)")
        let line = MathBlock(kind: .plot2D, source: "y=x+2")
        let document = WorkspaceDocument(blocks: [point, line])
        guard case .points(let description) = try NativePlotWorkflow.inspect(point, in: document) else {
            return XCTFail("A point lost its native coordinate inspector")
        }
        XCTAssertEqual(description.members.first?.point, .init(x: 1.0 / 3, y: 2))
        guard case .function = try NativePlotWorkflow.inspect(line, in: document) else {
            return XCTFail("A scalar graph lost its existing mathematical analysis")
        }
    }

    func testWidthFamilyPreviewPreservesActualMemberCounts() throws {
        let source = "histogram([0,1,2],[1,2])"
        let block = MathBlock(kind: .plot2D, source: source)
        let document = WorkspaceDocument(blocks: [block])
        guard case .statistics(let result) = try NativePlotWorkflow.inspect(block, in: document) else {
            return XCTFail("Width families must stay statistical plot components")
        }
        XCTAssertEqual(result.members.map(\.path), [[1],[2]])
        XCTAssertEqual(result.members.compactMap { $0.geometry?.source.data.count }, [3,3])
        XCTAssertTrue(try NativePlotWorkflow.preview(source, in: document).contains("2/2"))
    }
}
