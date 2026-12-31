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
        guard (a["expression"] != nil) != (a["blockID"] != nil) else {
            throw AutomationError.exclusiveArguments(["expression", "blockID"])
        }
        let document = try workspace(a)
        let selected: MathBlock?
        let expression: String
        if let identifier = a["blockID"] {
            guard a["document"] != nil, let text = identifier.stringValue, let id = UUID(uuidString: text),
                  let block = document.blocks.first(where: { $0.id == id }), block.kind == .plot2D else {
                throw AutomationError.invalidArgument("blockID must identify a plot2D block in the supplied document")
            }
            selected = block; expression = block.source
        } else {
            selected = nil; expression = try a.string("expression")
        }
        let explicitBounds = a["bounds"] != nil || ["xMin", "xMax", "yMin", "yMax"].contains { a[$0] != nil }
        let bounds = selected != nil && !explicitBounds
            ? PlotBounds2D(xMin: document.settings.xMin, xMax: document.settings.xMax,
                           yMin: document.settings.yMin, yMax: document.settings.yMax)
            : try bounds2D(a)
        try bounds.validate()
        let kind = try a.string("kind", default: selected?.plotKind == "primitive" ? "primitive" : "auto")
        guard ["auto", "primitive", "statistical"].contains(kind) else { throw AutomationError.invalidArgument("2D plot kind must be auto, primitive or statistical") }
        let prepared = try WorkspaceStatisticalPlotter.prepare(source: expression, document: document, mathModules: mathModules,
            maximumComponents: a.integer("maximumComponents", default: 1024, range: 1...1024))
        if kind == "statistical" || (kind == "auto" && prepared.statisticalPlan != nil) {
            guard let plan = kind == "statistical" ? prepared.componentPlan : prepared.statisticalPlan else {
                throw AutomationError.invalidArgument("A statistical plot requires a bound descriptor expression")
            }
            let options = try a["statisticalOptions"]?.decode(StatisticalPlotOptions.self)
                ?? StatisticalPlotOptions(configuration: selected?.statisticalPlot)
            let series = try WorkspaceStatisticalPlotter.series2D(plan: plan, options: options,
                maximumEvaluations: a.integer("maximumEvaluations", default: 1_000_000, range: 1...100_000_000),
                maximumVertices: a.integer("maximumVertices", default: 1_000_000, range: 1...10_000_000))
            return try plotSeriesResult(series, kind: "statistical", field: "statistical", dimension: 2,
                extra: ["bounds": .from(bounds)])
        }
        let primitive = kind == "primitive" ? true : try WorkspacePrimitivePlotter.matches(source: expression, document: document, mathModules: mathModules, preparedEngine: prepared.engine)
        if primitive {
            var arguments = a; arguments["dimension"] = .number(2)
            arguments["expression"] = .string(expression)
            arguments["bounds"] = try .from(bounds)
            return .object(["kind": .string("primitiveSeries"), "dimension": .number(2), "primitive": try primitivePlotOperation(arguments, preparedEngine: prepared.engine), "bounds": try .from(bounds)])
        }
        let relation = WorkspacePlotter.relation(expression)
        let isInequality = relation.map { ["<", "<=", ">", ">="].contains($0.op) } ?? false
        if isInequality {
            let series = try WorkspacePlotter.regionSeries2D(source: expression, document: document, bounds: bounds,
                resolution: a.integer("resolution", default: 96, range: 8...512), mathModules: mathModules,
                maximumEvaluations: a.integer("maximumEvaluations", default: 1_000_000, range: 1...100_000_000),
                maximumComponents: a.integer("maximumComponents", default: 1024, range: 1...1024), preparedEngine: prepared.engine)
            return try plotSeriesResult(series, kind: "region", field: "region", dimension: 2,
                extra: ["strict": .bool(relation?.op == "<" || relation?.op == ">"), "bounds": .from(bounds)])
        }
        let series = try WorkspacePlotter.curveSeries2D(source: expression, document: document, bounds: bounds,
            samples: a.integer("samples", default: 256, range: 16...8192), mathModules: mathModules,
            maximumEvaluations: a.integer("maximumEvaluations", default: 1_000_000, range: 1...100_000_000),
            maximumComponents: a.integer("maximumComponents", default: 1024, range: 1...1024), preparedEngine: prepared.engine)
        return try plotSeriesResult(series, kind: "curve", field: "curve", dimension: 2, extra: ["bounds": .from(bounds)])
    }
    func plot3DOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        let document = try workspace(a), expression = try a.string("expression"), bounds = try bounds3D(a)
        try bounds.validate()
        let kind = try a.string("kind", default: "surface")
        guard ["surface", "implicit", "parametric", "curve", "region", "primitive",
               "tangent", "section", "revolution"].contains(kind) else {
            throw AutomationError.invalidArgument("Unknown 3D plot kind")
        }
        // Structural dispatch, sampling and primitive extraction must see
        // the same values, even if a document definition reads a changing source.
        let engine = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        let primitive: Bool
        if kind == "primitive" { primitive = true }
        else if ["surface", "implicit", "parametric", "curve"].contains(kind) { primitive = try WorkspacePrimitivePlotter.matches(source: expression, document: document, mathModules: mathModules, preparedEngine: engine) }
        else { primitive = false }
        if primitive {
            var arguments = a; arguments["dimension"] = .number(3)
            return .object(["kind": .string("primitiveSeries"), "dimension": .number(3), "primitive": try primitivePlotOperation(arguments, preparedEngine: engine)])
        }
        if kind == "curve" {
            let series = try WorkspacePlotter.curveSeries3D(source: expression, document: document,
                range: interval(a, defaultLower: 0, defaultUpper: 2 * .pi), samples: a.integer("samples", default: 512, range: 2...8192), mathModules: mathModules,
                maximumEvaluations: a.integer("maximumEvaluations", default: 1_000_000, range: 1...100_000_000),
                maximumComponents: a.integer("maximumComponents", default: 1024, range: 1...1024), preparedEngine: engine)
            return try plotSeriesResult(series, kind: "curve", field: "curve", dimension: 3)
        }
        if kind == "region" {
            let series = try WorkspacePlotter.regionSeries3D(source: expression, document: document, bounds: bounds,
                resolution: a.integer("resolution", default: 24, range: 4...64), mathModules: mathModules,
                maximumEvaluations: a.integer("maximumEvaluations", default: 4_000_000, range: 1...100_000_000),
                maximumComponents: a.integer("maximumComponents", default: 1024, range: 1...1024), preparedEngine: engine)
            let relation = WorkspacePlotter.relation(expression)
            return try plotSeriesResult(series, kind: "region", field: "region", dimension: 3,
                extra: ["strict": .bool(relation?.op == "<" || relation?.op == ">")])
        }
        if ["tangent", "section", "revolution"].contains(kind) {
            let residual = WorkspacePlotter.relation(expression).map(WorkspacePlotter.residual) ?? expression
            let parsed = try engine.parse(kind == "revolution" ? expression : residual)
            let evaluate: (Double, Double, Double) throws -> Double = { x, y, z in
                var v: [String: Double] = [:]; v["x"] = x; v["y"] = y; v["z"] = z; return try engine.evaluateReal(parsed, variables: v)
            }
            switch kind {
            case "tangent":
                let point = Point3D(x: try a.number("x"), y: try a.number("y"), z: try a.number("z"))
                return try .from(verifiedTangentPlane(at: point, expression: parsed, engine: engine))
            case "section":
                guard let axis = Axis3D(rawValue: try a.string("axis", default: "z")) else { throw AutomationError.invalidArgument("axis must be x, y or z") }
                // A section's two output coordinates are the remaining world
                // axes. Project the same 3D viewport instead of reinterpreting
                // its x/y ranges for every fixed axis.
                let sectionBounds: PlotBounds2D
                switch axis {
                case .x: sectionBounds = .init(xMin: bounds.yMin, xMax: bounds.yMax, yMin: bounds.zMin, yMax: bounds.zMax)
                case .y: sectionBounds = .init(xMin: bounds.xMin, xMax: bounds.xMax, yMin: bounds.zMin, yMax: bounds.zMax)
                case .z: sectionBounds = .init(xMin: bounds.xMin, xMax: bounds.xMax, yMin: bounds.yMin, yMax: bounds.yMax)
                }
                return try .from(MeshSampler3D.crossSection(axis: axis, value: a.number("value", default: 0), bounds: sectionBounds,
                    resolution: a.integer("resolution", default: 128, range: 2...1024),
                    maximumEvaluations: a.integer("maximumEvaluations", default: 4_000_000, range: 1...100_000_000),
                    function: WorkspacePlotter.field3D(parsed, engine: engine)))
            default:
                return try .from(MeshSampler3D.revolution(xRange: interval(a, defaultLower: 0, defaultUpper: 5),
                    resolution: a.integer("resolution", default: 64, range: 4...256),
                    maximumEvaluations: a.integer("maximumEvaluations", default: 4_000_000, range: 1...100_000_000)) { x in try evaluate(x, 0, 0) })
            }
        }
        let series = try WorkspacePlotter.meshSeries3D(source: expression, document: document, bounds: bounds,
            resolution: a.integer("resolution", default: 40, range: 4...128), mathModules: mathModules,
            maximumEvaluations: a.integer("maximumEvaluations", default: 4_000_000, range: 1...100_000_000),
            maximumComponents: a.integer("maximumComponents", default: 1024, range: 1...1024), preparedEngine: engine)
        return try plotSeriesResult(series, kind: "mesh", field: "mesh", dimension: 3)
    }

    /// A requested point must satisfy the original scalar equation. A rounded
    /// zero or a small field value is not a scale-independent membership test.
    private func verifiedTangentPlane(at point: Point3D, expression: MathExpression,
                                      engine: MathEngine) throws -> TangentPlane {
        try Task.checkCancellation()
        guard point.isFinite else { throw AutomationError.invalidArgument("The tangent point must have finite coordinates") }
        var precise = engine
        // Preserve the represented binary64 inputs exactly, including document
        // scalar bindings. The precision engine otherwise accepts decimal text
        // as the intended value of an inexact binding.
        for (name, value) in engine.constants {
            if case .real(let number) = value, number.isFinite {
                precise.setVariable(name: name, value: .exact(try Rational(exactBinary64: number)))
            }
        }
        for (name, number) in [("x", point.x), ("y", point.y), ("z", point.z)] {
            precise.setVariable(name: name, value: .exact(try Rational(exactBinary64: number)))
        }
        func decision(_ condition: MathExpression, context: String) throws -> Bool {
            let query = MathExpression.piecewise([(condition, .number(1))], otherwise: .number(0))
            do {
                let result = try precise.highPrecision(query.description, digits: 1)
                // Only the exact Boolean branch is converted. The shared
                // evaluator must resolve its outward bounds before choosing it.
                return try Rational(decimal: result.decimal) == 1
            } catch MathError.nonConvergence(let detail) {
                throw MathError.nonConvergence("\(context) remains indeterminate; no tangent plane was certified. \(detail)")
            }
        }
        // Evaluate the unsimplified source before differentiation: division
        // holes and eager user-function arguments must remain in the domain.
        guard try decision(.binary("=", expression, .number(0)), context: "Membership of the requested point in the original surface") else {
            throw AutomationError.invalidArgument("The requested tangent point does not satisfy the original surface equation. Supply a point on the surface; this operation does not project a nearby point onto it.")
        }
        let derivatives = try ["x", "y", "z"].map { try engine.derivative(expression, variable: $0) }
        let squares = derivatives.map { MathExpression.binary("^", $0, .number(2)) }
        let squaredNorm = squares.dropFirst().reduce(squares[0]) { MathExpression.binary("+", $0, $1) }
        guard try decision(.binary(">", squaredNorm, .number(0)), context: "A nonzero gradient at the requested point") else {
            throw AutomationError.invalidArgument("The original surface has a zero gradient at this point. The gradient method cannot certify a unique tangent plane here.")
        }
        // Normalize before converting to binary64. Computing the raw gradient
        // in Double first would overflow/underflow under an innocuous scalar
        // multiplication of the equation. Explicit builtin bypasses overrides.
        let norm = MathExpression.call("builtin", [.symbol("sqrt"), squaredNorm])
        let values = try derivatives.map { derivative -> Double in
            try Task.checkCancellation()
            let component = MathExpression.binary("/", derivative, norm)
            // Fractional decimal places are not significant digits: a fixed
            // decimal rendering would erase representable components such as
            // 1e-300. Project the propagated enclosure directly to binary64.
            return try precise.highPrecisionBinary64(component.description)
        }
        return try MeshSampler3D.tangentPlane(at: point, gradient: Point3D(x: values[0], y: values[1], z: values[2]))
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
}

