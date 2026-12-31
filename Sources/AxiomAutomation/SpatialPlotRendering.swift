import Foundation
import AxiomMath
import AxiomDocument
import AxiomPlot

/// Actual world geometry and original sample palettes consumed by the native
/// PDF/PNG isometric renderer. Projection, lighting and rasterization follow
/// only after this preparation; a portable result is not native pixel evidence.
struct SpatialPlotScene3D: Sendable {
    let curves: [(curve: Curve3D, palette: ResolvedPlotSeriesMemberColors)]
    let surfaces: [(mesh: Mesh3D, interior: [Point3D], palette: ResolvedPlotSeriesMemberColors)]
}

/// One lazily evaluated snapshot per PDF or PNG export. Pure text and
/// image documents must not execute unrelated mathematical definitions.
struct PlotExportContext {
    let document: WorkspaceDocument
    let mathModules: [any MathFunctionModule]
    private var captured: Result<MathEngine, Error>?

    init(document: WorkspaceDocument, mathModules: [any MathFunctionModule]) {
        self.document = document
        self.mathModules = mathModules
    }

    mutating func engine() throws -> MathEngine {
        try Task.checkCancellation()
        if let captured { return try captured.get() }
        let result = Result { try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0 }
        captured = result
        return try result.get()
    }
}

enum SpatialPlotRendering {
    static func scene(_ block: MathBlock, document: WorkspaceDocument,
                      bounds: PlotBounds3D, mathModules: [any MathFunctionModule] = [],
                      curveSamples: Int = 512, meshResolution: Int = 40,
                      regionResolution: Int = 24, preparedEngine: MathEngine? = nil) throws -> SpatialPlotScene3D {
        try bounds.validate()
        var curves: [(curve: Curve3D, palette: ResolvedPlotSeriesMemberColors)] = []
        var surfaces: [(mesh: Mesh3D, interior: [Point3D], palette: ResolvedPlotSeriesMemberColors)] = []
        try Task.checkCancellation()
        let engine = try preparedEngine ?? WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        let primitive = block.plotKind == "primitive" ? true : try WorkspacePrimitivePlotter.matches(source: block.source, document: document, mathModules: mathModules, preparedEngine: engine)
        if primitive {
            let result = try WorkspacePrimitivePlotter.evaluate(source: block.source, document: document, dimension: 3, mathModules: mathModules, preparedEngine: engine)
            let colors = try PlotSeriesColorResolver.resolve(series: result.series, style: block.style, document: document, mathModules: mathModules, preparedEngine: engine)
            for (member, palette) in zip(result.series.members, colors.members) {
                guard let geometry = member.geometry, !palette.hiddenByColor else { continue }
                let layout = try PrimitivePlotLayout(geometry)
                let curveCount = layout.curve3D?.segments.reduce(0, { $0 + $1.count }) ?? 0
                let meshCount = layout.mesh3D?.vertices.count ?? 0
                guard palette.colors.count == curveCount + meshCount, palette.opacities.count == curveCount + meshCount else { throw AutomationError.invalidArgument("Primitive colors do not match retained geometry") }
                func part(_ range: Range<Int>) -> ResolvedPlotSeriesMemberColors {
                    .init(path: member.path, colors: Array(palette.colors[range]), opacities: Array(palette.opacities[range]), hiddenByColor: false, diagnostics: palette.diagnostics)
                }
                if let curve = layout.curve3D { curves.append((curve, part(0..<curveCount))) }
                if let mesh = layout.mesh3D { surfaces.append((mesh, [], part(curveCount..<(curveCount + meshCount)))) }
            }
        } else if block.plotKind == "curve" {
            let family = try WorkspacePlotter.curveSeries3D(source: block.source, document: document, range: bounds.xMin...bounds.xMax, samples: curveSamples, mathModules: mathModules, preparedEngine: engine)
            let colors = try PlotSeriesColorResolver.resolve(series: family, style: block.style, document: document, mathModules: mathModules, preparedEngine: engine)
            for (member, palette) in zip(family.members, colors.members) {
                if let curve = member.geometry, !palette.hiddenByColor { curves.append((curve, palette)) }
            }
        } else if let relation = WorkspacePlotter.relation(block.source), ["<","<=",">",">="].contains(relation.op) {
            let family = try WorkspacePlotter.regionSeries3D(source: block.source, document: document, bounds: bounds, resolution: regionResolution, mathModules: mathModules, preparedEngine: engine)
            let colors = try PlotSeriesColorResolver.resolve(series: family, style: block.style, document: document, mathModules: mathModules, preparedEngine: engine)
            for (member, palette) in zip(family.members, colors.members) {
                if let region = member.geometry, !palette.hiddenByColor { surfaces.append((region.boundary, region.interiorSamples, palette)) }
            }
        } else {
            let family = try WorkspacePlotter.meshSeries3D(source: block.source, document: document, bounds: bounds, resolution: meshResolution, mathModules: mathModules, preparedEngine: engine)
            let colors = try PlotSeriesColorResolver.resolve(series: family, style: block.style, document: document, mathModules: mathModules, preparedEngine: engine)
            for (member, palette) in zip(family.members, colors.members) {
                if let mesh = member.geometry, !palette.hiddenByColor { surfaces.append((mesh, [], palette)) }
            }
        }

        return .init(curves: curves, surfaces: surfaces)
    }
}
