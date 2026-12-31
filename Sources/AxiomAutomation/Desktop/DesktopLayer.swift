import Foundation
import AxiomDocument
import AxiomMath
import AxiomPlot

struct DesktopLayer: Encodable {
    let id: UUID
    var path: [Int] = []
    var dimension = 2
    var lines: [[Double]] = []
    var fills: [[Double]] = []
    var interior: [Double]?
    var vertices: [Double] = []
    var indices: [Int] = []
    var colors: [String]?
    var opacities: [Double]?
    var node: String?
    var label: String?
    var movable: Bool?
    var strict: Bool?

    mutating func add(_ curve: Curve2D) {
        lines += curve.segments.map { $0.flatMap { [$0.x,$0.y] } }
    }
    mutating func add(_ region: Region2D) {
        fills += region.polygons.map { $0.flatMap { [$0.x,$0.y] } }
        add(region.boundary)
    }
    mutating func add(_ curve: Curve3D) {
        dimension = 3
        lines += curve.segments.map { $0.flatMap { [$0.x,$0.y,$0.z] } }
    }
    mutating func add(_ mesh: Mesh3D) {
        dimension = 3
        vertices = mesh.vertices.flatMap { [$0.x,$0.y,$0.z] }
        indices = mesh.triangles.flatMap { [$0.a,$0.b,$0.c] }
    }
    mutating func add(_ value: SpatialPrimitiveRenderResult) throws {
        let layout = try PrimitivePlotLayout(value)
        if let curve = layout.curve2D { add(curve) }
        fills += layout.polygons2D.map { $0.flatMap { [$0.x,$0.y] } }
        if let curve = layout.curve3D { add(curve) }
        if let mesh = layout.mesh3D { add(mesh) }
    }

    static func plots(_ block: MathBlock, doc: WorkspaceDocument, viewport: PlotBounds2D, space: PlotBounds3D,
                      row: inout DesktopScene.Row) throws -> [DesktopLayer] {
        let source = block.source
        let dim = block.kind == .plot3D ? 3 : 2
        let prep = try WorkspaceStatisticalPlotter.prepare(source: source, document: doc)
        let engine = prep.engine
        let variableColors = !(block.style.colorExpression ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var output: [DesktopLayer] = []
        func append<G>(_ series: PlotSeries<G>, colors: @autoclosure () throws -> ResolvedPlotSeriesColors,
                       draw: (inout DesktopLayer,G) throws -> Void) throws {
            let palette = variableColors ? try colors() : nil
            row.notes += series.diagnostics + (palette?.diagnostics ?? [])
            for member in series.members {
                row.notes += member.diagnostics
                if let issue = member.componentError {
                    if series.members.count == 1 { throw issue }
                    row.notes.append("\(member.path) · " + issue.message); continue
                }
                guard let geometry = member.geometry else { continue }
                var layer = DesktopLayer(id: block.id, path: member.path, dimension: dim)
                if let style = palette?.members.first(where: { $0.path == member.path }) {
                    row.notes += style.diagnostics
                    if style.hiddenByColor { continue }
                    layer.colors = style.colors.map(\.hex)
                    layer.opacities = style.opacities
                }
                try draw(&layer,geometry)
                output.append(layer)
            }
        }
        let relation = WorkspacePlotter.relation(source)
        let inequality = relation.map { ["<","<=",">",">="].contains($0.op) } ?? false
        let strict = relation?.op == "<" || relation?.op == ">"
        if dim == 2 {
            row.interaction = try? WorkspacePlotInteractions.describe(blockID: block.id, in: doc, preparedEngine: engine)
        }
        if dim == 2, let plan = prep.statisticalPlan {
            let data = try WorkspaceStatisticalPlotter.series2D(plan: plan,
                options: StatisticalPlotOptions(configuration: block.statisticalPlot))
            row.chart = data.members.compactMap(\.geometry?.chart).first
            let series = WorkspaceStatisticalPlotter.regionSeries(data)
            try append(series, colors: PlotSeriesColorResolver.resolve(series: series, style: block.style, document: doc,
                preparedEngine: engine)) { $0.add($1) }
        } else if try block.plotKind == "primitive" || WorkspacePrimitivePlotter.matches(source: source, document: doc, preparedEngine: engine) {
            let series = try WorkspacePrimitivePlotter.evaluate(source: source, document: doc, dimension: dim,
                bounds2D: dim == 2 ? viewport : nil, preparedEngine: engine).series
            try append(series, colors: PlotSeriesColorResolver.resolve(series: series, style: block.style, document: doc,
                preparedEngine: engine)) { try $0.add($1) }
        } else if dim == 2 && inequality {
            let series = try WorkspacePlotter.regionSeries2D(source: source, document: doc, bounds: viewport,
                resolution: 64, preparedEngine: engine)
            try append(series, colors: PlotSeriesColorResolver.resolve(series: series, style: block.style, document: doc,
                preparedEngine: engine)) { $0.add($1); $0.strict = strict }
        } else if dim == 2 {
            let series = try WorkspacePlotter.curveSeries2D(source: source, document: doc, bounds: viewport,
                samples: 320, preparedEngine: engine)
            try append(series, colors: PlotSeriesColorResolver.resolve(series: series, style: block.style, document: doc,
                preparedEngine: engine)) { $0.add($1) }
        } else if block.plotKind == "curve" {
            let series = try WorkspacePlotter.curveSeries3D(source: source, document: doc, range: space.xMin...space.xMax,
                preparedEngine: engine)
            try append(series, colors: PlotSeriesColorResolver.resolve(series: series, style: block.style, document: doc,
                preparedEngine: engine)) { $0.add($1) }
        } else if inequality || block.plotKind == "region" {
            let series = try WorkspacePlotter.regionSeries3D(source: source, document: doc, bounds: space,
                resolution: 24, preparedEngine: engine)
            try append(series, colors: PlotSeriesColorResolver.resolve(series: series, style: block.style, document: doc,
                preparedEngine: engine)) {
                    $0.add($1.boundary); $0.strict = strict
                    $0.interior = $1.interiorSamples.flatMap { [$0.x,$0.y,$0.z] }
                }
        } else {
            let series = try WorkspacePlotter.meshSeries3D(source: source, document: doc, bounds: space,
                resolution: 40, preparedEngine: engine)
            try append(series, colors: PlotSeriesColorResolver.resolve(series: series, style: block.style, document: doc,
                preparedEngine: engine)) { $0.add($1) }
        }
        return output
    }
}
