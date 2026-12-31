import Foundation

/// One-based nested list indices. The empty path is a scalar expression, not a
/// one-element list. Paths describe mathematical results, never plot samples.
public struct MathComponentPath: Codable, Hashable, Sendable {
    public let indices: [Int]
    public init(indices: [Int] = []) { self.indices = indices }
}

public enum MathComponentValueKind: String, Codable, Sendable {
    case scalar, point2D, point3D, spatial2D, spatial3D, angle2D, unknown
}

public struct MathComponentDescriptor: Codable, Equatable, Sendable {
    public let path: MathComponentPath
    public let label: String
    public let valueKind: MathComponentValueKind
    public let independentSymbols: Set<String>
    public init(path: MathComponentPath, label: String, valueKind: MathComponentValueKind = .unknown, independentSymbols: Set<String> = []) {
        self.path = path; self.label = label; self.valueKind = valueKind; self.independentSymbols = independentSymbols
    }
}

/// A structural plan holds the same engine snapshot, actual document bindings,
/// user definitions, and native dispatch metadata as ordinary evaluation. It
/// never chooses a coordinate at which to guess the number/type of results.
public struct MathComponentPlan: Sendable {
    public let source: String
    public let isList: Bool
    public let components: [MathComponentDescriptor]
    public let diagnostics: [String]
    public let independentSymbols: Set<String>
    let engine: MathEngine
    let nodes: [ComponentNode]
    let roots: [MathComponentPath: Int]
    let globalShapes: [String: ComponentShape]
    let structuralConstants: [String: MathValue]
    let candidates: Set<String>

    public func makeSession(maximumSteps: Int = 10_000_000, maximumEvaluations: Int = 1_000_000) throws -> MathComponentSession {
        try MathComponentSession(plan: self, maximumSteps: maximumSteps, maximumEvaluations: maximumEvaluations)
    }
}

/// A session is owned by one sampling task. Its mutable counters deliberately
/// do not claim Sendable: every component and every sample shares this budget.
public final class MathComponentSession {
    public private(set) var stepCount = 0
    public private(set) var evaluationCount = 0
    private let plan: MathComponentPlan
    private let maximumSteps: Int
    private let maximumEvaluations: Int

    init(plan: MathComponentPlan, maximumSteps: Int, maximumEvaluations: Int) throws {
        guard (1...1_000_000_000).contains(maximumSteps), (1...100_000_000).contains(maximumEvaluations) else {
            throw MathError.resourceLimit("A component session requires 1...1000000000 steps and 1...100000000 evaluations")
        }
        self.plan = plan; self.maximumSteps = maximumSteps; self.maximumEvaluations = maximumEvaluations
    }

    public func evaluate(path: MathComponentPath, variables: [String: Double] = [:]) throws -> MathValue {
        try evaluate(path: path, bindings: variables.mapValues(MathValue.real))
    }

    public func evaluate(path: MathComponentPath, bindings: [String: MathValue]) throws -> MathValue {
        try Task.checkCancellation()
        guard let root = plan.roots[path] else { throw MathError.domain("No planned component has path \(path.indices)") }
        guard evaluationCount < maximumEvaluations, stepCount < maximumSteps else {
            throw MathError.resourceLimit("The shared component evaluation budget is exhausted")
        }
        evaluationCount += 1
        let overrides = MathEngine.canonicalBindings(bindings)
        for (name, value) in overrides {
            if let expected = plan.structuralConstants[name], value != expected {
                throw MathError.unsupported("Binding \(name) changed a constant used to prove the component structure; create a new component plan")
            }
            if let shape = plan.globalShapes[name] {
                guard shape.accepts(value) else { throw MathError.unsupported("Binding \(name) changed the planned list shape or point dimension; create a new component plan") }
            } else if plan.candidates.contains(name), value.listValue != nil {
                throw MathError.unsupported("Independent coordinate \(name) must be atomic, not a new list dimension")
            }
        }
        var globals = MathEngine.canonicalBindings(plan.engine.constants)
        globals.merge(overrides) { _, new in new }
        var engine = plan.engine
        engine.options.maximumSteps = min(engine.options.maximumSteps, maximumSteps - stepCount)
        guard engine.options.maximumSteps > 0 else { throw MathError.resourceLimit("The shared component step budget is exhausted") }
        let evaluator = ExpressionEvaluator(engine: engine, globalBindings: globals, randomSource: plan.source, componentSelection: true)
        let frame = ComponentEvaluationFrame(nodes: plan.nodes, evaluator: evaluator, bindings: globals)
        defer { stepCount += evaluator.steps }
        let value = try frame.evaluate(root)
        guard value.listValue == nil else {
            throw MathError.unsupported("This operation returned an unplanned list shape. Bind that result to a document list or use a structurally known expression")
        }
        return try checked(value)
    }
}

indirect enum ComponentShape: Sendable, Equatable {
    case atom(MathComponentValueKind)
    case list([ComponentShape])

    init(_ value: MathValue) {
        if let values = value.listValue { self = .list(values.map(ComponentShape.init)) }
        else { self = .atom(Self.kind(value)) }
    }
    static func kind(_ value: MathValue) -> MathComponentValueKind {
        switch value {
        case .exact, .real, .complex, .boolean, .regressionParameter: return .scalar
        case .point(let point): return point.dimension == 2 ? .point2D : .point3D
        case .spatial(let primitive): return primitive.dimension == 2 ? .spatial2D : .spatial3D
        case .geometry(let primitive): return primitive.isAngle ? .angle2D : .spatial2D
        default: return .unknown
        }
    }
    func accepts(_ value: MathValue) -> Bool {
        switch self {
        case .atom(let kind):
            guard value.listValue == nil else { return false }
            return kind == .unknown || kind == Self.kind(value)
        case .list(let children):
            guard let list = value.listValue, list.count == children.count else { return false }
            return zip(children, list).allSatisfy { $0.accepts($1) }
        }
    }
}

struct ComponentBranch: Sendable { let condition: Int; let value: Int? }

struct ComponentNode: Sendable {
    enum Operation: Sendable {
        case literal(MathValue)
        case binding(String, path: [Int])
        case slot(Int)
        case list([Int])
        case unary(String, Int)
        case binary(String, Int, Int)
        case transposePower(Int, fallback: Int?)
        case call(String, [Int], builtinOnly: Bool, globals: [String: Int])
        case member(String, [Int])
        case choice([ComponentBranch], otherwise: Int?)
        case listControl(ListControlOperation)
        case listControlProjection(Int, path: [Int])
        case required([Int], value: Int)
        case projection(Int, path: [Int], shape: ComponentShape?)
        case selection(index: Int, candidates: [Int?])
        case sliceIndex(first: Int, last: Int?, count: Int, offset: Int)
        case sequenceIndices(start: Int, end: Int, step: Int?)
        case integral(integrand: Int, slot: Int, lower: Int, upper: Int)
    }
    let operation: Operation
    let symbols: Set<String>
    let kind: MathComponentValueKind
    let isBoolean: Bool

    var children: [Int] {
        switch operation {
        case .literal, .binding, .slot: return []
        case .list(let children): return children
        case .unary(_, let child): return [child]
        case .binary(_, let a, let b): return [a, b]
        case .transposePower(let a, let b): return [a] + (b.map { [$0] } ?? [])
        case .call(_, let values, _, let globals): return values + Array(globals.values)
        case .member(_, let values): return values
        case .choice(let branches, let otherwise):
            var result: [Int] = []
            for branch in branches { result.append(branch.condition); if let value = branch.value { result.append(value) } }
            if let otherwise { result.append(otherwise) }
            return result
        case .listControl(let operation): return operation.nodes
        case .listControlProjection(let root, _): return [root]
        case .required(let guards, let value): return guards + [value]
        case .projection(let source, _, _): return [source]
        case .selection(let index, let candidates): return [index] + candidates.compactMap { $0 }
        case .sliceIndex(let first, let last, _, _): return [first] + (last.map { [$0] } ?? [])
        case .sequenceIndices(let start, let end, let step): return [start, end] + (step.map { [$0] } ?? [])
        case .integral(let integrand, _, let lower, let upper): return [integrand, lower, upper]
        }
    }
}

/// Only graph structure is new here. Arithmetic, unary operations, members,
/// builtin functions and native overrides dispatch through the ordinary engine.
final class ComponentEvaluationFrame {
    var nodes: [ComponentNode]
    let evaluator: ExpressionEvaluator
    let bindings: [String: MathValue]
    let slots: [Int: MathValue]
    var cache: [Int: MathValue] = [:]
    // Stored alongside evaluated nodes, within this single sample only.
    var turns: [Int: RadianSource] = [:]
    var validatedShapes: [Int: ComponentShape] = [:]
    private var listControls: [Int: ListControlRuntime] = [:]
    init(nodes: [ComponentNode], evaluator: ExpressionEvaluator, bindings: [String: MathValue], slots: [Int: MathValue] = [:]) {
        self.nodes = nodes; self.evaluator = evaluator; self.bindings = bindings; self.slots = slots
    }

    func evaluate(_ index: Int, depth: Int = 0) throws -> MathValue {
        if let cached = cache[index] { return cached }
        try evaluator.consumeStep(depth: depth)
        let node = nodes[index]
        func child(_ id: Int) throws -> MathValue { try evaluate(id, depth: depth + 1) }
        let result: MathValue
        switch node.operation {
        case .literal(let value): result = try checked(value)
        case .binding(let name, let path):
            let value: MathValue
            if let binding = bindings[name] { value = binding }
            else if MathEngine.builtinConstantNames.contains(name) {
                value = try evaluator.evaluate(.symbol(name), variables: bindings, depth: depth + 1)
                if evaluator.engine.angleMode == .radians { turns[index] = .constant(name) }
            }
            else { throw MathError.undefinedSymbol(name) }
            result = try select(value, path: path)
        case .slot(let identifier):
            guard let value = slots[identifier] else { throw MathError.undefinedSymbol("bound integration variable") }
            result = value
        case .list(let values):
            result = .list(try values.map(child))
            if !turns.isEmpty { turns[index] = .members(values.map { turns[$0] }) }
        case .unary(let operation, let argument):
            result = try evaluator.applyUnary(operation, value: child(argument))
            if let source = turns[argument] { turns[index] = source.unary(operation) }
        case .binary(let operation, let left, let right):
            let a = try child(left)
            if operation == "and", try !truth(a) { result = .boolean(false) }
            else if operation == "or", try truth(a) { result = .boolean(true) }
            else {
                let b = try child(right)
                if operation == "and" || operation == "or" { result = .boolean(try truth(b)) }
                else {
                    result = try arithmetic(operation, a, b, matrixBackend: evaluator.engine.matrixBackend)
                    if let source = try RadianSource.combine(operation, a, b, turns[left], turns[right], result: result) {
                        turns[index] = source
                    }
                }
            }
        case .transposePower(let source, let fallback):
            let value = try child(source)
            if let matrix = value.matrixValue { result = .matrix(try matrix.transposed()) }
            else if let fallback { result = try arithmetic("^", value, child(fallback), matrixBackend: evaluator.engine.matrixBackend) }
            else { throw MathError.undefinedSymbol("T") }
        case .call(let name, let arguments, let builtinOnly, let overrides):
            let values = try arguments.map(child)
            let saved = evaluator.globalBindings, savedTurns = evaluator.globalTurns
            var evaluatedOverrides: [String: MathValue] = [:]
            for key in overrides.keys.sorted() { evaluatedOverrides[key] = try child(overrides[key]!) }
            defer { evaluator.globalBindings = saved; evaluator.globalTurns = savedTurns }
            evaluator.globalBindings.merge(evaluatedOverrides) { _, new in new }
            for (key, id) in overrides { evaluator.globalTurns[key] = turns[id] }
            let capture = RadianCapture()
            result = try evaluator.applyCall(name, values: values, variables: bindings, depth: depth, builtinOnly: builtinOnly,
                sources: turns.isEmpty ? [] : arguments.map { turns[$0] }, capture: capture)
            if let source = capture.source { turns[index] = source }
        case .member(let name, let arguments):
            let values = try arguments.map(child)
            guard let receiver = values.first else { throw MathError.domain("A member needs a receiver") }
            result = try evaluator.applyMember(name, receiver: receiver, arguments: Array(values.dropFirst()))
        case .choice(let branches, let otherwise):
            var selected = otherwise
            for branch in branches {
                if try truth(child(branch.condition)) { selected = branch.value; break }
            }
            guard let selected else { throw MathError.domain("This list component is absent from the active piecewise branch") }
            result = try child(selected)
            if let source = turns[selected] { turns[index] = source }
        case .listControl:
            let capture = RadianCapture()
            result = try listControl(index, depth: depth).value(capture: capture)
            if let source = capture.source { turns[index] = source }
        case .listControlProjection(let root, let path):
            let capture = RadianCapture()
            result = try listControl(root, depth: depth).value(path: path, capture: capture)
            if let source = capture.source { turns[index] = source }
        case .required(let arguments, let value):
            for argument in arguments { _ = try child(argument) }
            result = try child(value)
            if let source = turns[value] { turns[index] = source }
        case .projection(let source, let path, let shape):
            let value = try child(source)
            if let shape, validatedShapes[source] != shape {
                guard shape.accepts(value) else { throw MathError.unsupported("An operation changed its planned list shape or point dimension; create a new component plan") }
                validatedShapes[source] = shape
            }
            result = try select(value, path: path)
            if let original = turns[source] {
                var current: RadianSource? = original
                for i in path { current = current?.element(i-1) }
                turns[index] = current
            }
        case .selection(let selector, let candidates):
            let position = try BuiltinFunctions.integer(child(selector))
            guard position >= 1, position <= candidates.count else { throw MathError.domain("List indices start at 1 and must not exceed the list length") }
            guard let selected = candidates[position - 1] else { throw MathError.domain("The selected list item has no component at this nested path") }
            result = try child(selected)
            if let source = turns[selected] { turns[index] = source }
        case .sliceIndex(let first, let last, let count, let offset):
            let lower = try BuiltinFunctions.integer(child(first))
            let upper = try last.map { try BuiltinFunctions.integer(child($0)) } ?? count
            guard lower >= 1, upper >= 0, upper <= count else { throw MathError.domain("Slice indices start at 1 and the end must not exceed the list length") }
            guard lower <= upper, offset < upper - lower + 1 else { throw MathError.domain("This component is absent from the current slice") }
            result = .integer(Int64(lower + offset))
        case .sequenceIndices(let start, let end, let step):
            let a = try BuiltinFunctions.integer(child(start)), b = try BuiltinFunctions.integer(child(end))
            let stride = try step.map { try BuiltinFunctions.integer(child($0)) } ?? 1
            guard stride != 0 else { throw MathError.domain("Sequence step cannot be zero") }
            var values: [MathValue] = [], value = a
            while stride > 0 ? value <= b : value >= b {
                try evaluator.consumeStep(depth: depth)
                guard values.count < 100_000 else { throw MathError.resourceLimit("A sequence exceeds 100000 values") }
                values.append(.integer(Int64(value)))
                let next = value.addingReportingOverflow(stride)
                guard !next.overflow else { throw MathError.resourceLimit("Sequence index overflow") }
                value = next.partialValue
            }
            result = .list(values)
        case .integral(let integrand, let slot, let lower, let upper):
            let a = try child(lower).requireReal(), b = try child(upper).requireReal()
            result = try NumericalQuadrature.typed(lower: a, upper: b, tolerance: 1e-9, emptyShape: {
                try self.emptyIntegralShape(integrand)
            }) { coordinate in
                var local = self.slots; local[slot] = .real(coordinate)
                // A fresh cache is essential: these nodes now see a different
                // bound variable, while all probes retain the shared counter.
                let frame = ComponentEvaluationFrame(nodes: self.nodes, evaluator: self.evaluator, bindings: self.bindings, slots: local)
                return try frame.evaluate(integrand, depth: depth + 1)
            }.resolvedValue()
        }
        let value = try checked(result)
        cache[index] = value
        return value
    }

    private func listControl(_ index: Int, depth: Int) throws -> ListControlRuntime {
        if let cached = listControls[index] { return cached }
        guard case .listControl(let operation) = nodes[index].operation else {
            throw MathError.unsupported("A delayed list control requires its original structural operation")
        }
        let runtime = ListControlRuntime(operation: operation, frame: self, depth: depth)
        listControls[index] = runtime
        return runtime
    }

    private func select(_ value: MathValue, path: [Int]) throws -> MathValue {
        var selected = value
        for index in path {
            guard let values = selected.listValue, index >= 1, index <= values.count else {
                throw MathError.domain("This one-based list component is absent at the current input")
            }
            selected = values[index - 1]
        }
        return try checked(selected)
    }
}
