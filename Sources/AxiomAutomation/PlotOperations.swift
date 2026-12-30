import Foundation
import AxiomMath
import AxiomPlot
import AxiomGeometry
import AxiomDocument

extension AutomationService {
    func workspace(_ a: [String: JSONValue]) throws -> WorkspaceDocument {
        var document = try a["document"]?.decode(WorkspaceDocument.self).validated() ?? WorkspaceDocument()
        let variables = try WorkspaceEvaluator.canonicalVariables(a.variables())
        for (name, value) in variables {
            for key in Array(document.variables.keys) where MathEngine.canonicalIdentifier(key) == name { document.variables.removeValue(forKey: key) }
            document.variables[name] = value
        }
        document.blocks.removeAll { block in
            guard let definition = WorkspaceEvaluator.definition(block), definition.parameters == nil else { return false }
            return variables[definition.name] != nil
        }
        for index in document.blocks.indices {
            if let slider = document.blocks[index].slider, let value = variables[MathEngine.canonicalIdentifier(slider.variable)] { document.blocks[index].slider?.value = value }
        }
        if a["angleMode"] != nil { document.settings.angleMode = try a.string("angleMode") }
        var functions: [UserFunctionSource] = []
        if let input = a["functions"] {
            guard let array = input.arrayValue else { throw AutomationError.invalidArgument("functions must be an array") }
            functions += try array.map { try $0.decode(UserFunctionSource.self) }
        }
        if let input = a["plugins"] {
            guard let array = input.arrayValue else { throw AutomationError.invalidArgument("plugins must be an array") }
            for plugin in array { functions += try plugin.decode(FunctionPluginManifest.self).validatedFunctions() }
        }
        let names = Set(try functions.map { try MathEngine.validatedIdentifier($0.name) })
        guard names.count == functions.count else { throw AutomationError.invalidArgument("Duplicate supplied function definition") }
        document.blocks.removeAll { block in
            guard let definition = WorkspaceEvaluator.definition(block), definition.parameters != nil else { return false }
            return names.contains(definition.name)
        }
        document.blocks += functions.map { MathBlock(source: "\($0.name)(\($0.parameters.joined(separator: ",")))=\($0.expression)") }
        return try document.validated()
    }
    func bounds2D(_ a: [String: JSONValue]) throws -> PlotBounds2D {
        let b = a["bounds"]?.objectValue ?? a
        return PlotBounds2D(xMin: try b.number("xMin", default: -10), xMax: try b.number("xMax", default: 10), yMin: try b.number("yMin", default: -10), yMax: try b.number("yMax", default: 10))
    }
    func bounds3D(_ a: [String: JSONValue]) throws -> PlotBounds3D {
        let b = a["bounds"]?.objectValue ?? a
        return PlotBounds3D(xMin: try b.number("xMin", default: -5), xMax: try b.number("xMax", default: 5), yMin: try b.number("yMin", default: -5), yMax: try b.number("yMax", default: 5), zMin: try b.number("zMin", default: -5), zMax: try b.number("zMax", default: 5))
    }
    func plot2DOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        let document = try workspace(a), expression = try a.string("expression"), bounds = try bounds2D(a)
        try bounds.validate()
        let kind = try a.string("kind", default: "auto")
        guard ["auto", "primitive"].contains(kind) else { throw AutomationError.invalidArgument("2D plot kind must be auto or primitive") }
        let primitive = kind == "primitive" ? true : try WorkspacePrimitivePlotter.matches(source: expression, document: document, mathModules: mathModules)
        if primitive {
            var arguments = a; arguments["dimension"] = .number(2)
            return .object(["kind": .string("primitiveSeries"), "dimension": .number(2), "primitive": try primitivePlotOperation(arguments), "bounds": try .from(bounds)])
        }
        let relation = WorkspacePlotter.relation(expression)
        let isInequality = relation.map { ["<", "<=", ">", ">="].contains($0.op) } ?? false
        if isInequality {
            let series = try WorkspacePlotter.regionSeries2D(source: expression, document: document, bounds: bounds,
                resolution: a.integer("resolution", default: 96, range: 8...512), mathModules: mathModules,
                maximumEvaluations: a.integer("maximumEvaluations", default: 1_000_000, range: 1...100_000_000),
                maximumComponents: a.integer("maximumComponents", default: 1024, range: 1...1024))
            return try plotSeriesResult(series, kind: "region", field: "region", dimension: 2,
                extra: ["strict": .bool(relation?.op == "<" || relation?.op == ">"), "bounds": .from(bounds)])
        }
        let series = try WorkspacePlotter.curveSeries2D(source: expression, document: document, bounds: bounds,
            samples: a.integer("samples", default: 256, range: 16...8192), mathModules: mathModules,
            maximumEvaluations: a.integer("maximumEvaluations", default: 1_000_000, range: 1...100_000_000),
            maximumComponents: a.integer("maximumComponents", default: 1024, range: 1...1024))
        return try plotSeriesResult(series, kind: "curve", field: "curve", dimension: 2, extra: ["bounds": .from(bounds)])
    }
    func plot3DOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        let document = try workspace(a), expression = try a.string("expression"), bounds = try bounds3D(a)
        try bounds.validate()
        let kind = try a.string("kind", default: "surface")
        let primitive: Bool
        if kind == "primitive" { primitive = true }
        else if ["surface", "implicit", "parametric", "curve"].contains(kind) { primitive = try WorkspacePrimitivePlotter.matches(source: expression, document: document, mathModules: mathModules) }
        else { primitive = false }
        if primitive {
            var arguments = a; arguments["dimension"] = .number(3)
            return .object(["kind": .string("primitiveSeries"), "dimension": .number(3), "primitive": try primitivePlotOperation(arguments)])
        }
        if kind == "curve" {
            let series = try WorkspacePlotter.curveSeries3D(source: expression, document: document,
                range: interval(a, defaultLower: 0, defaultUpper: 2 * .pi), samples: a.integer("samples", default: 512, range: 2...8192), mathModules: mathModules,
                maximumEvaluations: a.integer("maximumEvaluations", default: 1_000_000, range: 1...100_000_000),
                maximumComponents: a.integer("maximumComponents", default: 1024, range: 1...1024))
            return try plotSeriesResult(series, kind: "curve", field: "curve", dimension: 3)
        }
        if kind == "region" {
            let series = try WorkspacePlotter.regionSeries3D(source: expression, document: document, bounds: bounds,
                resolution: a.integer("resolution", default: 24, range: 4...64), mathModules: mathModules,
                maximumEvaluations: a.integer("maximumEvaluations", default: 4_000_000, range: 1...100_000_000),
                maximumComponents: a.integer("maximumComponents", default: 1024, range: 1...1024))
            return try plotSeriesResult(series, kind: "region", field: "region", dimension: 3)
        }
        if ["tangent", "section", "revolution"].contains(kind) {
            let (engine, _) = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules)
            let residual = WorkspacePlotter.relation(expression).map(WorkspacePlotter.residual) ?? expression
            let parsed = try engine.parse(kind == "revolution" ? expression : residual)
            let evaluate: (Double, Double, Double) throws -> Double = { x, y, z in
                var v: [String: Double] = [:]; v["x"] = x; v["y"] = y; v["z"] = z; return try engine.evaluateReal(parsed, variables: v)
            }
            switch kind {
            case "tangent":
                let point = Point3D(x: try a.number("x"), y: try a.number("y"), z: try a.number("z"))
                let residualAtPoint = try evaluate(point.x, point.y, point.z)
                guard abs(residualAtPoint) <= 1e-7 else { throw AutomationError.invalidArgument("The tangent point is not on the specified level surface") }
                return try .from(MeshSampler3D.tangentPlane(at: point, function: evaluate))
            case "section":
                guard let axis = Axis3D(rawValue: try a.string("axis", default: "z")) else { throw AutomationError.invalidArgument("axis must be x, y or z") }
                return try .from(MeshSampler3D.crossSection(axis: axis, value: a.number("value", default: 0), bounds: bounds2D(a), function: evaluate))
            default:
                return try .from(MeshSampler3D.revolution(xRange: interval(a, defaultLower: 0, defaultUpper: 5), resolution: a.integer("resolution", default: 64, range: 4...256)) { x in try evaluate(x, 0, 0) })
            }
        }
        guard ["surface", "implicit", "parametric"].contains(kind) else { throw AutomationError.invalidArgument("Unknown 3D plot kind") }
        let series = try WorkspacePlotter.meshSeries3D(source: expression, document: document, bounds: bounds,
            resolution: a.integer("resolution", default: 40, range: 4...128), mathModules: mathModules,
            maximumEvaluations: a.integer("maximumEvaluations", default: 4_000_000, range: 1...100_000_000),
            maximumComponents: a.integer("maximumComponents", default: 1024, range: 1...1024))
        return try plotSeriesResult(series, kind: "mesh", field: "mesh", dimension: 3)
    }

    private func plotSeriesResult<G: Codable & Sendable>(_ series: PlotSeries<G>, kind: String, field: String,
        dimension: Int, extra: [String: JSONValue] = [:]) throws -> JSONValue {
        try series.validate()
        var response = extra
        if series.isList {
            response["kind"] = .string(kind + "Series")
            response["dimension"] = .number(Double(dimension))
            response["series"] = try .from(series)
        } else {
            guard let member = series.members.first else { throw PlotError.noFiniteSamples }
            if let error = member.componentError { throw AutomationError.invalidArgument(error.message) }
            guard let geometry = member.geometry else { throw PlotError.noFiniteSamples }
            response["kind"] = .string(kind)
            response[field] = try .from(geometry)
        }
        return .object(response)
    }
    func geometryOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        let op = try a.string("op", default: "evaluate")
        if op == "conicIntersections" {
            guard let first = a["first"], let second = a["second"] else { throw AutomationError.invalidArgument("first and second must contain GeometryConic objects") }
            return try .from(GeometryOperations.conicIntersections(first.decode(GeometryConic.self), second.decode(GeometryConic.self), tolerance: a.number("tolerance", default: 1e-10)))
        }
        guard let value = a["geometry"] else { throw AutomationError.invalidArgument("geometry must contain a GeometryDocument") }
        var geometry = try value.decode(GeometryDocument.self)
        switch op {
        case "evaluate": return try .from(geometry.evaluate())
        case "claims":
            let claims = try a["claims"].map { try $0.decode([GeometryClaim].self) } ?? geometry.claims ?? []
            return try .from(GeometryProofAssistant.evaluate(claims, in: geometry, tolerance: a.number("tolerance", default: geometry.claimTolerance ?? 1e-9)))
        case "measure":
            let scene = try geometry.evaluate(), id = try a.string("id")
            guard let value = scene[id] else { throw GeometryError.missingObject(id) }
            switch try a.string("measurement") {
            case "area": return .number(try GeometryMeasurements.area(value))
            case "length", "perimeter": return .number(try GeometryMeasurements.length(value))
            default: throw AutomationError.invalidArgument("measurement must be area, length or perimeter")
            }
        case "intersections":
            let scene = try geometry.evaluate(), firstID = try a.string("firstID"), secondID = try a.string("secondID")
            guard let first = scene[firstID] else { throw GeometryError.missingObject(firstID) }
            guard let second = scene[secondID] else { throw GeometryError.missingObject(secondID) }
            return try .from(GeometryOperations.intersections(first, second))
        case "constraints": return try .from(geometry.solvingConstraints(maxIterations: a.integer("iterations", default: 100, range: 1...10000), tolerance: a.number("tolerance", default: 1e-8)))
        case "residuals": return try .from(geometry.constraintResiduals())
        case "move":
            let id = try a.string("id")
            try geometry.movePoint(id: id, to: GeometryPoint(x: try a.number("x"), y: try a.number("y")))
            return try .from(geometry)
        case "append":
            guard let node = a["node"] else { throw AutomationError.invalidArgument("node is required") }
            geometry.nodes.append(try node.decode(GeometryNode.self)); _ = try geometry.evaluate(); return try .from(geometry)
        default: throw AutomationError.invalidArgument("Unknown geometry op")
        }
    }
}

