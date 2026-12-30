import Foundation
import AxiomMath
import AxiomPlot
import AxiomDocument

/// Axiom's common plot grammar: ordinary expressions, relations, polar r=,
/// comma-separated parametric tuples, typed point data and explicit polyline
/// connections. No transport implements another parser.
public enum WorkspacePlotter {
    static func tuple(_ source: String) -> [String]? {
        let s = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.first == "(", s.last == ")" else { return nil }
        let inner = String(s.dropFirst().dropLast()); var level = 0; var pieces: [String] = []; var piece = ""
        for c in inner {
            if "([{".contains(c) { level += 1 }
            if ")]}".contains(c) { level -= 1 }
            if c == "," && level == 0 { pieces.append(piece); piece = "" } else { piece.append(c) }
        }
        pieces.append(piece)
        return pieces.count > 1 ? pieces : nil
    }
    public static func relation(_ source: String) -> (lhs: String, op: String, rhs: String)? {
        let normalized = source.replacingOccurrences(of: "≤", with: "<=").replacingOccurrences(of: "≥", with: ">=")
        let chars = Array(normalized); var depth = 0; var i = 0
        while i < chars.count {
            let c = chars[i]
            if "([{".contains(c) { depth += 1 }
            if ")]}".contains(c) { depth -= 1 }
            if depth == 0 && (c == "=" || c == "<" || c == ">") {
                let length = i + 1 < chars.count && chars[i + 1] == "=" ? 2 : 1
                return (String(chars[..<i]).trimmingCharacters(in: .whitespaces), String(chars[i..<(i + length)]), String(chars[(i + length)...]).trimmingCharacters(in: .whitespaces))
            }
            i += 1
        }
        return nil
    }
    static func residual(_ r: (lhs: String, op: String, rhs: String)) -> String {
        r.op.hasPrefix(">") ? "(\(r.rhs))-(\(r.lhs))" : "(\(r.lhs))-(\(r.rhs))"
    }
    public static func curve2D(source: String, document: WorkspaceDocument, bounds: PlotBounds2D, samples: Int = 256, mathModules: [any MathFunctionModule] = []) throws -> Curve2D {
        try bounds.validate()
        let (engine, _) = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules)
        let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let relationValue = relation(text)
        if relationValue == nil {
            let expression = try engine.parse(text)
            if let data = try PlotDataSource.evaluate(expression, engine: engine) { return try data.curve2D() }
            if case .call("point", let coordinates) = expression {
                guard coordinates.count == 2 else { throw PlotError.invalidArgument("A 2D parametric curve requires two coordinates") }
                return try PlotSampler2D.parametric(range: bounds.xMin...bounds.xMax, samples: samples) { t in
                    let v = ["t": t]
                    return Point2D(x: try engine.evaluateReal(coordinates[0], variables: v), y: try engine.evaluateReal(coordinates[1], variables: v))
                }
            }
        }
        if let r = relationValue {
            if r.op != "=" && r.op != "==" { throw AutomationError.invalidArgument("Use region2D for an inequality; a boundary alone is not its filled solution set") }
            if r.lhs == "r" {
                let e = try engine.parse(r.rhs)
                let degrees = document.settings.angleMode == "degrees"
                let end = degrees ? 360.0 : 2.0 * Double.pi
                return try PlotSampler2D.polar(range: 0...end, samples: samples, angleUnit: degrees ? .degrees : .radians) { theta in
                    return try engine.evaluateReal(e, variables: ["theta": theta])
                }
            }
            if r.lhs == "y" {
                let e = try engine.parse(r.rhs)
                if !e.symbols.contains("y") {
                    return try PlotSampler2D.explicit(bounds: bounds, samples: samples) { x in
                        var v: [String: Double] = [:]; v["x"] = x; return try engine.evaluateReal(e, variables: v)
                    }
                }
            }
            let e = try engine.parse(residual(r))
            return try PlotSampler2D.implicit(bounds: bounds, resolution: min(256, max(16, samples / 2))) { x, y in
                var v: [String: Double] = [:]; v["x"] = x; v["y"] = y; return try engine.evaluateReal(e, variables: v)
            }
        }
        let e = try engine.parse(text)
        return try PlotSampler2D.explicit(bounds: bounds, samples: samples) { x in
            var v: [String: Double] = [:]; v["x"] = x; return try engine.evaluateReal(e, variables: v)
        }
    }
    public static func region2D(source: String, document: WorkspaceDocument, bounds: PlotBounds2D, resolution: Int = 96, mathModules: [any MathFunctionModule] = []) throws -> Region2D {
        guard let relation = relation(source), ["<", "<=", ">", ">="].contains(relation.op) else { throw AutomationError.invalidArgument("Expected a two-dimensional inequality") }
        let (engine, _) = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules)
        let e = try engine.parse(residual(relation))
        return try PlotSampler2D.inequality(bounds: bounds, resolution: resolution) { x, y in
            var v: [String: Double] = [:]; v["x"] = x; v["y"] = y; return try engine.evaluateReal(e, variables: v)
        }
    }
    public static func mesh3D(source: String, document: WorkspaceDocument, bounds: PlotBounds3D, resolution: Int = 40, mathModules: [any MathFunctionModule] = []) throws -> Mesh3D {
        try bounds.validate()
        let (engine, _) = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules)
        if let tuple = tuple(source), tuple.count == 3 {
            let e = try tuple.map { try engine.parse($0) }
            return try MeshSampler3D.parametric(uRange: bounds.xMin...bounds.xMax, vRange: bounds.yMin...bounds.yMax, resolution: resolution) { u, v in
                var values: [String: Double] = [:]; values["u"] = u; values["v"] = v
                return Point3D(x: try engine.evaluateReal(e[0], variables: values), y: try engine.evaluateReal(e[1], variables: values), z: try engine.evaluateReal(e[2], variables: values))
            }
        }
        let r = relation(source)
        if let r, r.op != "=" && r.op != "==" { throw AutomationError.invalidArgument("Use region3D for a spatial inequality") }
        if r == nil || r?.lhs == "z" {
            let e = try engine.parse(r?.rhs ?? source)
            if !e.symbols.contains("z") {
                return try MeshSampler3D.explicit(xRange: bounds.xMin...bounds.xMax, yRange: bounds.yMin...bounds.yMax, resolution: resolution) { x, y in
                    var v: [String: Double] = [:]; v["x"] = x; v["y"] = y; return try engine.evaluateReal(e, variables: v)
                }
            }
        }
        let e = try engine.parse(r.map(residual) ?? source)
        return try MeshSampler3D.implicit(bounds: bounds, resolution: min(64, resolution)) { x, y, z in
            var v: [String: Double] = [:]; v["x"] = x; v["y"] = y; v["z"] = z; return try engine.evaluateReal(e, variables: v)
        }
    }
    public static func region3D(source: String, document: WorkspaceDocument, bounds: PlotBounds3D, resolution: Int = 24, mathModules: [any MathFunctionModule] = []) throws -> SpatialRegion {
        guard let r = relation(source), ["<", "<=", ">", ">="].contains(r.op) else { throw AutomationError.invalidArgument("Expected a three-dimensional inequality") }
        let (engine, _) = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules); let e = try engine.parse(residual(r))
        return try MeshSampler3D.inequality(bounds: bounds, resolution: resolution) { x, y, z in
            var v: [String: Double] = [:]; v["x"] = x; v["y"] = y; v["z"] = z; return try engine.evaluateReal(e, variables: v)
        }
    }
    public static func curve3D(source: String, document: WorkspaceDocument, range: ClosedRange<Double> = 0...(2 * Double.pi), samples: Int = 512, mathModules: [any MathFunctionModule] = []) throws -> Curve3D {
        let (engine, _) = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules)
        let expression = try engine.parse(source)
        if let data = try PlotDataSource.evaluate(expression, engine: engine) { return try data.curve3D() }
        guard case .call("point", let expressions) = expression, expressions.count == 3 else {
            throw AutomationError.invalidArgument("3D curve syntax: (x(t), y(t), z(t)), a typed point/list, or polyline(point-list)")
        }
        return try MeshSampler3D.curve(range: range, samples: samples) { t in
            var v: [String: Double] = [:]; v["t"] = t
            return Point3D(x: try engine.evaluateReal(expressions[0], variables: v), y: try engine.evaluateReal(expressions[1], variables: v), z: try engine.evaluateReal(expressions[2], variables: v))
        }
    }
}
