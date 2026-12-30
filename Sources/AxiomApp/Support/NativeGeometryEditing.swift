import Foundation
import AxiomAutomation
import AxiomDocument
import AxiomGeometry
import AxiomMath

enum NativeConicKind: String, CaseIterable, Identifiable {
    case ellipse, hyperbola, parabola, quadratic
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ellipse: "椭圆"
        case .hyperbola: "双曲线"
        case .parabola: "抛物线"
        case .quadratic: "一般二次曲线"
        }
    }
    var construction: GeometryConstruction {
        switch self {
        case .ellipse: .conic(.ellipse(center: .init(x: 0, y: 0), semiMajor: 2, semiMinor: 1, rotation: 0))
        case .hyperbola: .conic(.hyperbola(center: .init(x: 0, y: 0), semiTransverse: 2, semiConjugate: 1, rotation: 0))
        case .parabola: .conic(.parabola(vertex: .init(x: 0, y: 0), focalParameter: 1, rotation: 0))
        case .quadratic: .conic(.quadratic(a: 1, b: 0, c: 1, d: 0, e: 0, f: -1))
        }
    }
}

enum NativeGeometryCreationKind: String, Identifiable {
    case conic, glider
    var id: String { rawValue }
}

struct NativeGeometryParameter: Identifiable, Equatable {
    enum Unit: Equatable { case scalar, documentAngle, radians }
    let id: String
    let title: String
    let literal: Double
    var unit: Unit = .scalar
    var detail: String = ""

    func inputTitle(degrees: Bool) -> String {
        switch unit {
        case .scalar: title
        case .documentAngle: title + (degrees ? "（度）" : "（弧度）")
        case .radians: title + "（弧度）"
        }
    }
    var storedDescription: String {
        String(literal) + (unit == .scalar ? "" : " rad")
    }
}

struct NativeGeometryInput: Equatable {
    var text: String
    var linked: Bool = false
}

/// Editing does not write the document. A stale draft must be explicitly
/// rebased by the user before it can replace newer geometry.
struct NativeGeometryDraft: Equatable {
    var text: String
    var originalSource: String
    var angleUnit: String? = nil
    func check(currentSource: String, currentAngleUnit: String? = nil) throws {
        guard originalSource == currentSource else {
            throw GeometryError.invalid("几何文档已改变，输入仍已保留。请检查当前值，再选择“基于当前版本”。")
        }
        if let angleUnit, angleUnit != currentAngleUnit {
            throw GeometryError.invalid("文档的角度单位已改变，输入仍已保留。请按当前单位检查后选择“基于当前版本”。")
        }
    }
}

/// Field metadata and request adapters only. All expressions and constructed
/// objects are evaluated and validated by the shared workspace/geometry APIs.
enum NativeGeometryEditing {
    static func parameters(for construction: GeometryConstruction, values: [String: GeometryValue] = [:]) -> [NativeGeometryParameter] {
        func field(_ key: String, _ title: String, _ value: Double,
                   _ unit: NativeGeometryParameter.Unit = .scalar, _ detail: String = "") -> NativeGeometryParameter {
            .init(id: key, title: title, literal: value, unit: unit, detail: detail)
        }
        switch construction {
        case .freePoint(let p): return [field("x", "x", p.x), field("y", "y", p.y)]
        case .circleRadius(_, let radius): return [field("radius", "半径", radius)]
        case .intersection(_, _, let branch):
            return [field("branch", "交点分支", Double(branch), .scalar, "构造分支从 0 开始。")]
        case .pointOnLine(_, let t): return [field("parameter", "沿直线的距离", t)]
        case .pointOnSegment(_, let t):
            return [field("parameter", "线段参数", t, .scalar, "0 为起点，1 为终点；允许范围为 [0,1]。")]
        case .pointOnCircle(_, let angle): return [field("angle", "圆周角", angle, .documentAngle)]
        case .pointOnConic(let id, let t, let branch):
            let parameter: NativeGeometryParameter
            switch values[id] {
            case .conic(.ellipse)?:
                parameter = field("parameter", "椭圆参数 t", t, .radians, "x=a·cos(t)，y=b·sin(t)；此构造参数始终使用弧度。")
            case .conic(.hyperbola)?:
                parameter = field("parameter", "双曲参数 t", t, .scalar, "局部 x=分支·a·cosh(t)，y=b·sinh(t)。")
            case .conic(.parabola)?:
                parameter = field("parameter", "局部 y 坐标", t)
            default: parameter = field("parameter", "世界 x 坐标", t)
            }
            return [parameter, field("branch", "曲线分支", Double(branch), .scalar,
                "双曲线或一般二次曲线使用 +1 / −1；椭圆、抛物线保持 +1。")]
        case .translate(_, let dx, let dy): return [field("dx", "Δx", dx), field("dy", "Δy", dy)]
        case .rotate(_, _, let angle): return [field("angle", "旋转角", angle, .documentAngle)]
        case .dilate(_, _, let factor): return [field("factor", "比例", factor)]
        case .conic(let conic):
            switch conic {
            case .ellipse(let p, let a, let b, let rotation), .hyperbola(let p, let a, let b, let rotation):
                return [field("centerX", "中心 x", p.x), field("centerY", "中心 y", p.y),
                    field("a", "半轴 a（局部 x）", a), field("b", "半轴 b（局部 y）", b),
                    field("rotation", "旋转角", rotation, .documentAngle)]
            case .parabola(let p, let focal, let rotation):
                return [field("vertexX", "顶点 x", p.x), field("vertexY", "顶点 y", p.y),
                    field("focalParameter", "焦参数 p", focal, .scalar, "局部坐标满足 y²=4px；p 不能为 0。"),
                    field("rotation", "旋转角", rotation, .documentAngle)]
            case .quadratic(let a, let b, let c, let d, let e, let f):
                return [field("a", "A", a), field("b", "B", b), field("c", "C", c),
                    field("d", "D", d), field("e", "E", e), field("f", "F", f)]
            }
        default: return []
        }
    }

    static func gliderConstruction(hostID: String, value: GeometryValue) throws -> GeometryConstruction {
        switch value {
        case .line: return .pointOnLine(line: hostID, parameter: 0)
        case .segment: return .pointOnSegment(segment: hostID, parameter: 0.5)
        case .circle: return .pointOnCircle(circle: hostID, angle: 0)
        case .conic: return .pointOnConic(conic: hostID, parameter: 0, branch: 1)
        default: throw GeometryError.invalid("请选择直线、线段、圆或圆锥曲线作为滑动点的依附对象。")
        }
    }

    static func inputs(for fields: [NativeGeometryParameter], degrees: Bool) -> [String: NativeGeometryInput] {
        Dictionary(uniqueKeysWithValues: fields.map { field in
            let number = field.unit == .documentAngle && degrees ? field.literal * (180 / Double.pi) : field.literal
            return (field.id, NativeGeometryInput(text: String(number)))
        })
    }

    private static func resolve(_ inputs: [String: NativeGeometryInput], fields: [NativeGeometryParameter],
                                workspace: WorkspaceDocument) throws -> (values: [String: Double], expressions: [String: String]) {
        guard Set(inputs.keys) == Set(fields.map(\.id)) else { throw GeometryError.invalid("构造参数与所选类型不匹配，请重新检查输入。") }
        let engine = try WorkspaceEvaluator.makeEngine(workspace).0
        var values: [String: Double] = [:], expressions: [String: String] = [:]
        for field in fields {
            try Task.checkCancellation()
            guard let input = inputs[field.id] else { throw GeometryError.invalid("缺少参数：" + field.title) }
            let source = input.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !source.isEmpty else { throw GeometryError.invalid(field.title + " 不能为空。") }
            if input.linked {
                // The complete node is validated once by geometry.append, so
                // mutually dependent edits never expose a partial document.
                values[field.id] = field.literal
                expressions[field.id] = source
            } else {
                var value = try engine.evaluateReal(source)
                if field.unit == .documentAngle && workspace.settings.angleMode == "degrees" {
                    value *= Double.pi / 180
                }
                guard value.isFinite else { throw GeometryError.invalid(field.title + " 必须是有限数值。") }
                values[field.id] = value
            }
        }
        return (values, expressions)
    }

    static func conicNode(kind: NativeConicKind, inputs: [String: NativeGeometryInput],
                          label: String, symbol: String, workspace: WorkspaceDocument) throws -> GeometryNode {
        let resolved = try resolve(inputs, fields: parameters(for: kind.construction), workspace: workspace)
        let v = resolved.values
        let construction: GeometryConstruction
        switch kind {
        case .ellipse:
            construction = .conic(.ellipse(center: .init(x: v["centerX"]!, y: v["centerY"]!), semiMajor: v["a"]!, semiMinor: v["b"]!, rotation: v["rotation"]!))
        case .hyperbola:
            construction = .conic(.hyperbola(center: .init(x: v["centerX"]!, y: v["centerY"]!), semiTransverse: v["a"]!, semiConjugate: v["b"]!, rotation: v["rotation"]!))
        case .parabola:
            construction = .conic(.parabola(vertex: .init(x: v["vertexX"]!, y: v["vertexY"]!), focalParameter: v["focalParameter"]!, rotation: v["rotation"]!))
        case .quadratic:
            construction = .conic(.quadratic(a: v["a"]!, b: v["b"]!, c: v["c"]!, d: v["d"]!, e: v["e"]!, f: v["f"]!))
        }
        return try node(construction, expressions: resolved.expressions, label: label, symbol: symbol)
    }

    static func gliderNode(hostID: String, value: GeometryValue, inputs: [String: NativeGeometryInput],
                           label: String, symbol: String, workspace: WorkspaceDocument) throws -> GeometryNode {
        let initial = try gliderConstruction(hostID: hostID, value: value)
        let resolved = try resolve(inputs, fields: parameters(for: initial, values: [hostID: value]), workspace: workspace)
        let v = resolved.values
        let construction: GeometryConstruction
        switch initial {
        case .pointOnLine: construction = .pointOnLine(line: hostID, parameter: v["parameter"]!)
        case .pointOnSegment: construction = .pointOnSegment(segment: hostID, parameter: v["parameter"]!)
        case .pointOnCircle: construction = .pointOnCircle(circle: hostID, angle: v["angle"]!)
        case .pointOnConic:
            guard let branch = v["branch"], branch == 1 || branch == -1 else { throw GeometryError.invalid("曲线分支必须为 +1 或 −1。") }
            construction = .pointOnConic(conic: hostID, parameter: v["parameter"]!, branch: branch == 1 ? 1 : -1)
        default: throw GeometryError.invalid("该对象不能用作滑动点的依附对象。")
        }
        return try node(construction, expressions: resolved.expressions, label: label, symbol: symbol)
    }

    private static func node(_ construction: GeometryConstruction, expressions: [String: String],
                             label: String, symbol: String) throws -> GeometryNode {
        let name = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        return GeometryNode(label: label.trimmingCharacters(in: .whitespacesAndNewlines), construction: construction,
            symbol: name.isEmpty ? nil : try MathEngine.validatedIdentifier(name),
            parameterExpressions: expressions.isEmpty ? nil : expressions)
    }

    static func settingParameter(_ expression: String?, key: String, nodeID: String, in geometry: GeometryDocument,
                                 workspace: WorkspaceDocument, blockID: UUID) throws -> GeometryDocument {
        try mutate("setParameter", geometry: geometry, workspace: workspace, blockID: blockID,
            arguments: ["id": .string(nodeID), "parameter": .string(key), "expression": expression.map(JSONValue.string) ?? .null])
    }
    static func settingSymbol(_ symbol: String?, nodeID: String, in geometry: GeometryDocument,
                              workspace: WorkspaceDocument, blockID: UUID) throws -> GeometryDocument {
        try mutate("setSymbol", geometry: geometry, workspace: workspace, blockID: blockID,
            arguments: ["id": .string(nodeID), "symbol": symbol.map(JSONValue.string) ?? .null])
    }
    static func appending(_ node: GeometryNode, to geometry: GeometryDocument,
                          workspace: WorkspaceDocument, blockID: UUID) throws -> GeometryDocument {
        try mutate("append", geometry: geometry, workspace: workspace, blockID: blockID,
            arguments: ["node": try .from(node)])
    }
    private static func mutate(_ operation: String, geometry: GeometryDocument, workspace: WorkspaceDocument,
                               blockID: UUID, arguments: [String: JSONValue]) throws -> GeometryDocument {
        var request = arguments
        request["op"] = .string(operation)
        request["geometry"] = try .from(geometry)
        request["document"] = try .from(workspace)
        request["blockID"] = .string(blockID.uuidString)
        return try AutomationService().execute(.init(operation: "geometry", arguments: request)).decode(GeometryDocument.self)
    }
}
