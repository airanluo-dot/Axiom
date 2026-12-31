import Foundation
import AxiomMath
import AxiomPlot
import AxiomDocument
import AxiomAutomation

/// A mathematical list position remains distinct even when its coordinates,
/// color or title happen to match another member of the same document block.
struct NativePlotMemberID: Hashable, Sendable {
    let blockID: UUID
    let path: [Int]

    init(blockID: UUID, path: [Int] = []) {
        self.blockID = blockID
        self.path = path
    }

    static func componentLabel(_ path: [Int]) -> String {
        path.isEmpty ? "" : "分量 [" + path.map(String.init).joined(separator: ", ") + "]"
    }

    func label(title: String) -> String {
        let suffix = Self.componentLabel(path)
        return suffix.isEmpty ? title : title + " · " + suffix
    }
}

struct NativeColoredPlotMember<Geometry: Codable & Sendable>: Sendable {
    let path: [Int]
    let geometry: Geometry
    let colors: NativePlotColorMapping
}

/// Only displayable members appear here. Their original paths are retained;
/// the shared PlotSeries still contains all empty, failed and color-hidden
/// members. Each omitted display member contributes its actual diagnostic.
struct NativeColoredPlotSeries<Geometry: Codable & Sendable>: Sendable {
    let isList: Bool
    let visibleMembers: [NativeColoredPlotMember<Geometry>]
    let diagnostics: [String]
}

enum NativePlotSeriesColors {
    static func curve2D(_ series: PlotSeries<Curve2D>, style: BlockStyle,
                        document: WorkspaceDocument, preparedEngine: MathEngine? = nil) throws -> NativeColoredPlotSeries<Curve2D> {
        try series.validate()
        let colors = try PlotSeriesColorResolver.resolve(series: series, style: style, document: document, preparedEngine: preparedEngine)
        return try assemble(series, colors: colors, layout: { ($0.segments.map(\.count), 0) }, warnings: { $0.warnings })
    }

    static func region2D(_ series: PlotSeries<Region2D>, style: BlockStyle,
                         document: WorkspaceDocument, preparedEngine: MathEngine? = nil) throws -> NativeColoredPlotSeries<Region2D> {
        try series.validate()
        let colors = try PlotSeriesColorResolver.resolve(series: series, style: style, document: document, preparedEngine: preparedEngine)
        return try assemble(series, colors: colors,
            layout: { ($0.boundary.segments.map(\.count), $0.polygons.count) }, warnings: { $0.warnings + $0.boundary.warnings })
    }

    static func curve3D(_ series: PlotSeries<Curve3D>, style: BlockStyle,
                        document: WorkspaceDocument, preparedEngine: MathEngine? = nil) throws -> NativeColoredPlotSeries<Curve3D> {
        try series.validate()
        let colors = try PlotSeriesColorResolver.resolve(series: series, style: style, document: document, preparedEngine: preparedEngine)
        return try assemble(series, colors: colors, layout: { ($0.segments.map(\.count), 0) }, warnings: { $0.warnings })
    }

    static func mesh3D(_ series: PlotSeries<Mesh3D>, style: BlockStyle,
                       document: WorkspaceDocument, preparedEngine: MathEngine? = nil) throws -> NativeColoredPlotSeries<Mesh3D> {
        try series.validate()
        let colors = try PlotSeriesColorResolver.resolve(series: series, style: style, document: document, preparedEngine: preparedEngine)
        return try assemble(series, colors: colors, layout: { ([$0.vertices.count], 0) }, warnings: { $0.warnings })
    }

    static func region3D(_ series: PlotSeries<SpatialRegion>, style: BlockStyle,
                         document: WorkspaceDocument, preparedEngine: MathEngine? = nil) throws -> NativeColoredPlotSeries<SpatialRegion> {
        try series.validate()
        let colors = try PlotSeriesColorResolver.resolve(series: series, style: style, document: document, preparedEngine: preparedEngine)
        return try assemble(series, colors: colors,
            layout: { ([$0.boundary.vertices.count], $0.interiorSamples.count) }, warnings: { $0.warnings + $0.boundary.warnings })
    }

    /// Color evaluation is shared. This bridge only validates member identity
    /// and restores the display buffers' original segment/vertex topology.
    static func assemble<Geometry: Codable & Sendable>(_ series: PlotSeries<Geometry>, colors: ResolvedPlotSeriesColors,
                                   layout: (Geometry) throws -> ([Int], Int),
                                   warnings: (Geometry) -> [String]) throws -> NativeColoredPlotSeries<Geometry> {
        try series.validate()
        guard colors.members.count == series.members.count else {
            throw PlotError.invalidArgument("Series color results must preserve every mathematical component")
        }
        var visible: [NativeColoredPlotMember<Geometry>] = []
        var diagnostics = series.diagnostics + colors.diagnostics
        for index in series.members.indices {
            try Task.checkCancellation()
            let member = series.members[index], palette = colors.members[index]
            guard member.path == palette.path else {
                throw PlotError.invalidArgument("Series color results changed a mathematical component's identity or order")
            }
            let prefix = NativePlotMemberID.componentLabel(member.path)
            func annotated(_ message: String) -> String { prefix.isEmpty ? message : prefix + "：" + message }
            diagnostics += (member.diagnostics + palette.diagnostics).map(annotated)
            if let failure = member.componentError {
                diagnostics.append(annotated(failure.message))
            }
            guard let geometry = member.geometry else {
                guard palette.colors.isEmpty, palette.opacities.isEmpty else {
                    throw PlotError.invalidArgument("A component without sampled geometry cannot acquire invented vertex colors")
                }
                continue
            }
            diagnostics += warnings(geometry).map(annotated)
            if palette.hiddenByColor {
                if palette.diagnostics.isEmpty {
                    diagnostics.append(annotated("颜色列表没有对应项目；计算结果保留，此图形未显示。"))
                }
                continue
            }
            let (groups, additional) = try layout(geometry)
            let mapping = try NativePlotColors.mapping(colors: palette.colors, opacities: palette.opacities,
                groupCounts: groups, additionalCount: additional, diagnostics: palette.diagnostics)
            visible.append(NativeColoredPlotMember(path: member.path, geometry: geometry, colors: mapping))
        }
        var seen = Set<String>()
        diagnostics = diagnostics.filter { !$0.isEmpty && seen.insert($0).inserted }
        return NativeColoredPlotSeries(isList: series.isList, visibleMembers: visible, diagnostics: diagnostics)
    }
}
