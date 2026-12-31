import Foundation
import AxiomMath
import AxiomPlot
import AxiomDocument

public struct ResolvedPlotSeriesMemberColors: Codable, Sendable {
    public let path: [Int]
    public let colors: [MathColor]
    public let opacities: [Double]
    public let hiddenByColor: Bool
    public let diagnostics: [String]
}

public struct ResolvedPlotSeriesColors: Codable, Sendable {
    public let members: [ResolvedPlotSeriesMemberColors]
    public let diagnostics: [String]
    /// Actual shared-engine color evaluations across the complete family.
    public let evaluationCount: Int
}

/// Resolves the whole mathematical family once. Neither a missing geometry
/// nor a clipped sample changes the object index used by a color list.
public enum PlotSeriesColorResolver {
    public static func resolve(series: PlotSeries<SpatialPrimitiveRenderResult>, style: BlockStyle, document: WorkspaceDocument,
                               mathModules: [any MathFunctionModule] = [],
                               preparedEngine: MathEngine? = nil) throws -> ResolvedPlotSeriesColors {
        try resolve(series: series, style: style, document: document, mathModules: mathModules, preparedEngine: preparedEngine,
                    coordinates: { try PrimitivePlotLayout($0).coordinates })
    }
    public static func resolve(series: PlotSeries<Curve2D>, style: BlockStyle, document: WorkspaceDocument,
                               mathModules: [any MathFunctionModule] = [],
                               preparedEngine: MathEngine? = nil) throws -> ResolvedPlotSeriesColors {
        try resolve(series: series, style: style, document: document, mathModules: mathModules, preparedEngine: preparedEngine, coordinates: PlotColorResolver.coordinates)
    }
    public static func resolve(series: PlotSeries<Curve3D>, style: BlockStyle, document: WorkspaceDocument,
                               mathModules: [any MathFunctionModule] = [],
                               preparedEngine: MathEngine? = nil) throws -> ResolvedPlotSeriesColors {
        try resolve(series: series, style: style, document: document, mathModules: mathModules, preparedEngine: preparedEngine, coordinates: PlotColorResolver.coordinates)
    }
    public static func resolve(series: PlotSeries<Mesh3D>, style: BlockStyle, document: WorkspaceDocument,
                               mathModules: [any MathFunctionModule] = [],
                               preparedEngine: MathEngine? = nil) throws -> ResolvedPlotSeriesColors {
        try resolve(series: series, style: style, document: document, mathModules: mathModules, preparedEngine: preparedEngine, coordinates: PlotColorResolver.coordinates)
    }
    public static func resolve(series: PlotSeries<Region2D>, style: BlockStyle, document: WorkspaceDocument,
                               mathModules: [any MathFunctionModule] = [],
                               preparedEngine: MathEngine? = nil) throws -> ResolvedPlotSeriesColors {
        try resolve(series: series, style: style, document: document, mathModules: mathModules, preparedEngine: preparedEngine, coordinates: coordinates)
    }
    public static func resolve(series: PlotSeries<SpatialRegion>, style: BlockStyle, document: WorkspaceDocument,
                               mathModules: [any MathFunctionModule] = [],
                               preparedEngine: MathEngine? = nil) throws -> ResolvedPlotSeriesColors {
        try resolve(series: series, style: style, document: document, mathModules: mathModules, preparedEngine: preparedEngine, coordinates: coordinates)
    }

    public static func coordinates(for region: Region2D) throws -> [[String: Double]] {
        try PlotColorResolver.coordinates(for: region.boundary) + region.polygons.map { polygon in
            guard polygon.count >= 3 else { throw PlotError.invalidArgument("A region polygon requires at least three vertices") }
            return ["x": try mean(polygon.map(\.x)), "y": try mean(polygon.map(\.y))]
        }
    }
    public static func coordinates(for region: SpatialRegion) throws -> [[String: Double]] {
        let interior = try region.interiorSamples.map { point -> [String: Double] in
            guard point.isFinite else { throw PlotError.invalidArgument("Region color positions must be finite") }
            return ["x": point.x, "y": point.y, "z": point.z]
        }
        return try PlotColorResolver.coordinates(for: region.boundary) + interior
    }

    private static func mean(_ values: [Double]) throws -> Double {
        try Task.checkCancellation()
        guard !values.isEmpty, values.allSatisfy(\.isFinite), let low = values.min(), let high = values.max() else {
            throw PlotError.invalidArgument("Polygon color positions require finite vertices")
        }
        let scale = max(abs(low), abs(high))
        guard scale != 0 else { return 0 }
        let normalized = values.reduce(0.0) { $0 + ($1 / scale) / Double(values.count) }
        return min(high, max(low, scale * min(1, max(-1, normalized))))
    }

    private static func resolve<G: Codable & Sendable>(series: PlotSeries<G>, style: BlockStyle,
        document: WorkspaceDocument, mathModules: [any MathFunctionModule], preparedEngine: MathEngine?,
        coordinates: (G) throws -> [[String: Double]]) throws -> ResolvedPlotSeriesColors {
        try Task.checkCancellation(); try series.validate()
        guard style.lineWidth.isFinite, style.lineWidth > 0, style.opacity.isFinite,
              (0...1).contains(style.opacity) else { throw AutomationError.invalidArgument("Invalid plot color style") }
        let positions = try series.members.map { member in try member.geometry.map(coordinates) ?? [] }
        let total = positions.reduce(0) { $0 + $1.count }
        guard total <= 1_000_000 else { throw AutomationError.invalidArgument("A color family supports at most one million retained sample positions") }
        if (style.colorScope ?? .samples) == .samples {
            let all = try PlotColorResolver.resolve(style: style, document: document,
                coordinates: positions.flatMap { $0 }, mathModules: mathModules, preparedEngine: preparedEngine)
            var offset = 0
            let members = series.members.enumerated().map { index, member in
                let count = positions[index].count
                defer { offset += count }
                return ResolvedPlotSeriesMemberColors(path: member.path,
                    colors: Array(all.colors[offset..<(offset + count)]),
                    opacities: Array(all.opacities[offset..<(offset + count)]), hiddenByColor: false, diagnostics: [])
            }
            return .init(members: members, diagnostics: all.diagnostics, evaluationCount: all.evaluationCount)
        }

        guard !series.members.isEmpty else { return .init(members: [], diagnostics: [], evaluationCount: 0) }
        let source = (style.colorExpression ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var palette: [MathColor] = [], opacities: [Double] = [], broadcast = false, evaluations = 0
        if source.isEmpty {
            let fixed = try PlotColorResolver.resolve(style: style, document: document, coordinates: [[:]], mathModules: mathModules, preparedEngine: preparedEngine)
            palette = fixed.colors; opacities = fixed.opacities; broadcast = true
        } else {
            guard source.utf8.count <= 65_536 else { throw AutomationError.invalidArgument("Color formulas are limited to 65536 UTF-8 bytes") }
            let engine = try preparedEngine ?? WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
            let value = try engine.evaluate(source); evaluations = 1
            if let color = value.colorValue { palette = [color]; broadcast = true }
            else if let list = value.listValue {
                guard list.count <= 100_000 else { throw AutomationError.invalidArgument("An object color list supports at most 100000 colors") }
                palette = try list.map { value in
                    guard let color = value.colorValue else { throw AutomationError.invalidArgument("Every object color-list entry must be a typed color") }
                    return color
                }
            } else { throw AutomationError.invalidArgument("An object color formula must return a typed color or color list") }
            opacities = palette.map { style.opacity * $0.alpha }
        }
        var diagnostics: [String] = []
        if palette.contains(where: \.wasInputClamped) { diagnostics.append("Object color inputs were clamped to documented component ranges; original inputs remain available.") }
        if palette.contains(where: \.wasHueWrapped) { diagnostics.append("Object color hues use degrees modulo 360, independently of the document angle mode.") }
        if palette.contains(where: \.wasGamutClipped) { diagnostics.append("Object colors outside sRGB were channel-clipped; their extended values remain available.") }
        if !broadcast, palette.count > series.members.count {
            diagnostics.append("\(palette.count - series.members.count) object colors have no matching mathematical object and are not drawn.")
        }
        let members = series.members.enumerated().map { index, member in
            let colorIndex = broadcast ? 0 : index
            guard palette.indices.contains(colorIndex) else {
                return ResolvedPlotSeriesMemberColors(path: member.path, colors: [], opacities: [], hiddenByColor: true,
                    diagnostics: ["No object color matches component \(member.path); its mathematical geometry remains in the result but is hidden for this style."])
            }
            return ResolvedPlotSeriesMemberColors(path: member.path,
                colors: Array(repeating: palette[colorIndex], count: positions[index].count),
                opacities: Array(repeating: opacities[colorIndex], count: positions[index].count), hiddenByColor: false, diagnostics: [])
        }
        return .init(members: members, diagnostics: diagnostics, evaluationCount: evaluations)
    }
}
