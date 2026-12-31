import Foundation
import AxiomMath
import AxiomDocument
import AxiomPlot

public struct ResolvedPlotColors: Codable, Sendable {
    public let colors: [MathColor]
    /// Final opacity, including style.opacity and any fixed #RRGGBBAA alpha.
    public let opacities: [Double]
    public let diagnostics: [String]
    public let evaluationCount: Int
}

/// Native drawing, exports and machine tools all use this color evaluator.
/// Coordinates and optional parameter bindings come from the same retained
/// sample. Parameters are never inferred by inverting an x/y/z position.
public enum PlotColorResolver {
    public static func coordinates(for curve: Curve2D) throws -> [[String: Double]] {
        try curve.validateParameters()
        var result: [[String: Double]] = []
        for (segmentIndex, segment) in curve.segments.enumerated() {
            for (vertexIndex, point) in segment.enumerated() {
                let parameter = curve.parameters?[segmentIndex][vertexIndex]
                result.append(try coordinates(["x": point.x, "y": point.y], parameter: parameter))
            }
        }
        return result
    }

    public static func coordinates(for curve: Curve3D) throws -> [[String: Double]] {
        try curve.validateParameters()
        var result: [[String: Double]] = []
        for (segmentIndex, segment) in curve.segments.enumerated() {
            for (vertexIndex, point) in segment.enumerated() {
                let parameter = curve.parameters?[segmentIndex][vertexIndex]
                result.append(try coordinates(["x": point.x, "y": point.y, "z": point.z], parameter: parameter))
            }
        }
        return result
    }

    public static func coordinates(for mesh: Mesh3D) throws -> [[String: Double]] {
        try mesh.validateParameters()
        var result: [[String: Double]] = []
        result.reserveCapacity(mesh.vertices.count)
        for (index, point) in mesh.vertices.enumerated() {
            result.append(try coordinates(["x": point.x, "y": point.y, "z": point.z], parameter: mesh.parameters?[index]))
        }
        return result
    }

    private static func coordinates(_ position: [String: Double], parameter: PlotSampleParameters?) throws -> [String: Double] {
        try Task.checkCancellation()
        guard position.values.allSatisfy(\.isFinite) else { throw AutomationError.invalidArgument("Color source positions must be finite") }
        var result = position
        if let parameter {
            for (name, value) in try parameter.bindings() { result[name] = value }
        }
        return result
    }

    public static func resolve(style: BlockStyle, document: WorkspaceDocument,
                               coordinates: [[String: Double]], mathModules: [any MathFunctionModule] = [],
                               preparedEngine: MathEngine? = nil) throws -> ResolvedPlotColors {
        guard style.lineWidth.isFinite, style.lineWidth > 0, style.opacity.isFinite, (0...1).contains(style.opacity), coordinates.count <= 1_000_000 else {
            throw AutomationError.invalidArgument("Color rendering requires valid width/opacity and at most one million coordinate samples")
        }
        let positions = try coordinates.map { try WorkspaceEvaluator.canonicalVariables($0) }
        guard positions.allSatisfy({ $0.values.allSatisfy(\.isFinite) }) else {
            throw AutomationError.invalidArgument("Color coordinates must be finite")
        }
        let source = (style.colorExpression ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if source.isEmpty {
            let fixed = try PlotRendering.RenderColor(style)
            let color = try MathColor(space: .rgb, components: [fixed.red * 255, fixed.green * 255, fixed.blue * 255])
            return .init(colors: Array(repeating: color, count: positions.count),
                         opacities: Array(repeating: fixed.alpha, count: positions.count), diagnostics: [], evaluationCount: 0)
        }
        guard source.utf8.count <= 65_536 else { throw AutomationError.invalidArgument("Color formulas are limited to 65536 UTF-8 bytes") }
        // A retained geometry and its colors must observe the same evaluated
        // definitions. The caller supplies that workspace engine when available.
        let engine = try preparedEngine ?? WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        let expression = try engine.parse(source)
        guard !positions.isEmpty else { return .init(colors: [], opacities: [], diagnostics: [], evaluationCount: 0) }
        let coordinateNames = Set(positions.flatMap { $0.keys })
        var functions = Set<String>()
        func usesCoordinates(_ expression: MathExpression) -> Bool {
            switch expression {
            case .number, .real: return false
            case .symbol(let name): return coordinateNames.contains(MathEngine.canonicalIdentifier(name))
            case .unary(_, let value): return usesCoordinates(value)
            case .binary(_, let lhs, let rhs): return usesCoordinates(lhs) || usesCoordinates(rhs)
            case .list(let values): return values.contains(where: usesCoordinates)
            case .piecewise(let branches, let otherwise):
                return branches.contains { usesCoordinates($0.condition) || usesCoordinates($0.value) } || (otherwise.map(usesCoordinates) ?? false)
            case .call(let name, let arguments):
                if arguments.contains(where: usesCoordinates) { return true }
                if functions.insert(name).inserted, let function = engine.userFunctions[name] { return usesCoordinates(function.expression) }
                return false
            }
        }
        let dependent = usesCoordinates(expression)
        var colors: [MathColor] = [], evaluations = 0, inspectedValues = 0
        func selectedColor(_ value: MathValue, index: Int) throws -> MathColor {
            inspectedValues += value.listValue?.count ?? 1
            guard inspectedValues <= 2_000_000 else { throw AutomationError.invalidArgument("Color-list evaluation exceeded two million inspected values; use a scalar coordinate color formula") }
            if let color = value.colorValue { return color }
            if let list = value.listValue {
                guard list.count == 1 || list.count == positions.count else {
                    throw AutomationError.invalidArgument("A color list must contain one color or exactly one color per requested coordinate")
                }
                guard let color = list[list.count == 1 ? 0 : index].colorValue else { throw AutomationError.invalidArgument("Every color-list entry must be a color value") }
                return color
            }
            throw AutomationError.invalidArgument("A color formula must return a color or color list")
        }
        if dependent {
            colors.reserveCapacity(positions.count)
            for (index, position) in positions.enumerated() {
                try Task.checkCancellation()
                let value = try engine.evaluate(expression, variables: position)
                evaluations += 1
                colors.append(try selectedColor(value, index: index))
            }
        } else {
            let value = try engine.evaluate(expression)
            evaluations = 1
            if let color = value.colorValue { colors = Array(repeating: color, count: positions.count) }
            else {
                guard let list = value.listValue, list.count == 1 || list.count == positions.count else {
                    throw AutomationError.invalidArgument("A color formula must yield a color, a one-color list, or a list matching the coordinate count")
                }
                let decoded = try list.map { value -> MathColor in
                    guard let color = value.colorValue else { throw AutomationError.invalidArgument("Every color-list entry must be a color value") }
                    return color
                }
                colors = decoded.count == 1 ? Array(repeating: decoded[0], count: positions.count) : decoded
            }
        }
        var notes: [String] = []
        if colors.contains(where: \.wasInputClamped) { notes.append("Color inputs outside the documented component ranges were clamped; original inputs remain in the color values.") }
        if colors.contains(where: \.wasHueWrapped) { notes.append("Color hues use degrees and wrap modulo 360, independently of the document angle mode.") }
        if colors.contains(where: \.wasGamutClipped) { notes.append("Colors outside the sRGB display gamut were channel-clipped; extended values remain available in the structured result.") }
        return .init(colors: colors, opacities: colors.map { style.opacity * $0.alpha }, diagnostics: notes, evaluationCount: evaluations)
    }
}

extension AutomationService {
    func plotColorsOperation(_ arguments: [String: JSONValue]) throws -> JSONValue {
        var context = arguments
        if arguments["document"] == nil, let path = arguments["path"] {
            guard let text = path.stringValue else { throw AutomationError.invalidArgument("path must be a string") }
            context["document"] = try .from(DocumentStore().load(from: resolvedURL(text)))
        }
        let document = try workspace(context)
        let style: BlockStyle
        if let value = arguments["style"] { style = try value.decode(BlockStyle.self) }
        else if let id = arguments["blockID"]?.stringValue {
            guard let block = document.blocks.first(where: { $0.id.uuidString.lowercased() == id.lowercased() }) else { throw AutomationError.invalidArgument("The color blockID was not found") }
            style = block.style
        } else { throw AutomationError.invalidArgument("plot.colors requires style or a document blockID") }
        let inputKeys = ["coordinates", "curve2D", "curve3D", "mesh3D", "curveSeries2D", "regionSeries2D", "curveSeries3D", "meshSeries3D", "regionSeries3D", "primitiveSeries"].filter { arguments[$0] != nil }
        guard inputKeys.count == 1 else {
            throw AutomationError.invalidArgument("plot.colors requires exactly one coordinate, geometry, or typed plot-series input")
        }
        switch inputKeys[0] {
        case "primitiveSeries": return try .from(PlotSeriesColorResolver.resolve(series: arguments["primitiveSeries"]!.decode(PlotSeries<SpatialPrimitiveRenderResult>.self), style: style, document: document, mathModules: mathModules))
        case "curveSeries2D": return try .from(PlotSeriesColorResolver.resolve(series: arguments["curveSeries2D"]!.decode(PlotSeries<Curve2D>.self), style: style, document: document, mathModules: mathModules))
        case "regionSeries2D": return try .from(PlotSeriesColorResolver.resolve(series: arguments["regionSeries2D"]!.decode(PlotSeries<Region2D>.self), style: style, document: document, mathModules: mathModules))
        case "curveSeries3D": return try .from(PlotSeriesColorResolver.resolve(series: arguments["curveSeries3D"]!.decode(PlotSeries<Curve3D>.self), style: style, document: document, mathModules: mathModules))
        case "meshSeries3D": return try .from(PlotSeriesColorResolver.resolve(series: arguments["meshSeries3D"]!.decode(PlotSeries<Mesh3D>.self), style: style, document: document, mathModules: mathModules))
        case "regionSeries3D": return try .from(PlotSeriesColorResolver.resolve(series: arguments["regionSeries3D"]!.decode(PlotSeries<SpatialRegion>.self), style: style, document: document, mathModules: mathModules))
        default: break
        }
        guard (style.colorScope ?? .samples) == .samples else {
            throw AutomationError.invalidArgument("Object colors require a typed plot-series input so object identities are explicit")
        }
        let coordinates: [[String: Double]]
        switch inputKeys[0] {
        case "curve2D": coordinates = try PlotColorResolver.coordinates(for: arguments["curve2D"]!.decode(Curve2D.self))
        case "curve3D": coordinates = try PlotColorResolver.coordinates(for: arguments["curve3D"]!.decode(Curve3D.self))
        case "mesh3D": coordinates = try PlotColorResolver.coordinates(for: arguments["mesh3D"]!.decode(Mesh3D.self))
        default:
            guard let points = arguments["coordinates"]?.arrayValue else { throw AutomationError.invalidArgument("coordinates must be an array of finite named coordinate objects") }
            coordinates = try points.map { point -> [String: Double] in
                guard let values = point.objectValue else { throw AutomationError.invalidArgument("Each coordinate must be an object") }
                return try values.mapValues { value in
                    guard let number = value.numberValue, number.isFinite else { throw AutomationError.invalidArgument("Coordinate values must be finite numbers") }
                    return number
                }
            }
        }
        return try .from(PlotColorResolver.resolve(style: style, document: document, coordinates: coordinates, mathModules: mathModules))
    }
}
