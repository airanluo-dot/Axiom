import Foundation
import AxiomMath
import AxiomGeometry
import AxiomDocument

extension AutomationService {
    func geometryOperation(_ arguments: [String: JSONValue]) throws -> JSONValue {
        let op = try arguments.string("op", default: "evaluate")
        if op == "conicIntersections" {
            guard let first = arguments["first"], let second = arguments["second"] else { throw AutomationError.invalidArgument("first and second must contain GeometryConic objects") }
            return try .from(GeometryOperations.conicIntersections(first.decode(GeometryConic.self), second.decode(GeometryConic.self), tolerance: arguments.number("tolerance", default: 1e-10)))
        }
        let document = try workspace(arguments)
        let blockID: UUID?
        if let value = arguments["blockID"] {
            guard let spelling = value.stringValue, let id = UUID(uuidString: spelling) else { throw AutomationError.invalidArgument("blockID must be a UUID") }
            blockID = id
        } else { blockID = nil }
        var geometry: GeometryDocument
        if let value = arguments["geometry"] { geometry = try value.decode(GeometryDocument.self) }
        else if let blockID, let block = document.blocks.first(where: { $0.id == blockID && $0.kind == .geometry }) { geometry = try WorkspaceGeometryBindings.decode(block) }
        else { throw AutomationError.invalidArgument("Supply geometry, or a document with the geometry blockID") }
        func evaluated() throws -> WorkspaceGeometryEvaluation {
            try WorkspaceGeometryEvaluator.evaluate(geometry, in: document, blockID: blockID, mathModules: mathModules)
        }
        func nodeIndex() throws -> Int {
            let id = try arguments.string("id")
            guard let index = geometry.nodes.firstIndex(where: { $0.id == id }) else { throw GeometryError.missingObject(id) }
            return index
        }
        switch op {
        case "evaluate":
            let result = try evaluated()
            guard result.renderErrors.isEmpty else { throw AutomationError.invalidArgument(result.renderErrors.values.sorted().joined(separator: "; ")) }
            return try .from(result.renderValues)
        case "bindings": return try .from(evaluated())
        case "claims":
            let claims = try arguments["claims"].map { try $0.decode([GeometryClaim].self) } ?? geometry.claims ?? []
            return try .from(WorkspaceGeometryEvaluator.claims(claims, in: geometry, workspace: document, blockID: blockID,
                tolerance: arguments.number("tolerance", default: geometry.claimTolerance ?? 1e-9), mathModules: mathModules))
        case "measure", "property":
            let id = try arguments.string("id"), result = try evaluated()
            guard let value = result.values[id] else { throw GeometryError.missingObject(id) }
            let property = try arguments.string(op == "measure" ? "measurement" : "property")
            let measured = try WorkspaceGeometryEvaluator.property(property, of: value)
            if op == "measure" { return .number(try measured.requireReal()) }
            return .object(["value": try .from(measured), "text": .string(measured.description), "exact": .bool(measured.isExact)])
        case "intersections", "typedIntersections":
            let result = try evaluated(), firstID = try arguments.string("firstID"), secondID = try arguments.string("secondID")
            guard let first = result.values[firstID] else { throw GeometryError.missingObject(firstID) }
            guard let second = result.values[secondID] else { throw GeometryError.missingObject(secondID) }
            var engine = MathEngine(); NumericalFunctionBridge.install(into: &engine)
            let value = try engine.evaluate("builtin(intersections,firstObject,secondObject)", bindings: ["firstObject": first, "secondObject": second])
            if op == "typedIntersections" { return try .from(value) }
            guard let points = value.listValue else { throw AutomationError.invalidArgument("Intersection backend did not return points") }
            return try .from(points.map { try GeometryFunctionBridge.point($0) })
        case "constraints":
            return try .from(WorkspaceGeometryEvaluator.solveConstraints(geometry, in: document, blockID: blockID,
                maxIterations: arguments.integer("iterations", default: 100, range: 1...10000),
                tolerance: arguments.number("tolerance", default: 1e-8), mathModules: mathModules))
        case "residuals": return try .from(WorkspaceGeometryEvaluator.residuals(geometry, in: document, blockID: blockID, mathModules: mathModules))
        case "move":
            return try .from(WorkspaceGeometryEvaluator.movingPoint(arguments.string("id"), to: GeometryPoint(x: arguments.number("x"), y: arguments.number("y")),
                in: geometry, workspace: document, blockID: blockID, mathModules: mathModules))
        case "append":
            guard let node = arguments["node"] else { throw AutomationError.invalidArgument("node is required") }
            geometry.nodes.append(try node.decode(GeometryNode.self))
            _ = try evaluated(); return try .from(geometry)
        case "setParameter":
            let index = try nodeIndex(), key = try arguments.string("parameter")
            guard let value = arguments["expression"] else { throw AutomationError.invalidArgument("expression must be a string, or null to restore the stored literal") }
            if value == .null { geometry.nodes[index].parameterExpressions?[key] = nil }
            else if let expression = value.stringValue { geometry.nodes[index].parameterExpressions = (geometry.nodes[index].parameterExpressions ?? [:]).merging([key: expression]) { _, replacement in replacement } }
            else { throw AutomationError.invalidArgument("expression must be a string or null") }
            if geometry.nodes[index].parameterExpressions?.isEmpty == true { geometry.nodes[index].parameterExpressions = nil }
            _ = try evaluated(); return try .from(geometry)
        case "setSymbol":
            let index = try nodeIndex()
            guard let value = arguments["symbol"] else { throw AutomationError.invalidArgument("symbol must be a name, or null to remove the binding") }
            if value == .null { geometry.nodes[index].symbol = nil }
            else if let spelling = value.stringValue { geometry.nodes[index].symbol = try MathEngine.validatedIdentifier(spelling) }
            else { throw AutomationError.invalidArgument("symbol must be a string or null") }
            _ = try evaluated(); return try .from(geometry)
        default: throw AutomationError.invalidArgument("Unknown geometry op: " + op)
        }
    }
}
