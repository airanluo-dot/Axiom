import Foundation
import AxiomMath
import AxiomPlot
import AxiomDocument

/// One evaluated workspace context for structural routing. Reuse this engine in
/// nonstatistical routes too: deciding a graph kind never repeats definitions.
public struct WorkspacePlotPreparation: Sendable {
    public let engine: MathEngine
    public let componentPlan: MathComponentPlan?
    public var statisticalPlan: MathComponentPlan? {
        guard let componentPlan, WorkspaceStatisticalPlotter.matches(componentPlan) else { return nil }
        return componentPlan
    }
}

public enum WorkspaceStatisticalPlotter {
    public static func prepare(source: String, document: WorkspaceDocument, mathModules: [any MathFunctionModule] = [],
                               maximumComponents: Int = 1024, preparedEngine: MathEngine? = nil) throws -> WorkspacePlotPreparation {
        guard (1...1024).contains(maximumComponents) else { throw PlotError.invalidArgument("A plot family supports 1...1024 components") }
        let engine = try preparedEngine ?? WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        guard WorkspacePlotter.relation(source) == nil else { return .init(engine: engine, componentPlan: nil) }
        // The dedicated connected-data form has its own parser/evaluator.
        if case .call("polyline", _) = try engine.parse(source), !engine.functionNames.contains("polyline") {
            return .init(engine: engine, componentPlan: nil)
        }
        let plan = try engine.componentPlan(source,
            independentVariables: Set(WorkspacePlotter.coordinateNames3D + ["t", "u", "v"]),
            maximumComponents: maximumComponents)
        return .init(engine: engine, componentPlan: plan)
    }

    /// Structural types only: no coordinate probing, callback, random draw or
    /// conditional branch evaluation is used to guess the result kind.
    public static func matches(_ plan: MathComponentPlan) -> Bool {
        plan.independentSymbols.isEmpty && !plan.components.isEmpty
            && plan.components.allSatisfy { $0.valueKind == .statistical2D }
    }

    public static func series2D(plan: MathComponentPlan, options: StatisticalPlotOptions = .init(),
                               maximumEvaluations: Int = 1_000_000, maximumVertices: Int = 1_000_000) throws -> PlotSeries<StatisticalPlotGeometry> {
        guard plan.independentSymbols.isEmpty else { throw PlotError.invalidArgument("Statistical plot data must be bound observations, not an unbound graph coordinate") }
        guard (1...10_000_000).contains(maximumVertices) else { throw PlotError.invalidArgument("Statistical plots support 1...10000000 retained vertices") }
        let session = try plan.makeSession(maximumEvaluations: maximumEvaluations)
        var members: [PlotSeriesMember<StatisticalPlotGeometry>] = [], retained = 0
        for component in plan.components {
            try Task.checkCancellation()
            do {
                let value = try session.evaluate(path: component.path)
                guard let source = value.statisticalPlotValue else { throw PlotError.invalidArgument("This component is not a statistical plot descriptor") }
                let chart = try StatisticalPlotEvaluator.evaluate(source, options: options)
                let region = try StatisticalDataMarks.region(chart, maximumVertices: maximumVertices - retained)
                retained += region.polygons.reduce(0) { $0 + $1.count } + region.boundary.segments.reduce(0) { $0 + $1.count }
                members.append(.init(path: component.path.indices, geometry: .init(source: source, chart: chart, region: region)))
            } catch is CancellationError { throw CancellationError() }
            catch MathError.resourceLimit(let message) { throw MathError.resourceLimit(message) }
            catch {
                members.append(.init(path: component.path.indices,
                    componentError: .init(code: (error as? MathError)?.code ?? "statistical_plot_error", message: error.localizedDescription)))
            }
        }
        let result = PlotSeries(isList: plan.isList, members: members, evaluationCount: session.evaluationCount, diagnostics: plan.diagnostics)
        try result.validate()
        return result
    }

    /// Native colors, strokes, point marks and exports use the existing shared
    /// region renderer, preserving original component paths and actual errors.
    public static func regionSeries(_ series: PlotSeries<StatisticalPlotGeometry>) -> PlotSeries<Region2D> {
        .init(isList: series.isList, members: series.members.map {
            .init(path: $0.path, geometry: $0.geometry?.region, componentError: $0.componentError, diagnostics: $0.diagnostics)
        }, evaluationCount: series.evaluationCount, diagnostics: series.diagnostics)
    }
}
