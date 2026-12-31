import Foundation
import Synchronization
import XCTest
import AxiomMath
import AxiomPlot
import AxiomNumerics
import AxiomDocument
@testable import AxiomAutomation

final class StatisticalPlotWorkspaceTests: XCTestCase {
    private final class Counter: Sendable {
        private let storage = Mutex(0)
        func increment() { storage.withLock { $0 += 1 } }
        var value: Int { storage.withLock { $0 } }
    }
    private func result(_ source: String, options: StatisticalPlotOptions = .init()) throws -> StatisticalPlotGeometry {
        let prepared = try WorkspaceStatisticalPlotter.prepare(source: source, document: .init())
        let plan = try XCTUnwrap(prepared.statisticalPlan)
        let series = try WorkspaceStatisticalPlotter.series2D(plan: plan, options: options)
        return try XCTUnwrap(series.members.first?.geometry)
    }

    func testExactValuesOnBothSidesOfABinEdgeAreNotRoundedBeforeClassification() throws {
        let value = try result("histogram([1/2-10^-30,1/2,1/2+10^-30])")
        XCTAssertEqual(value.chart.histogram?.bins.map(\.count), [1,2])
        XCTAssertEqual(value.chart.histogram?.bins.map(\.center), [0,1])
        XCTAssertEqual(value.region.polygons.count, 2)
        XCTAssertEqual(value.region.boundary.segments.map(\.count), [5,5])
        let dots = try result("dotplot([1/2-10^-30,1/2,1/2+10^-30])")
        XCTAssertEqual(dots.chart.dotplot?.points.map(\.binIndex), [0,1,1])
        XCTAssertEqual(dots.chart.dotplot?.points.map(\.sourceIndex), [0,1,2])
        XCTAssertEqual(dots.chart.dotplot?.points.map(\.stack), [1,1,2])
        XCTAssertEqual(dots.region.boundary.segments.count, 3)
    }

    func testExactFenceSeparatesAnOutlierEvenWhenDisplayCoordinatesCoincide() throws {
        let result = try result("boxplot([0,0,0,0,1,1,5/2+10^-30])")
        let box = try XCTUnwrap(result.chart.boxplot)
        XCTAssertEqual(box.identifiedOutlierCount, 1)
        XCTAssertEqual(box.upperWhisker, 1)
        XCTAssertEqual(box.outliers, [2.5])
        let data = try result.source.exactObservations()
        XCTAssertGreaterThan(data[6], try Rational(5,2))
        XCTAssertEqual(result.region.boundary.segments.last, [.init(x: 2.5, y: 1)])
    }

    func testExistingAlignmentDensityPositionAndBoxOptionsAreShared() throws {
        let histogram = try result("histogram([0,1,2,4],2)", options: .init(alignment: .left, scale: .density))
        XCTAssertEqual(histogram.chart.histogram?.bins.map(\.height), [0.25,0.125,0.125])
        XCTAssertEqual(histogram.chart.histogram?.bins.map(\.lower), [0,2,4])
        let dots = try result("dotplot([1.2,1.1,1.2,1.6])", options: .init(position: .binned))
        XCTAssertEqual(dots.chart.dotplot?.points.map(\.x), [1,1,1,2])
        XCTAssertEqual(dots.chart.dotplot?.points.map(\.sourceIndex), [1,0,2,3])
        let box = try result("boxplot([0,1,2,3,4,5,100])",
            options: .init(excludeOutliers: false, verticalOffset: -3, boxHeight: 2))
        XCTAssertEqual(box.chart.boxplot?.upperWhisker, 100)
        XCTAssertEqual(box.chart.boxplot?.identifiedOutlierCount, 1)
        XCTAssertEqual(box.region.polygons.first?.map(\.y), [-4,-4,-2,-2])
    }

    func testActionsSaveAndReopenKeepTypedSourcesAndBuiltinIdentity() throws {
        var document = WorkspaceDocument(blocks: [
            MathBlock(source: "P=0"),
            MathBlock(source: "histogram(L)=99"),
            MathBlock(source: "real(t)=88"),
            MathBlock(source: "complex(a,b)=77")
        ])
        document = try WorkspaceEvaluator.performAction(
            "P->builtin(histogram,[builtin(real,builtin(complex,0.5,0)),1/2+10^-30],1)", in: document)
        let encoded = try DocumentCodec.encode(document)
        let restored = try DocumentCodec.decode(encoded)
        let engine = try WorkspaceEvaluator.makeEngine(restored).0
        let actual = try engine.evaluate("P")
        let plot = try XCTUnwrap(actual.statisticalPlotValue)
        if case .real(let value) = plot.data[0] { XCTAssertEqual(value, 0.5) }
        else { XCTFail("The stored binary64 observation changed its declared type") }
        XCTAssertGreaterThan(try plot.exactObservations()[1], try Rational(1,2))
        XCTAssertEqual(try engine.evaluate("histogram([1,2])"), .integer(99))
        let prepared = try WorkspaceStatisticalPlotter.prepare(source: "P", document: restored)
        XCTAssertNotNil(prepared.statisticalPlan)
    }

    func testPlanningAndInteractionDescriptionDoNotCallTheDataFunction() throws {
        let calls = Counter()
        struct Module: MathFunctionModule {
            let calls: Counter
            let identifier = "statistical-test-callback"
            func install(into engine: inout MathEngine) throws {
                engine.registerFunction(name: "observations") { [calls] _ in
                    calls.increment()
                    return .list([.integer(1), .integer(2)])
                }
            }
        }
        let module = Module(calls: calls)
        let block = MathBlock(kind: .plot2D, source: "histogram(observations())")
        let document = WorkspaceDocument(blocks: [block])
        let prepared = try WorkspaceStatisticalPlotter.prepare(source: block.source, document: document, mathModules: [module])
        let interactions = try WorkspacePlotInteractions.describe(blockID: block.id, in: document,
            mathModules: [module], preparedEngine: prepared.engine)
        XCTAssertEqual(interactions.members.map(\.path), [[]])
        XCTAssertNil(interactions.members[0].point)
        XCTAssertEqual(calls.value, 0)
        let plan = try XCTUnwrap(prepared.statisticalPlan)
        _ = try WorkspaceStatisticalPlotter.series2D(plan: plan)
        XCTAssertEqual(calls.value, 1)
    }

    func testNonstatisticalRoutesReuseThePreparedDefinitionContext() throws {
        let calls = Counter()
        struct Module: MathFunctionModule {
            let calls: Counter
            let identifier = "plot-preparation-test"
            func install(into engine: inout MathEngine) throws {
                engine.registerFunction(name: "once") { [calls] _ in
                    calls.increment(); return .integer(2)
                }
            }
        }
        let module = Module(calls: calls)
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=once()")])
        let prepared = try WorkspaceStatisticalPlotter.prepare(source: "y=a*x", document: document, mathModules: [module])
        XCTAssertNil(prepared.statisticalPlan)
        XCTAssertEqual(calls.value, 1)
        XCTAssertFalse(try WorkspacePrimitivePlotter.matches(source: "y=a*x", document: document,
            mathModules: [module], preparedEngine: prepared.engine))
        let series = try WorkspacePlotter.curveSeries2D(source: "y=a*x", document: document, bounds: .init(),
            samples: 16, mathModules: [module], preparedEngine: prepared.engine)
        XCTAssertEqual(calls.value, 1)
        XCTAssertTrue(series.members[0].geometry?.segments.flatMap { $0 }.allSatisfy { $0.y == 2 * $0.x } == true)
    }

    func testListErrorsKeepTheirPathsAndVertexBudgetDoesNotPublishPartialGeometry() throws {
        let prepared = try WorkspaceStatisticalPlotter.prepare(source: "[histogram([1]),histogram([1],0)]", document: .init())
        let plan = try XCTUnwrap(prepared.statisticalPlan)
        let series = try WorkspaceStatisticalPlotter.series2D(plan: plan)
        XCTAssertEqual(series.members.map(\.path), [[1],[2]])
        XCTAssertNotNil(series.members[0].geometry)
        XCTAssertEqual(series.members[1].componentError?.code, "domain_error")
        let colors = WorkspaceStatisticalPlotter.regionSeries(series)
        XCTAssertEqual(colors.members.map(\.path), [[1],[2]])
        XCTAssertEqual(colors.members[1].componentError, series.members[1].componentError)
        let pair = try WorkspaceStatisticalPlotter.prepare(source: "[histogram([1]),histogram([2])]", document: .init())
        let pairPlan = try XCTUnwrap(pair.statisticalPlan)
        XCTAssertThrowsError(try WorkspaceStatisticalPlotter.series2D(plan: pairPlan, maximumVertices: 9)) {
            XCTAssertEqual(($0 as? MathError)?.code, "resource_limit")
        }
    }

    func testLegalFiveThousandDigitBinDisplacementsRetainTheirClassification() throws {
        let result = try result("histogram([1/2-10^-5000,1/2,1/2+10^-5000])")
        XCTAssertEqual(result.chart.histogram?.bins.map(\.count), [1,2])
        XCTAssertEqual(result.chart.histogram?.bins.map(\.center), [0,1])
    }

    func testProjectedCachesCannotChangeTypedObservationsAndZeroKeepsItsSign() throws {
        XCTAssertThrowsError(try StatisticalPlots.dotplot(exactData: [1,2], projectedData: [1,3]))
        let value = try MathStatisticalPlot(kind: .boxplot, data: [.real(-0.0)])
        let plot = try StatisticalPlotEvaluator.evaluate(value)
        XCTAssertEqual(plot.boxplot?.median.sign, .minus)
        XCTAssertEqual(plot.boxplot?.lowerWhisker.sign, .minus)
    }

    @MainActor
    func testIndependentCancellationRemainsAnError() async throws {
        let source = try MathEngine().evaluate("histogram([1,2,3])")
        let descriptor = try XCTUnwrap(source.statisticalPlotValue)
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            return try StatisticalPlotEvaluator.evaluate(descriptor)
        }
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancellation must not become an empty chart") }
        catch is CancellationError {}
    }
}
