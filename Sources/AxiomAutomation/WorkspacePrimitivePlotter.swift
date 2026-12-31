import Foundation
import AxiomMath
import AxiomPlot
import AxiomDocument

public struct PrimitiveValueRecord: Codable, Sendable {
    public let path: [Int]
    public let value: MathValue
}

public struct PrimitivePlotResult: Codable, Sendable {
    public let source: String
    public let series: PlotSeries<SpatialPrimitiveRenderResult>
    /// Exact source values remain accessible even when a renderer cannot
    /// represent their coordinates in its finite floating-point range.
    public let values: [PrimitiveValueRecord]
}

/// A common retained-vertex order for all primitive consumers. A point becomes
/// a one-point curve for drawing; it does not gain a fabricated parameter.
public struct PrimitivePlotLayout: Sendable {
    public let curve2D: Curve2D?
    public let polygons2D: [[Point2D]]
    public let curve3D: Curve3D?
    public let mesh3D: Mesh3D?
    public let coordinates: [[String: Double]]

    public init(_ result: SpatialPrimitiveRenderResult) throws {
        if result.dimension == 2 {
            guard result.curve3D == nil, result.mesh3D == nil, result.point3D == nil else { throw PlotError.invalidArgument("2D primitive contains spatial geometry") }
            let curve = result.curve2D ?? result.region2D?.boundary ?? result.point2D.map { Curve2D(segments: [[$0]], evaluationCount: 0) } ?? Curve2D(segments: [], evaluationCount: 0)
            let polygons = result.region2D?.polygons ?? []
            let region = Region2D(polygons: polygons, boundary: curve, evaluationCount: 0, warnings: result.warnings)
            curve2D = curve; polygons2D = polygons; curve3D = nil; mesh3D = nil
            coordinates = try PlotSeriesColorResolver.coordinates(for: region)
        } else if result.dimension == 3 {
            guard result.curve2D == nil, result.region2D == nil, result.point2D == nil else { throw PlotError.invalidArgument("3D primitive contains planar geometry") }
            let curve = result.curve3D ?? result.point3D.map { Curve3D(segments: [[$0]], evaluationCount: 0) }
            curve2D = nil; polygons2D = []; curve3D = curve; mesh3D = result.mesh3D
            let curvePositions = try curve.map { try PlotColorResolver.coordinates(for: $0) } ?? []
            let meshPositions = try result.mesh3D.map { try PlotColorResolver.coordinates(for: $0) } ?? []
            coordinates = curvePositions + meshPositions
        } else { throw PlotError.invalidArgument("Primitive dimension must be two or three") }
        if coordinates.isEmpty {
            guard result.dimension == 2, result.curve2D?.segments.isEmpty == true, let bounds = result.viewportBounds2D else {
                throw PlotError.invalidArgument("A rendered primitive requires actual geometry or an explicitly empty viewport intersection")
            }
            try bounds.validate()
        }
    }
}

public enum WorkspacePrimitivePlotter {
    /// Inspect structural types, not trial coordinate samples. Point-only
    /// inputs retain the existing curve API; mixed point/primitive families
    /// use the primitive route. Unknown or variable-dependent forms can still
    /// use an explicit primitive request and receive their actual diagnostic.
    public static func matches(source: String, document: WorkspaceDocument,
                               mathModules: [any MathFunctionModule] = [], preparedEngine: MathEngine? = nil) throws -> Bool {
        guard WorkspacePlotter.relation(source) == nil else { return false }
        let engine = try preparedEngine ?? WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        if case .call("polyline", _) = try engine.parse(source), !engine.functionNames.contains("polyline") { return false }
        let plan = try engine.componentPlan(source, independentVariables: Set(WorkspacePlotter.coordinateNames3D + ["t", "u", "v"]))
        let known: [MathComponentValueKind] = [.point2D, .point3D, .spatial2D, .spatial3D, .angle2D]
        return plan.independentSymbols.isEmpty && plan.components.allSatisfy { known.contains($0.valueKind) }
            && plan.components.contains { $0.valueKind == .spatial2D || $0.valueKind == .spatial3D || $0.valueKind == .angle2D }
    }

    public static func evaluate(source: String, document: WorkspaceDocument, dimension: Int? = nil, bounds2D: PlotBounds2D? = nil,
        options: SpatialPrimitiveRenderOptions = .init(), mathModules: [any MathFunctionModule] = [],
        maximumComponents: Int = 1024, maximumVertices: Int = 1_000_000, preparedEngine: MathEngine? = nil) throws -> PrimitivePlotResult {
        try options.validate()
        try bounds2D?.validate()
        guard dimension == nil || dimension == 2 || dimension == 3 else { throw PlotError.invalidArgument("Primitive dimension must be two or three") }
        guard (1...1024).contains(maximumComponents), (1...10_000_000).contains(maximumVertices) else { throw PlotError.invalidArgument("Primitive limits require 1...1024 components and 1...10000000 retained vertices") }
        let engine = try preparedEngine ?? WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        let plan = try engine.componentPlan(source, independentVariables: [], maximumComponents: maximumComponents)
        let session = try plan.makeSession(maximumEvaluations: maximumComponents)
        var members: [PlotSeriesMember<SpatialPrimitiveRenderResult>] = [], values: [PrimitiveValueRecord] = []
        var retained = 0
        for component in plan.components {
            try Task.checkCancellation()
            do {
                let value = try session.evaluate(path: component.path)
                values.append(.init(path: component.path.indices, value: value))
                let rendered: SpatialPrimitiveRenderResult
                if let primitive = value.spatialValue { rendered = try SpatialPrimitiveGeometry.render(primitive, options: options) }
                else if let geometry = value.geometryValue {
                    let settings = document.settings
                    rendered = try PlanarPrimitiveGeometry.render(geometry, bounds: bounds2D ?? PlotBounds2D(xMin: settings.xMin, xMax: settings.xMax, yMin: settings.yMin, yMax: settings.yMax))
                }
                else if let point = value.pointValue {
                    let coordinates = try point.coordinates.map { try $0.requireReal() }
                    if point.dimension == 2 { rendered = .init(dimension: 2, point2D: .init(x: coordinates[0], y: coordinates[1])) }
                    else { rendered = .init(dimension: 3, point3D: .init(x: coordinates[0], y: coordinates[1], z: coordinates[2])) }
                } else { throw PlotError.invalidArgument("Primitive plots require points or typed planar/spatial geometry objects") }
                guard dimension == nil || dimension == rendered.dimension else { throw PlotError.invalidArgument("This primitive has dimension \(rendered.dimension), outside the requested \(dimension!)D graph") }
                let layout = try PrimitivePlotLayout(rendered)
                retained += layout.coordinates.count
                guard retained <= maximumVertices else { throw MathError.resourceLimit("The primitive family exceeds its retained-vertex budget") }
                members.append(.init(path: component.path.indices, geometry: rendered))
            } catch is CancellationError { throw CancellationError() }
            catch MathError.resourceLimit(let message) { throw MathError.resourceLimit(message) }
            catch {
                members.append(.init(path: component.path.indices,
                    componentError: .init(code: (error as? MathError)?.code ?? "primitive_error", message: error.localizedDescription)))
            }
        }
        let series = PlotSeries(isList: plan.isList, members: members, evaluationCount: session.evaluationCount, diagnostics: plan.diagnostics)
        try series.validate()
        return .init(source: source, series: series, values: values)
    }
}

extension AutomationService {
    func primitivePlotOperation(_ arguments: [String: JSONValue], preparedEngine: MathEngine? = nil) throws -> JSONValue {
        let dimension = try arguments["dimension"].map { _ in try arguments.integer("dimension", range: 2...3) }
        let options = try arguments["options"].map { try $0.decode(SpatialPrimitiveRenderOptions.self) } ?? .init()
        let bounds = try arguments["bounds"].map { _ in try bounds2D(arguments) }
        return try .from(WorkspacePrimitivePlotter.evaluate(source: arguments.string("expression"), document: workspace(arguments),
            dimension: dimension, bounds2D: bounds, options: options, mathModules: mathModules,
            maximumComponents: arguments.integer("maximumComponents", default: 1024, range: 1...1024),
            maximumVertices: arguments.integer("maximumVertices", default: 1_000_000, range: 1...10_000_000), preparedEngine: preparedEngine))
    }
}
