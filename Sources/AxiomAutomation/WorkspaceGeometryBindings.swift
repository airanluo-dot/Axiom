import Foundation
import AxiomMath
import AxiomGeometry
import AxiomDocument

public struct WorkspaceGeometryEvaluation: Codable, Sendable {
    public let geometry: GeometryDocument
    public let values: [String: MathValue]
    public let renderValues: [String: GeometryValue]
    public let bindings: [String: MathValue]
    public let renderErrors: [String: String]
}

/// Geometry uses the same document definition resolver as expressions, fits,
/// tables, actions and plots. No scalar expression parser lives in Geometry.
public enum WorkspaceGeometryEvaluator {
    public static func evaluate(blockID: UUID, in document: WorkspaceDocument,
                                mathModules: [any MathFunctionModule] = []) throws -> WorkspaceGeometryEvaluation {
        guard let block = document.blocks.first(where: { $0.id == blockID && $0.kind == .geometry && $0.enabled }) else {
            throw AutomationError.invalidArgument("An enabled geometry block is required")
        }
        let geometry = try WorkspaceGeometryBindings.decode(block)
        let engine = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        return try WorkspaceGeometryBindings.snapshot(geometry, blockID: blockID, engine: engine)
    }
    public static func evaluate(_ geometry: GeometryDocument, in document: WorkspaceDocument = .init(),
                                blockID: UUID? = nil, mathModules: [any MathFunctionModule] = []) throws -> WorkspaceGeometryEvaluation {
        var workspace = document
        let id = blockID ?? UUID()
        let source = try WorkspaceGeometryBindings.encode(geometry)
        if let index = workspace.blocks.firstIndex(where: { $0.id == id }) {
            guard workspace.blocks[index].kind == .geometry else { throw AutomationError.invalidArgument("The supplied block ID is not a geometry block") }
            workspace.blocks[index].source = source; workspace.blocks[index].enabled = true
        } else { workspace.blocks.append(MathBlock(id: id, kind: .geometry, title: "Inline", source: source)) }
        return try evaluate(blockID: id, in: workspace, mathModules: mathModules)
    }
    public static func residuals(_ geometry: GeometryDocument, in document: WorkspaceDocument = .init(), blockID: UUID? = nil,
                                 mathModules: [any MathFunctionModule] = []) throws -> [Double] {
        try geometry.constraintResiduals { candidate in
            let result = try evaluate(candidate, in: document, blockID: blockID, mathModules: mathModules)
            guard result.renderErrors.isEmpty else { throw AutomationError.invalidArgument("Constraint coordinates exceed the numerical geometry range: " + result.renderErrors.values.sorted().joined(separator: "; ")) }
            return result.renderValues
        }
    }
    public static func solveConstraints(_ geometry: GeometryDocument, in document: WorkspaceDocument = .init(), blockID: UUID? = nil,
                                        maxIterations: Int = 100, tolerance: Double = 1e-8,
                                        mathModules: [any MathFunctionModule] = []) throws -> GeometryConstraintSolution {
        try geometry.solvingConstraints(maxIterations: maxIterations, tolerance: tolerance) { candidate in
            let result = try evaluate(candidate, in: document, blockID: blockID, mathModules: mathModules)
            guard result.renderErrors.isEmpty else { throw AutomationError.invalidArgument("Constraint coordinates exceed the numerical geometry range") }
            return result.renderValues
        }
    }
    public static func movingPoint(_ id: String, to point: GeometryPoint, in geometry: GeometryDocument,
                                   workspace: WorkspaceDocument = .init(), blockID: UUID? = nil,
                                   mathModules: [any MathFunctionModule] = []) throws -> GeometryDocument {
        var result = geometry
        try result.movePoint(id: id, to: point) { candidate in
            let evaluated = try evaluate(candidate, in: workspace, blockID: blockID, mathModules: mathModules)
            guard evaluated.renderErrors.isEmpty else { throw AutomationError.invalidArgument("Moving a point requires representable numerical geometry coordinates") }
            return evaluated.renderValues
        }
        _ = try evaluate(result, in: workspace, blockID: blockID, mathModules: mathModules)
        return result
    }
    public static func property(_ property: String, of value: MathValue) throws -> MathValue {
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        return try engine.evaluate(.call("member", [.symbol("geometryObject"), .symbol(property)]), bindings: ["geometryObject": value])
    }
    public static func claims(_ claims: [GeometryClaim], in geometry: GeometryDocument,
                              workspace: WorkspaceDocument = .init(), blockID: UUID? = nil, tolerance: Double = 1e-9,
                              mathModules: [any MathFunctionModule] = []) throws -> [GeometryClaimReport] {
        let snapshot = try evaluate(geometry, in: workspace, blockID: blockID, mathModules: mathModules)
        return try GeometryProofAssistant.evaluate(claims, in: geometry, tolerance: tolerance) { dependencyDocument in
            let ids = Set(dependencyDocument.nodes.map(\.id))
            let errors = snapshot.renderErrors.filter { ids.contains($0.key) }
            guard errors.isEmpty else { throw AutomationError.invalidArgument(errors.values.sorted().joined(separator: "; ")) }
            return snapshot.renderValues.filter { ids.contains($0.key) }
        }
    }
}

enum WorkspaceGeometryBindings {
    static func target(_ name: String, in document: WorkspaceDocument) throws -> (block: Int, node: Int)? {
        var result: (block: Int, node: Int)?
        for (blockIndex, block) in document.blocks.enumerated() where block.enabled && block.kind == .geometry {
            for (nodeIndex, node) in try decode(block).nodes.enumerated() {
                guard let symbol = node.symbol, MathEngine.canonicalIdentifier(symbol) == name else { continue }
                guard result == nil else { throw AutomationError.invalidArgument("Duplicate geometry symbol: " + name) }
                result = (blockIndex, nodeIndex)
            }
        }
        return result
    }
    static func replacing(_ name: String, value: MathValue, in document: WorkspaceDocument, context: MathEngine) throws -> WorkspaceDocument? {
        guard let target = try target(name, in: document) else { return nil }
        try validate(value)
        let source = try WorkspaceActions.literal(value)
        guard try context.evaluate(source) == value else { throw AutomationError.notSupported("A shadowed constructor cannot preserve the assigned geometry value") }
        var result = document, geometry = try decode(document.blocks[target.block])
        geometry.nodes[target.node].construction = .expression(source)
        geometry.nodes[target.node].parameterExpressions = nil
        result.blocks[target.block].source = try encode(geometry)
        return result
    }
    static func decode(_ block: MathBlock) throws -> GeometryDocument {
        if block.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return GeometryDocument() }
        guard block.source.utf8.count <= 10_000_000 else { throw AutomationError.invalidArgument("A geometry block exceeds its 10 MB source limit") }
        return try JSONDecoder().decode(GeometryDocument.self, from: Data(block.source.utf8))
    }
    static func encode(_ geometry: GeometryDocument) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try encoder.encode(geometry), as: UTF8.self)
    }
    static func internalName(blockID: UUID, index: Int) -> String {
        "axiom_geometry_" + blockID.uuidString.replacingOccurrences(of: "-", with: "").lowercased() + "_" + String(index)
    }
    static func definitions(_ block: MathBlock, engine: MathEngine) throws -> [WorkspaceEvaluator.Definition] {
        let geometry = try decode(block)
        guard geometry.nodes.count <= 10_000, geometry.nodes.allSatisfy({ !$0.id.isEmpty }), Set(geometry.nodes.map(\.id)).count == geometry.nodes.count else {
            throw AutomationError.invalidArgument("A geometry block requires at most 10,000 nodes with unique nonempty IDs")
        }
        let names = Dictionary(uniqueKeysWithValues: geometry.nodes.enumerated().map { ($0.element.id, internalName(blockID: block.id, index: $0.offset)) })
        var definitions: [WorkspaceEvaluator.Definition] = []
        for (index, node) in geometry.nodes.enumerated() {
            try Task.checkCancellation()
            let source = try expression(node, names: names, angleMode: engine.angleMode)
            _ = try engine.parse(source)
            let name = internalName(blockID: block.id, index: index)
            let label = "Geometry \(block.title.isEmpty ? String(block.id.uuidString.prefix(8)) : block.title) / \(node.label.isEmpty ? node.id : node.label)"
            definitions.append(.init(name: name, parameters: nil, expression: source, blockID: block.id, isGeometry: true, diagnosticLabel: label))
            if let spelling = node.symbol, !spelling.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let alias = try MathEngine.validatedIdentifier(spelling)
                guard !alias.hasPrefix("axiom_geometry_") else { throw AutomationError.invalidArgument("Geometry symbols may not use the internal axiom_geometry_ prefix") }
                definitions.append(.init(name: alias, parameters: nil, expression: name, blockID: block.id, isGeometry: true, diagnosticLabel: label + " (" + alias + ")"))
            }
        }
        return definitions
    }
    static func validate(_ value: MathValue) throws {
        if let point = value.pointValue, point.dimension == 2 { return }
        if value.geometryValue != nil { return }
        if let spatial = value.spatialValue, spatial.dimension == 2 { return }
        throw AutomationError.invalidArgument("A geometry node must produce one planar point, segment, vector, triangle or geometric object")
    }
    static func snapshot(_ geometry: GeometryDocument, blockID: UUID, engine: MathEngine) throws -> WorkspaceGeometryEvaluation {
        var values: [String: MathValue] = [:], rendered: [String: GeometryValue] = [:]
        var bindings: [String: MathValue] = [:], errors: [String: String] = [:]
        for (index, node) in geometry.nodes.enumerated() {
            try Task.checkCancellation()
            guard let value = engine.constants[internalName(blockID: blockID, index: index)] else { throw AutomationError.invalidArgument("Unresolved geometry node: \(node.label.isEmpty ? node.id : node.label)") }
            try validate(value); values[node.id] = value
            if let symbol = node.symbol, !symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                bindings[try MathEngine.validatedIdentifier(symbol)] = value
            }
            do { rendered[node.id] = try GeometryFunctionBridge.geometryValue(value) }
            catch is CancellationError { throw CancellationError() }
            catch { errors[node.id] = error.localizedDescription }
        }
        return .init(geometry: geometry, values: values, renderValues: rendered, bindings: bindings, renderErrors: errors)
    }

    private static func expression(_ node: GeometryNode, names: [String: String], angleMode: AngleMode) throws -> String {
        let expressions = node.parameterExpressions ?? [:]
        guard expressions.count <= 12, expressions.values.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf8.count <= 1_000_000 }) else {
            throw AutomationError.invalidArgument("Geometry parameter expressions must be nonempty and bounded")
        }
        var used = Set<String>()
        func call(_ name: String, _ arguments: [String]) -> String { "builtin(" + name.lowercased() + (arguments.isEmpty ? "" : "," + arguments.joined(separator: ",")) + ")" }
        func number(_ value: Double) throws -> String {
            guard value.isFinite else { throw AutomationError.invalidArgument("Stored geometry coordinates/parameters must be finite") }
            // real(exact) intentionally preserves a rational. Stored document
            // doubles need the explicit binary64 boundary already used by
            // WorkspaceActions.literal, including the sign of zero.
            let positive = call("real", [call("complex", [String(abs(value)), "0"])])
            return value.sign == .minus ? "-(" + positive + ")" : positive
        }
        func parameter(_ key: String, _ value: Double, radians: Bool = false) throws -> String {
            used.insert(key)
            guard let expression = expressions[key] else { return try number(value) }
            if radians && angleMode == .degrees { return call("radians", ["(" + expression + ")"]) }
            return "(" + expression + ")"
        }
        func reference(_ id: String) throws -> String {
            guard let name = names[id] else { throw GeometryError.missingObject(id) }; return name
        }
        func point(_ value: GeometryPoint, x: String, y: String) throws -> String {
            call("point", [try parameter(x, value.x), try parameter(y, value.y)])
        }
        let result: String
        switch node.construction {
        case .freePoint(let value): result = try point(value, x: "x", y: "y")
        case .line(let a, let b): result = call("line", [try reference(a), try reference(b)])
        case .segment(let a, let b): result = call("segment", [try reference(a), try reference(b)])
        case .vector(let a, let b): result = call("vector", [try reference(a), try reference(b)])
        case .angle(let a, let vertex, let b, let directed): result = call(directed ? "directedangle" : "angle", [try reference(a), try reference(vertex), try reference(b)])
        case .ray(let a, let b): result = call("ray", [try reference(a), try reference(b)])
        case .circle(let center, let through): result = call("circle", [try reference(center), try reference(through)])
        case .circleRadius(let center, let radius): result = call("circle", [try reference(center), try parameter("radius", radius)])
        case .midpoint(let a, let b): result = call("midpoint", [try reference(a), try reference(b)])
        case .parallel(let line, let point): result = call("parallel", [try reference(line), try reference(point)])
        case .perpendicular(let line, let point): result = call("perpendicular", [try reference(line), try reference(point)])
        case .perpendicularBisector(let a, let b): result = call("perpendicularbisector", [try reference(a), try reference(b)])
        case .angleBisector(let a, let vertex, let b, let external):
            let angle = call("angle", [try reference(a), try reference(vertex), try reference(b)])
            result = call("supportingline", [call("anglebisector", [angle, external ? "(1=1)" : "(1=0)"])])
        case .intersection(let a, let b, let branch):
            guard branch >= 0 else { throw GeometryError.invalid("Stored intersection branches are zero-based nonnegative indices") }
            result = call("intersection", [try reference(a), try reference(b), "(" + (try parameter("branch", Double(branch))) + ")+1"])
        case .polygon(let identifiers): result = call("polygon", ["[" + (try identifiers.map(reference)).joined(separator: ",") + "]"])
        case .pointOnLine(let object, let value), .pointOnSegment(let object, let value): result = call("glider", [try reference(object), try parameter("parameter", value)])
        case .pointOnCircle(let object, let value): result = call("gliderradians", [try reference(object), try parameter("angle", value, radians: true)])
        case .pointOnConic(let object, let value, let branch):
            result = call("gliderradians", [try reference(object), try parameter("parameter", value), try parameter("branch", Double(branch))])
        case .circumcircle(let a, let b, let c): result = call("circumcircle", [try reference(a), try reference(b), try reference(c)])
        case .arc(let center, let start, let end, let ccw): result = call("arccenter", [try reference(center), try reference(start), try reference(end), ccw ? "(1=1)" : "(1=0)"])
        case .conic(let conic):
            switch conic {
            case .ellipse(let center, let a, let b, let rotation):
                result = call("ellipseradians", [try point(center, x: "centerX", y: "centerY"), try parameter("a", a), try parameter("b", b), try parameter("rotation", rotation, radians: true)])
            case .hyperbola(let center, let a, let b, let rotation):
                result = call("hyperbolaradians", [try point(center, x: "centerX", y: "centerY"), try parameter("a", a), try parameter("b", b), try parameter("rotation", rotation, radians: true)])
            case .parabola(let vertex, let p, let rotation):
                result = call("parabolaradians", [try point(vertex, x: "vertexX", y: "vertexY"), try parameter("focalParameter", p), try parameter("rotation", rotation, radians: true)])
            case .quadratic(let a, let b, let c, let d, let e, let f):
                result = call("conic", [try parameter("a", a), try parameter("b", b), try parameter("c", c), try parameter("d", d), try parameter("e", e), try parameter("f", f)])
            }
        case .translate(let object, let dx, let dy):
            result = call("translate", [try reference(object), call("point", [try parameter("dx", dx), try parameter("dy", dy)])])
        case .rotate(let object, let center, let angle):
            // The stored literal angle is radians; expression parameters follow
            // document angle mode, as the ordinary rotate function does.
            let source = try parameter("angle", angle)
            let interpreted = expressions["angle"] == nil && angleMode == .degrees ? call("degrees", [source]) : source
            result = call("rotate", [try reference(object), try reference(center), interpreted])
        case .reflect(let object, let line): result = call("reflect", [try reference(object), try reference(line)])
        case .dilate(let object, let center, let factor): result = call("dilate", [try reference(object), try reference(center), try parameter("factor", factor)])
        case .expression(let source):
            guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, source.utf8.count <= 1_000_000 else { throw AutomationError.invalidArgument("A geometry expression must be nonempty and at most 1 MB") }
            result = source
        }
        let unknown = Set(expressions.keys).subtracting(used)
        guard unknown.isEmpty else { throw AutomationError.invalidArgument("Unknown parameters for this construction: " + unknown.sorted().joined(separator: ", ")) }
        return result
    }
}
