import AxiomAutomation
import AxiomDocument
import AxiomMath
import AxiomPlot
import Synchronization
import XCTest
@testable import AxiomApp

final class SpatialColorContextTests: XCTestCase {
    private final class Input: Sendable {
        private let storage = Mutex(0)
        var calls: Int { storage.withLock { $0 } }
        func next() -> Int64 { storage.withLock { $0 += 1; return Int64($0) } }
    }
    private struct Module: MathFunctionModule {
        let identifier = "shared-spatial-observation"
        let input: Input
        func install(into engine: inout MathEngine) throws {
            engine.registerFunction(name: "observedHeight") { [input] _ in .exact(Rational(input.next())) }
        }
    }
    private func checkRed(_ mapping: NativePlotColorMapping) {
        let values = mapping.groups.flatMap { $0 } + mapping.additional
        XCTAssertFalse(values.isEmpty)
        XCTAssertTrue(values.allSatisfy { abs($0.red - 30.0 / 255.0) < 1e-14 })
    }

    func testGeometryAndBothPalettesShareOneHeightAcrossVisibleMembers() throws {
        let input = Input()
        let document = WorkspaceDocument(blocks: [MathBlock(source: "h=observedHeight()")])
        let engine = try WorkspaceEvaluator.makeEngine(document, mathModules: [Module(input: input)]).0
        let curves = try WorkspacePlotter.curveSeries3D(source: "[(t,0,h),(0,t,h)]", document: document,
                                                         samples: 8, preparedEngine: engine)
        let mesh = try WorkspacePlotter.meshSeries3D(source: "z=h", document: document,
                                                     bounds: .init(), resolution: 4, preparedEngine: engine)
        let region = try WorkspacePlotter.regionSeries3D(source: "z<h", document: document,
                                                         bounds: .init(), resolution: 4, preparedEngine: engine)
        let primitives = try WorkspacePrimitivePlotter.evaluate(source: "segment((0,0,h),(1,1,h))",
                                                               document: document, dimension: 3, preparedEngine: engine)
        for scope in PlotColorScope.allCases {
            let style = BlockStyle(colorExpression: "rgb(h*30,0,0)", colorScope: scope)
            let lines = try NativePlotSeriesColors.curve3D(curves, style: style, document: document, preparedEngine: engine)
            XCTAssertEqual(lines.visibleMembers.map(\.path), [[1],[2]])
            for item in lines.visibleMembers {
                XCTAssertTrue(item.geometry.segments.joined().allSatisfy { $0.z == 1 })
                checkRed(item.colors)
            }
            let surfaces = try NativePlotSeriesColors.mesh3D(mesh, style: style, document: document, preparedEngine: engine)
            let sheet = try XCTUnwrap(surfaces.visibleMembers.first)
            XCTAssertTrue(sheet.geometry.vertices.allSatisfy { $0.z == 1 })
            checkRed(sheet.colors)
            let regions = try NativePlotSeriesColors.region3D(region, style: style, document: document, preparedEngine: engine)
            checkRed(try XCTUnwrap(regions.visibleMembers.first).colors)
            let segments = try NativePrimitivePlotColors.threeDimensional(primitives.series, style: style,
                                                                          document: document, preparedEngine: engine)
            checkRed(try XCTUnwrap(segments.visibleMembers.first?.curveColors))
        }
        XCTAssertEqual(input.calls, 1)
    }

    func testTwoStatisticalBlocksUseOneObservationButANewRenderGetsFreshData() throws {
        let input = Input()
        let document = WorkspaceDocument(blocks: [MathBlock(source: "h=observedHeight()")])
        for revision in 1...2 {
            let engine = try WorkspaceEvaluator.makeEngine(document, mathModules: [Module(input: input)]).0
            for source in ["histogram([h])", "dotplot([h])"] {
                let prepared = try WorkspaceStatisticalPlotter.prepare(source: source, document: document, preparedEngine: engine)
                let result = try WorkspaceStatisticalPlotter.series2D(plan: XCTUnwrap(prepared.statisticalPlan))
                XCTAssertEqual(try XCTUnwrap(result.members.first?.geometry?.source.data.first).requireReal(), Double(revision))
            }
            XCTAssertEqual(input.calls, revision)
        }
    }
}
