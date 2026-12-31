import Foundation
import AxiomMath
import AxiomPlot
import AxiomDocument

private struct ComponentSamplingFailure: PlotUnrecoverableSampleError, LocalizedError {
    let code: String
    let message: String
    var errorDescription: String? { message }
}

extension WorkspacePlotter {
    /// Samples independent list members with one structural component plan and
    /// one evaluation budget. A missing member never renumbers later members.
    public static func curveSeries2D(source: String, document: WorkspaceDocument, bounds: PlotBounds2D,
        samples: Int = 256, mathModules: [any MathFunctionModule] = [], maximumEvaluations: Int = 1_000_000,
        maximumComponents: Int = 1024, preparedEngine: MathEngine? = nil) throws -> PlotSeries<Curve2D> {
        try bounds.validate(); try seriesLimits(maximumEvaluations, maximumComponents)
        guard (2...100_000).contains(samples) else { throw PlotError.invalidArgument("Curve sample count must be 2...100000") }
        var engine = try preparedEngine ?? WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        let relationValue = relation(source)
        if relationValue == nil, let connected = try connectedPointData(source, engine: engine) {
            return .init(isList: false, members: [.init(path: [], geometry: try connected.curve2D())], evaluationCount: 1)
        }
        enum Route: Equatable { case explicit, implicit, polar, values }
        var route: Route = .values
        var expression = source
        if let r = relationValue {
            guard ["=", "=="].contains(r.op) else { throw AutomationError.invalidArgument("Use regionSeries2D for an inequality") }
            let lhs = MathEngine.canonicalIdentifier(r.lhs)
            if lhs == "r" { route = .polar; expression = r.rhs }
            else if lhs == "y" { route = .explicit; expression = r.rhs }
            else { route = .implicit; expression = residual(r) }
        }
        switch route {
        case .explicit: engine.removeVariable(name: "x")
        case .polar: engine.removeVariable(name: "theta")
        case .implicit: forceCoordinates(["x", "y", "r", "theta"], in: &engine)
        case .values: break
        }
        var plan = try engine.componentPlan(expression, independentVariables: ["x", "y", "t", "r", "theta"], maximumComponents: maximumComponents)
        if route == .explicit, !plan.independentSymbols.isDisjoint(with: ["y", "r", "theta"]), let r = relationValue {
            route = .implicit
            forceCoordinates(["x", "y", "r", "theta"], in: &engine)
            plan = try engine.componentPlan(residual(r), independentVariables: ["x", "y", "r", "theta"], maximumComponents: maximumComponents)
        } else if route == .values, plan.components.allSatisfy({ $0.valueKind == .scalar }) {
            engine.removeVariable(name: "x")
            plan = try engine.componentPlan(expression, independentVariables: ["x", "y", "t", "r", "theta"], maximumComponents: maximumComponents)
        }
        let session = try plan.makeSession(maximumEvaluations: maximumEvaluations)
        let degrees = document.settings.angleMode == "degrees"
        return try sampleSeries(plan: plan, session: session) { component in
            switch route {
            case .polar:
                return try PlotSampler2D.polar(range: 0...(degrees ? 360 : 2 * .pi), samples: samples,
                    maximumEvaluations: maximumEvaluations, angleUnit: degrees ? .degrees : .radians) { theta in
                    try componentReal(session, component, ["theta": theta])
                }
            case .implicit:
                return try PlotSampler2D.implicit(bounds: bounds, resolution: min(256, max(16, samples / 2)), maximumEvaluations: maximumEvaluations) { x, y in
                    try componentReal(session, component, spatialBindings(x: x, y: y, z: nil, names: component.independentSymbols, degrees: degrees))
                }
            case .values where component.valueKind == .point2D || component.valueKind == .point3D:
                guard component.valueKind == .point2D else { throw PlotError.invalidArgument("This component is a 3D point; use a 3D graph") }
                if component.independentSymbols.isEmpty {
                    let point = try componentPoint(session, component, [:], dimension: 2)
                    return Curve2D(segments: [[.init(x: point[0], y: point[1])]], evaluationCount: 1)
                }
                guard component.independentSymbols.isSubset(of: ["t"]) else { throw PlotError.invalidArgument("A 2D parametric component must use t as its independent variable") }
                return try PlotSampler2D.parametric(range: bounds.xMin...bounds.xMax, samples: samples, maximumEvaluations: maximumEvaluations) { t in
                    let point = try componentPoint(session, component, ["t": t], dimension: 2)
                    return .init(x: point[0], y: point[1])
                }
            default:
                return try PlotSampler2D.explicit(bounds: bounds, samples: samples, maximumEvaluations: maximumEvaluations) { x in
                    try componentReal(session, component, ["x": x])
                }
            }
        }
    }

    public static func regionSeries2D(source: String, document: WorkspaceDocument, bounds: PlotBounds2D,
        resolution: Int = 96, mathModules: [any MathFunctionModule] = [], maximumEvaluations: Int = 1_000_000,
        maximumComponents: Int = 1024, preparedEngine: MathEngine? = nil) throws -> PlotSeries<Region2D> {
        try bounds.validate(); try seriesLimits(maximumEvaluations, maximumComponents)
        guard (2...512).contains(resolution) else { throw PlotError.invalidArgument("Region resolution must be 2...512") }
        guard let r = relation(source), ["<", "<=", ">", ">="].contains(r.op) else { throw AutomationError.invalidArgument("Expected a two-dimensional inequality") }
        var engine = try preparedEngine ?? WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        forceCoordinates(["x", "y", "r", "theta"], in: &engine)
        let plan = try engine.componentPlan(residual(r), independentVariables: ["x", "y", "r", "theta"], maximumComponents: maximumComponents)
        let session = try plan.makeSession(maximumEvaluations: maximumEvaluations)
        let degrees = document.settings.angleMode == "degrees"
        return try sampleSeries(plan: plan, session: session) { component in
            try PlotSampler2D.inequality(bounds: bounds, resolution: resolution, maximumEvaluations: maximumEvaluations) { x, y in
                try componentReal(session, component, spatialBindings(x: x, y: y, z: nil, names: component.independentSymbols, degrees: degrees))
            }
        }
    }

    public static func curveSeries3D(source: String, document: WorkspaceDocument, range: ClosedRange<Double> = 0...(2 * Double.pi),
        samples: Int = 512, mathModules: [any MathFunctionModule] = [], maximumEvaluations: Int = 1_000_000,
        maximumComponents: Int = 1024, preparedEngine: MathEngine? = nil) throws -> PlotSeries<Curve3D> {
        try seriesLimits(maximumEvaluations, maximumComponents)
        guard (2...100_000).contains(samples) else { throw PlotError.invalidArgument("Curve sample count must be 2...100000") }
        guard range.lowerBound.isFinite, range.upperBound.isFinite, range.lowerBound < range.upperBound else { throw PlotError.invalidArgument("Curve parameter bounds must be finite and increasing") }
        let engine = try preparedEngine ?? WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        if let connected = try connectedPointData(source, engine: engine) {
            return .init(isList: false, members: [.init(path: [], geometry: try connected.curve3D())], evaluationCount: 1)
        }
        let plan = try engine.componentPlan(source, independentVariables: ["t"], maximumComponents: maximumComponents)
        let session = try plan.makeSession(maximumEvaluations: maximumEvaluations)
        return try sampleSeries(plan: plan, session: session) { component in
            if component.independentSymbols.isEmpty {
                let point = try componentPoint(session, component, [:], dimension: 3)
                return Curve3D(segments: [[.init(x: point[0], y: point[1], z: point[2])]], evaluationCount: 1)
            }
            return try MeshSampler3D.curve(range: range, samples: samples, maximumEvaluations: maximumEvaluations) { t in
                let point = try componentPoint(session, component, ["t": t], dimension: 3)
                return .init(x: point[0], y: point[1], z: point[2])
            }
        }
    }

    // Keep the alternate phi glyph and TeX varphi scoped to 3D plotting.
    // Ordinary calculator expressions can still bind their own identifiers.
    private static let inclinationNames = ["phi", "varphi", "ϕ"]
    static let coordinateNames3D = ["x", "y", "z", "r", "rho", "theta"] + inclinationNames

    public static func meshSeries3D(source: String, document: WorkspaceDocument, bounds: PlotBounds3D,
        resolution: Int = 40, mathModules: [any MathFunctionModule] = [], maximumEvaluations: Int = 4_000_000,
        maximumComponents: Int = 1024, preparedEngine: MathEngine? = nil) throws -> PlotSeries<Mesh3D> {
        try bounds.validate(); try seriesLimits(maximumEvaluations, maximumComponents)
        guard (2...256).contains(resolution) else { throw PlotError.invalidArgument("Surface resolution must be 2...256") }
        var engine = try preparedEngine ?? WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        let r = relation(source)
        if let r, !["=", "=="].contains(r.op) { throw AutomationError.invalidArgument("Use regionSeries3D for a spatial inequality") }
        let names = Set(coordinateNames3D + ["u", "v"])
        var explicit = r == nil || MathEngine.canonicalIdentifier(r!.lhs) == "z"
        if r != nil {
            forceCoordinates(explicit ? ["x", "y"] : coordinateNames3D, in: &engine)
        }
        var plan = try engine.componentPlan(explicit ? (r?.rhs ?? source) : residual(r!), independentVariables: names, maximumComponents: maximumComponents)
        if explicit, !plan.independentSymbols.isDisjoint(with: ["z", "r", "rho", "theta"] + inclinationNames) {
            explicit = false
            forceCoordinates(coordinateNames3D, in: &engine)
            plan = try engine.componentPlan(r.map(residual) ?? source, independentVariables: names, maximumComponents: maximumComponents)
        } else if r == nil, plan.components.allSatisfy({ $0.valueKind == .scalar }) {
            forceCoordinates(["x", "y"], in: &engine)
            plan = try engine.componentPlan(source, independentVariables: names, maximumComponents: maximumComponents)
        }
        let session = try plan.makeSession(maximumEvaluations: maximumEvaluations)
        let degrees = document.settings.angleMode == "degrees"
        return try sampleSeries(plan: plan, session: session) { component in
            if r == nil, component.valueKind == .point3D {
                guard component.independentSymbols.isSubset(of: ["u", "v"]) else { throw PlotError.invalidArgument("A parametric surface component must use u and v as its independent variables") }
                return try MeshSampler3D.parametric(uRange: bounds.xMin...bounds.xMax, vRange: bounds.yMin...bounds.yMax,
                    resolution: resolution, maximumEvaluations: maximumEvaluations) { u, v in
                    let point = try componentPoint(session, component, ["u": u, "v": v], dimension: 3)
                    return .init(x: point[0], y: point[1], z: point[2])
                }
            }
            if explicit {
                return try MeshSampler3D.explicit(xRange: bounds.xMin...bounds.xMax, yRange: bounds.yMin...bounds.yMax,
                    resolution: resolution, maximumEvaluations: maximumEvaluations) { x, y in
                    try componentReal(session, component, ["x": x, "y": y])
                }
            }
            return try MeshSampler3D.implicit(bounds: bounds, resolution: min(64, resolution), maximumEvaluations: maximumEvaluations) { x, y, z in
                try componentReal(session, component, spatialBindings(x: x, y: y, z: z, names: component.independentSymbols, degrees: degrees))
            }
        }
    }

    public static func regionSeries3D(source: String, document: WorkspaceDocument, bounds: PlotBounds3D,
        resolution: Int = 24, mathModules: [any MathFunctionModule] = [], maximumEvaluations: Int = 4_000_000,
        maximumComponents: Int = 1024, preparedEngine: MathEngine? = nil) throws -> PlotSeries<SpatialRegion> {
        try bounds.validate(); try seriesLimits(maximumEvaluations, maximumComponents)
        guard (2...64).contains(resolution) else { throw PlotError.invalidArgument("Spatial region resolution must be 2...64") }
        guard let r = relation(source), ["<", "<=", ">", ">="].contains(r.op) else { throw AutomationError.invalidArgument("Expected a three-dimensional inequality") }
        var engine = try preparedEngine ?? WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        forceCoordinates(coordinateNames3D, in: &engine)
        let plan = try engine.componentPlan(residual(r), independentVariables: Set(coordinateNames3D), maximumComponents: maximumComponents)
        let session = try plan.makeSession(maximumEvaluations: maximumEvaluations)
        let degrees = document.settings.angleMode == "degrees"
        return try sampleSeries(plan: plan, session: session) { component in
            try MeshSampler3D.inequality(bounds: bounds, resolution: resolution, maximumEvaluations: maximumEvaluations,
                                        strict: r.op == "<" || r.op == ">") { x, y, z in
                try componentReal(session, component, spatialBindings(x: x, y: y, z: z, names: component.independentSymbols, degrees: degrees))
            }
        }
    }

    private static func forceCoordinates(_ names: [String], in engine: inout MathEngine) {
        for name in names { engine.removeVariable(name: name) }
    }

    private static func seriesLimits(_ evaluations: Int, _ components: Int) throws {
        guard (1...100_000_000).contains(evaluations), (1...1024).contains(components) else {
            throw PlotError.invalidArgument("A plot family requires 1...100000000 evaluations and 1...1024 components")
        }
    }
    private static func connectedPointData(_ source: String, engine: MathEngine) throws -> PlotDataSource.Evaluated? {
        let expression = try engine.parse(source)
        guard case .call("polyline", _) = expression, !engine.functionNames.contains("polyline") else { return nil }
        return try PlotDataSource.evaluate(expression, engine: engine)
    }
    private static func componentValue(_ session: MathComponentSession, _ component: MathComponentDescriptor,
                                       _ variables: [String: Double]) throws -> MathValue {
        do { return try session.evaluate(path: component.path, variables: variables) }
        catch MathError.resourceLimit(let message) { throw ComponentSamplingFailure(code: "resource_limit", message: message) }
        catch MathError.unsupported(let message) { throw ComponentSamplingFailure(code: "unsupported_operation", message: message) }
    }
    private static func componentReal(_ session: MathComponentSession, _ component: MathComponentDescriptor,
                                      _ variables: [String: Double]) throws -> Double {
        let value = try componentValue(session, component, variables)
        if value.pointValue != nil || value.listValue != nil || value.matrixValue != nil || value.colorValue != nil || value.spatialValue != nil {
            throw ComponentSamplingFailure(code: "not_real", message: "Component \(component.path.indices) requires a real scalar field")
        }
        return try value.requireReal()
    }
    private static func componentPoint(_ session: MathComponentSession, _ component: MathComponentDescriptor,
                                       _ variables: [String: Double], dimension: Int) throws -> [Double] {
        let value = try componentValue(session, component, variables)
        guard let point = value.pointValue, point.dimension == dimension else {
            throw ComponentSamplingFailure(code: "dimension_mismatch", message: "Component \(component.path.indices) requires a typed \(dimension)D point")
        }
        return try point.coordinates.map { try $0.requireReal() }
    }
    private static func sampleSeries<G: Codable & Sendable>(plan: MathComponentPlan, session: MathComponentSession,
        sample: (MathComponentDescriptor) throws -> G) throws -> PlotSeries<G> {
        var members: [PlotSeriesMember<G>] = []
        for component in plan.components {
            try Task.checkCancellation()
            do { members.append(.init(path: component.path.indices, geometry: try sample(component))) }
            catch is CancellationError { throw CancellationError() }
            catch PlotError.evaluationBudgetExceeded { throw PlotError.evaluationBudgetExceeded }
            catch let error as ComponentSamplingFailure {
                if error.code == "resource_limit" || error.code == "unsupported_operation" { throw error }
                members.append(.init(path: component.path.indices, componentError: .init(code: error.code, message: error.message)))
            }
            catch PlotError.noFiniteSamples {
                members.append(.init(path: component.path.indices,
                    diagnostics: ["No finite samples were retained for this component in the requested viewport. Finite sampling does not prove the expression has no solutions."]))
            }
            catch {
                let code = (error as? MathError)?.code ?? "plot_component_error"
                members.append(.init(path: component.path.indices, componentError: .init(code: code, message: error.localizedDescription)))
            }
        }
        let result = PlotSeries(isList: plan.isList, members: members, evaluationCount: session.evaluationCount, diagnostics: plan.diagnostics)
        try result.validate()
        return result
    }

    /// Section coordinates and the legacy scalar-region API use the same
    /// world-coordinate bindings as the list-aware surface sampler. Bind
    /// free coordinates in user functions too, preserving local parameter scope.
    static func field3D(_ expression: MathExpression, engine original: MathEngine) -> (Double, Double, Double) throws -> Double {
        var engine = original
        forceCoordinates(coordinateNames3D, in: &engine)
        let names = Set(coordinateNames3D), degrees = engine.angleMode == .degrees
        return { x, y, z in
            let bindings = try spatialBindings(x: x, y: y, z: z, names: names, degrees: degrees)
            return try engine.evaluateReal(expression, variables: bindings)
        }
    }

    /// Omit undefined 3D angles at a singularity. A selected reference
    /// remains undefined, but an inactive if/piecewise arm never reads it.
    static func spatialBindings(x: Double, y: Double, z: Double?, names: Set<String>, degrees: Bool) throws -> [String: Double] {
        var result = ["x": x, "y": y]
        if let z { result["z"] = z }
        let radial = hypot(x, y)
        if names.contains("r") { result["r"] = radial }
        if names.contains("rho") { result["rho"] = hypot(radial, z ?? 0) }
        let scale = degrees ? 180 / Double.pi : 1
        if names.contains("theta") {
            if x != 0 || y != 0 {
                // 3D azimuth runs counterclockwise from +x through one
                // positive turn. Preserve the existing planar polar branch.
                let signed = atan2(y, x)
                let angle = z != nil && (signed < 0 || y < 0) ? signed + 2 * Double.pi : signed
                result["theta"] = angle * scale
            } else if z == nil { throw MathError.domain("The azimuth is undefined on the polar axis") }
        }
        if let z, !names.isDisjoint(with: inclinationNames) {
            let size = max(abs(x), abs(y), abs(z))
            if size > 0 {
                // Form the angle with scaled components even if hypot(x,y)
                // overflows or rounds away information near underflow.
                let angle = atan2(hypot(x / size, y / size), z / size) * scale
                for name in inclinationNames where names.contains(name) { result[name] = angle }
            }
        }
        return result
    }
}
