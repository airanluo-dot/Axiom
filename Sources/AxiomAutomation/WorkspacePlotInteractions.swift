import Foundation
import AxiomMath
import AxiomPlot
import AxiomDocument

public struct PlotInteractionMember: Codable, Sendable, Equatable {
    public let index: Int
    public let path: [Int]
    public let point: Point2D?
    public let dragAxes: [String]
    public let xTarget: String?
    public let yTarget: String?
    public let pointTarget: String?
    public let literalAxes: [String]
    public let canClick: Bool
    public let diagnostic: String?
}

public struct PlotInteractionDescription: Codable, Sendable, Equatable {
    public let blockID: UUID
    public let members: [PlotInteractionMember]
}

/// Human gestures and Agent requests use the same original component paths,
/// typed assignments and document validation. No inverse-function guess is used.
public enum WorkspacePlotInteractions {
    public static func describe(blockID: UUID, in document: WorkspaceDocument,
        mathModules: [any MathFunctionModule] = [], preparedEngine: MathEngine? = nil) throws -> PlotInteractionDescription {
        let block = try graph(blockID, in: document), configuration = block.interaction ?? .init()
        let engine = try preparedEngine ?? WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        let ast = try engine.parse(block.source)
        let clickable = clean(configuration.clickAction) != nil
        if case .call("polyline", _) = ast, !engine.functionNames.contains("polyline"),
           let connected = try PlotDataSource.evaluate(ast, engine: engine), connected.connected {
            return .init(blockID: blockID, members: [.init(index: 1, path: [], point: nil, dragAxes: [],
                xTarget: nil, yTarget: nil, pointTarget: nil, literalAxes: [], canClick: clickable, diagnostic: nil)])
        }
        let parsed = try sourcePlan(block.source, engine: engine)
        let plan = try parsed.engine.componentPlan(parsed.source, independentVariables: ["x", "y", "z", "t", "u", "v", "r", "theta", "rho", "phi"])
        let session = try plan.makeSession(maximumSteps: 1_000_000, maximumEvaluations: 1024)
        var members: [PlotInteractionMember] = []
        for (ordinal, component) in plan.components.enumerated() {
            try Task.checkCancellation()
            var point: Point2D?, issue: String?
            if component.independentSymbols.isEmpty, component.valueKind == .point2D {
                do {
                    let value = try session.evaluate(path: component.path)
                    if let value = value.pointValue, let x = try value.x.projectedReal(), let y = try value.y.projectedReal(), x.isFinite, y.isFinite {
                        point = .init(x: x, y: y)
                    }
                } catch is CancellationError { throw CancellationError() }
                catch MathError.resourceLimit(let text) { throw MathError.resourceLimit(text) }
                catch { issue = error.localizedDescription }
            }
            var xTarget = clean(configuration.xTarget), yTarget = clean(configuration.yTarget), pointTarget: String?
            var literalAxes: [String] = []
            if point != nil, configuration.dragMode != .none, xTarget == nil, yTarget == nil {
                if let target = try assignmentBinding(ast, path: component.path.indices, engine: engine), target.value.pointValue?.dimension == 2 {
                    pointTarget = target.target
                } else if let selected = selectedPoint(ast, path: component.path.indices), case .call("point", let coordinates) = selected.node, coordinates.count == 2 {
                    for axis in 0..<2 {
                        let source = coordinates[axis]
                        let target = try binding(source, path: selected.remainder, engine: engine)
                        if axis == 0 { xTarget = target } else { yTarget = target }
                        if target == nil, literalCoordinate(source, path: selected.remainder) { literalAxes.append(axis == 0 ? "x" : "y") }
                    }
                }
            }
            if configuration.dragMode == .automatic, xTarget != nil, xTarget == yTarget { yTarget = nil }
            var axes: [String] = []
            if point != nil, configuration.dragMode != .none {
                if configuration.dragMode != .y, xTarget != nil || pointTarget != nil || literalAxes.contains("x") { axes.append("x") }
                if configuration.dragMode != .x, yTarget != nil || pointTarget != nil || literalAxes.contains("y") { axes.append("y") }
                if axes.isEmpty { issue = "No editable point coordinate could be inferred. Configure explicit coordinate targets for this point." }
            }
            members.append(.init(index: ordinal + 1, path: component.path.indices, point: point, dragAxes: axes,
                xTarget: xTarget, yTarget: yTarget, pointTarget: pointTarget, literalAxes: literalAxes,
                canClick: clickable, diagnostic: issue))
        }
        return .init(blockID: blockID, members: members)
    }

    public static func click(blockID: UUID, path: [Int] = [], in document: WorkspaceDocument,
        mathModules: [any MathFunctionModule] = []) throws -> WorkspaceDocument {
        let block = try graph(blockID, in: document)
        guard let source = clean(block.interaction?.clickAction) else { throw AutomationError.invalidArgument("This graph has no click action") }
        let member = try member(blockID, path: path, document: document, mathModules: mathModules)
        var changed = try WorkspaceEvaluator.performAction(source, in: document, context: .click(index: member.index), mathModules: mathModules)
        changed.revision = UUID()
        return try changed.validated()
    }

    public static func drag(blockID: UUID, path: [Int] = [], to position: Point2D, in document: WorkspaceDocument,
        mathModules: [any MathFunctionModule] = []) throws -> WorkspaceDocument {
        guard position.isFinite else { throw AutomationError.invalidArgument("Dragged coordinates must be finite") }
        let block = try graph(blockID, in: document)
        let selected = try member(blockID, path: path, document: document, mathModules: mathModules)
        guard let previous = selected.point, !selected.dragAxes.isEmpty else { throw AutomationError.notSupported("This member is not an editable two-dimensional point") }
        let x = selected.dragAxes.contains("x") ? position.x : previous.x
        let y = selected.dragAxes.contains("y") ? position.y : previous.y
        let nextPoint = try MathPoint([.real(x), .real(y)])
        var assignments: [String] = []
        if let target = selected.pointTarget {
            assignments.append(target + " -> " + (try WorkspaceActions.literal(.point(nextPoint))))
        } else {
            if selected.dragAxes.contains("x"), let target = selected.xTarget { assignments.append(target + " -> " + (try WorkspaceActions.literal(.real(x)))) }
            if selected.dragAxes.contains("y"), let target = selected.yTarget { assignments.append(target + " -> " + (try WorkspaceActions.literal(.real(y)))) }
        }
        var changed = document
        if !assignments.isEmpty {
            changed = try WorkspaceEvaluator.performAction(assignments.joined(separator: ", "), in: changed,
                context: .click(index: selected.index), mathModules: mathModules)
        }
        let literals = selected.literalAxes.filter(selected.dragAxes.contains)
        if !literals.isEmpty {
            let engine = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
            let ast = try engine.parse(block.source)
            let replacement = try replaceLiteralPoint(ast, path: path, destination: .init(x: x, y: y),
                                                      previous: previous, axes: literals)
            guard let index = changed.blocks.firstIndex(where: { $0.id == blockID }) else { throw AutomationError.invalidArgument("The graph no longer exists") }
            changed.blocks[index].source = replacement.description
        }
        changed.revision = UUID()
        _ = try changed.validated()
        let updated = try describe(blockID: blockID, in: changed, mathModules: mathModules)
        guard updated.members.contains(where: { $0.path == path && $0.point != nil }) else {
            throw AutomationError.invalidArgument("The coordinate edit makes the original point undefined or changes its component identity")
        }
        return changed
    }

    private static func member(_ blockID: UUID, path: [Int], document: WorkspaceDocument,
        mathModules: [any MathFunctionModule]) throws -> PlotInteractionMember {
        guard let result = try describe(blockID: blockID, in: document, mathModules: mathModules).members.first(where: { $0.path == path }) else {
            throw AutomationError.invalidArgument("No graph component has the requested original list path")
        }
        return result
    }

    private static func graph(_ id: UUID, in document: WorkspaceDocument) throws -> MathBlock {
        _ = try document.validated()
        guard let block = document.blocks.first(where: { $0.id == id }), block.enabled, [.plot2D, .plot3D].contains(block.kind) else {
            throw AutomationError.invalidArgument("An enabled two- or three-dimensional graph is required")
        }
        return block
    }

    private static func sourcePlan(_ source: String, engine: MathEngine) throws -> (source: String, engine: MathEngine) {
        var result = engine
        if let relation = WorkspacePlotter.relation(source) {
            let left = MathEngine.canonicalIdentifier(relation.lhs)
            if ["y", "z", "r"].contains(left), ["=", "=="].contains(relation.op) {
                let names = left == "r" ? ["theta"] : left == "z" ? ["x", "y"] : ["x"]
                for name in names { result.removeVariable(name: name) }
                return (relation.rhs, result)
            }
            for name in ["x", "y", "z", "r", "theta", "rho", "phi"] { result.removeVariable(name: name) }
            return ("(\(relation.lhs))-(\(relation.rhs))", result)
        }
        return (source, result)
    }

    private static func selectedPoint(_ node: MathExpression, path: [Int]) -> (node: MathExpression, remainder: [Int])? {
        if case .list(let values) = node, let first = path.first {
            guard values.indices.contains(first - 1) else { return nil }
            return selectedPoint(values[first - 1], path: Array(path.dropFirst()))
        }
        if case .call("point", _) = node { return (node, path) }
        return nil
    }

    private static func binding(_ source: MathExpression, path: [Int], engine: MathEngine) throws -> String? {
        guard let result = try assignmentBinding(source, path: path, engine: engine), try result.value.projectedReal()?.isFinite == true else { return nil }
        return result.target
    }

    private static func assignmentBinding(_ source: MathExpression, path: [Int], engine: MathEngine) throws -> (target: String, value: MathValue)? {
        var target: String, value: MathValue
        switch source {
        case .symbol(let spelling):
            let name = MathEngine.canonicalIdentifier(spelling)
            guard engine.constants[name] != nil else { return nil }
            target = name; value = try engine.evaluate(source)
        case .call("at", let arguments) where arguments.count == 2 && !engine.customFunctionNames.contains("at"):
            guard let parent = try assignmentBinding(arguments[0], path: [], engine: engine) else { return nil }
            let index = try engine.evaluate(arguments[1]).requireReal()
            guard index.isFinite, index.rounded() == index, index >= 1, index <= 100_000,
                  let list = parent.value.listValue, list.indices.contains(Int(index) - 1) else { return nil }
            target = parent.target + "[\(Int(index))]"; value = list[Int(index) - 1]
        default: return nil
        }
        for index in path {
            // Scalar coordinates broadcast across a point family. Editing that
            // source changes every member using it, preserving the equation.
            guard let list = value.listValue else { break }
            guard list.indices.contains(index - 1) else { return nil }
            value = list[index - 1]; target += "[\(index)]"
        }
        return (target, value)
    }

    private static func literalCoordinate(_ source: MathExpression, path: [Int]) -> Bool {
        if case .list(let values) = source, let first = path.first, values.indices.contains(first - 1) {
            return literalCoordinate(values[first - 1], path: Array(path.dropFirst()))
        }
        return numericLiteral(source)
    }

    private static func numericLiteral(_ node: MathExpression) -> Bool {
        switch node {
        case .number, .real: return true
        case .unary(let op, let value) where op == "+" || op == "-": return numericLiteral(value)
        case .binary(let op, let a, let b) where ["+", "-", "*", "/", "^"].contains(op): return numericLiteral(a) && numericLiteral(b)
        default: return false
        }
    }

    private static func replaceLiteralPoint(_ node: MathExpression, path: [Int], destination: Point2D,
                                            previous: Point2D, axes: [String]) throws -> MathExpression {
        if case .list(var values) = node, let first = path.first, values.indices.contains(first - 1) {
            values[first - 1] = try replaceLiteralPoint(values[first - 1], path: Array(path.dropFirst()), destination: destination, previous: previous, axes: axes)
            return .list(values)
        }
        guard case .call("point", var values) = node, values.count == 2 else { throw AutomationError.notSupported("This point is not a directly editable literal") }
        if axes.contains("x") { values[0] = try replaceLiteralCoordinate(values[0], path: path, with: destination.x, previous: previous.x) }
        if axes.contains("y") { values[1] = try replaceLiteralCoordinate(values[1], path: path, with: destination.y, previous: previous.y) }
        return .call("point", values)
    }

    private static func replaceLiteralCoordinate(_ node: MathExpression, path: [Int], with coordinate: Double,
                                                 previous: Double) throws -> MathExpression {
        if case .list(var values) = node, let first = path.first, values.indices.contains(first - 1) {
            values[first - 1] = try replaceLiteralCoordinate(values[first - 1], path: Array(path.dropFirst()), with: coordinate, previous: previous)
            return .list(values)
        }
        guard numericLiteral(node) else { throw AutomationError.notSupported("This coordinate is not a directly editable literal") }
        // The projected Double of an untouched axis may stand for 1/3 or
        // a much more precise decimal. Never feed its projection back into
        // the source unless the stored literal has exactly the same value.
        if coordinate == previous {
            let exact: Rational
            switch node {
            case .number(let value): exact = value
            case .unary("-", .number(let value)): exact = -value
            default: return node
            }
            guard !exact.isInteger, try Rational(decimal: String(coordinate)) == exact else { return node }
        }
        // This transient node is serialized immediately, never evaluated.
        // The shared parser reads the shortest round-tripping decimal back
        // as an exact value, without displaying its expanded numerator.
        return .real(coordinate)
    }

    private static func clean(_ text: String?) -> String? {
        guard let result = text?.trimmingCharacters(in: .whitespacesAndNewlines), !result.isEmpty else { return nil }
        return result
    }
}
