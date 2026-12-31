import Foundation

/// Captured expression structure, not a sampled value or a new argument axis.
/// A graph parameter may retain separately selectable list members; ordinary
/// calls capture values only after their original eager argument evaluation.
indirect enum ListControlBinding: Sendable {
    case value(MathValue)
    case captured(MathValue, RadianSource)
    case node(Int)
    case list([ListControlBinding])

    var nodes: [Int] {
        switch self {
        case .value, .captured: return []
        case .node(let id): return [id]
        case .list(let children): return children.flatMap(\.nodes)
        }
    }
}

/// Shared metadata for delayed execution and shape-only planning. Consulting
/// it never evaluates a selected or unselected argument.
func listControlScalarArity(_ rawName: String) -> ClosedRange<Int>? {
    let name = rawName.lowercased()
    if BuiltinFunctions.scalarUnaryNames.contains(name) { return 1...1 }
    if BuiltinFunctions.scalarBinaryNames.contains(name) { return 2...2 }
    if name == "round" || name == "log" { return 1...2 }
    if name == "clamp" { return 3...3 }
    if name.hasPrefix("log_"), Double(name.dropFirst(4)) != nil { return 1...1 }
    return nil
}

struct ListControlOperation: Sendable {
    enum Kind: Sendable {
        case logical(String, right: MathExpression)
        case conditional(value: MathExpression, otherwise: MathExpression?)
    }
    let kind: Kind
    let condition: ListControlBinding
    let locals: [String: ListControlBinding]
    let globals: [String: ListControlBinding]

    var nodes: [Int] {
        condition.nodes + locals.values.flatMap(\.nodes) + globals.values.flatMap(\.nodes)
    }
}

/// One delayed structure can be shared by several selected result positions.
/// Resolving its structure never visits the elements of a literal list.
private final class DeferredControlTree {
    enum Shape { case atom(Int), list([DeferredControlTree]) }
    private var build: (() throws -> Shape)?
    private var resolved: Shape?
    private var resolving = false

    init(_ build: @escaping () throws -> Shape) { self.build = build }
    init(_ shape: Shape) { resolved = shape }

    func shape() throws -> Shape {
        if let resolved { return resolved }
        guard !resolving, let build else { throw MathError.resourceLimit("Cyclic delayed list structure") }
        resolving = true
        defer { resolving = false }
        let value = try build()
        resolved = value
        self.build = nil
        return value
    }
}

/// Runtime structure selection shares the existing atomic component frame,
/// evaluator, budgets, cache and function state. It never creates a public
/// sampling session or substitutes individual list items for all parameters.
final class ListControlRuntime {
    private let builder: ListControlBuilder
    private let root: DeferredControlTree

    init(operation: ListControlOperation, frame: ComponentEvaluationFrame, depth: Int) {
        builder = ListControlBuilder(frame: frame, depth: depth)
        root = builder.root(operation)
    }

    func value(path: [Int] = []) throws -> MathValue { try evaluated(path: path).value }
    func evaluated(path: [Int] = []) throws -> EvaluatedMathValue { try builder.evaluated(root, path: path) }
}

private final class ListControlBuilder {
    private struct Context {
        var values: [String: MathValue]
        var globalValues: [String: MathValue]
        var valueSources: [String: RadianSource]
        var globalSources: [String: RadianSource]
        var locals: [String: DeferredControlTree]
        var globals: [String: DeferredControlTree]
    }

    private unowned let frame: ComponentEvaluationFrame
    private let depth: Int

    init(frame: ComponentEvaluationFrame, depth: Int) {
        self.frame = frame
        self.depth = depth
    }

    func root(_ operation: ListControlOperation) -> DeferredControlTree {
        let context = Context(values: frame.bindings, globalValues: frame.evaluator.globalBindings,
                              valueSources: frame.evaluator.localTurns, globalSources: frame.evaluator.globalTurns,
                              locals: operation.locals.mapValues(binding), globals: operation.globals.mapValues(binding))
        let condition = binding(operation.condition)
        switch operation.kind {
        case .logical(let name, let right): return logical(name, condition, expression(right, context: context, depth: depth + 1))
        case .conditional(let value, let otherwise):
            return choose(condition, expression(value, context: context, depth: depth + 1),
                          otherwise.map { expression($0, context: context, depth: depth + 1) })
        }
    }

    func evaluated(_ root: DeferredControlTree, path: [Int]) throws -> EvaluatedMathValue {
        var selected = root
        for index in path {
            guard case .list(let children) = try selected.shape(), index >= 1, index <= children.count else {
                throw MathError.unsupported("The selected logical or conditional result changed its planned list shape")
            }
            selected = children[index - 1]
        }
        return try materialized(selected)
    }

    private func node(_ operation: ComponentNode.Operation, kind: MathComponentValueKind = .unknown) throws -> Int {
        try Task.checkCancellation()
        guard frame.nodes.count < 250_000 else { throw MathError.resourceLimit("Delayed list evaluation exceeded 250000 expression nodes") }
        frame.nodes.append(.init(operation: operation, symbols: [], kind: kind, isBoolean: false))
        return frame.nodes.count - 1
    }

    private func binding(_ value: ListControlBinding) -> DeferredControlTree {
        switch value {
        case .value(let value): return DeferredControlTree { try self.literal(value).shape() }
        case .captured(let value, let source): return DeferredControlTree { try self.literal(value, source: source).shape() }
        case .node(let id): return DeferredControlTree { try self.observed(id).shape() }
        case .list(let children): return DeferredControlTree(.list(children.map(binding)))
        }
    }

    private func capturedNode(_ input: EvaluatedMathValue) throws -> Int {
        let id = try node(.literal(input.value), kind: ComponentShape.kind(input.value))
        frame.capturedTurns[id] = input.source
        return id
    }

    private func literal(_ input: EvaluatedMathValue) throws -> DeferredControlTree {
        try literal(input.value, source: input.source)
    }

    private func literal(_ value: MathValue, source: RadianSource? = nil) throws -> DeferredControlTree {
        if let values = value.listValue {
            guard values.count <= 100_000 else { throw MathError.resourceLimit("A delayed list exceeds 100000 entries") }
            return DeferredControlTree(.list(values.enumerated().map { index, value in
                DeferredControlTree { try self.literal(value, source: source?.element(index)).shape() }
            }))
        }
        return DeferredControlTree(.atom(try capturedNode(.init(value, source: source))))
    }

    private func observed(_ id: Int) throws -> DeferredControlTree {
        let value = try frame.evaluate(id, depth: depth + 1)
        guard let values = value.listValue else { return DeferredControlTree(.atom(id)) }
        guard values.count <= 100_000 else { throw MathError.resourceLimit("A delayed list exceeds 100000 entries") }
        return DeferredControlTree(.list(values.indices.map { index in
            DeferredControlTree {
                let child = try self.node(.projection(id, path: [index + 1], shape: nil))
                return try self.observed(child).shape()
            }
        }))
    }

    private func materialize(_ tree: DeferredControlTree) throws -> MathValue {
        try materialized(tree).value
    }

    private func materialized(_ tree: DeferredControlTree) throws -> EvaluatedMathValue {
        try Task.checkCancellation()
        switch try tree.shape() {
        case .atom(let id):
            let value = try frame.evaluate(id, depth: depth + 1)
            return .init(value, source: frame.capturedTurns[id])
        case .list(let children):
            let output = EvaluatedMathValue.list(try children.map(materialized))
            return .init(try checked(output.value), source: output.source)
        }
    }

    /// A demanded list must match the control axis. An atom broadcasts. The
    /// check itself stays delayed, so an entirely unused branch has no shape
    /// lookup, callback, undefined symbol or dimension error.
    private func item(_ tree: DeferredControlTree, at index: Int, count: Int) -> DeferredControlTree {
        DeferredControlTree {
            switch try tree.shape() {
            case .atom: return try tree.shape()
            case .list(let children):
                guard children.count == count else { throw MathError.dimensionMismatch("Broadcast lists must have equal lengths") }
                return try children[index].shape()
            }
        }
    }

    private func logical(_ operation: String, _ left: DeferredControlTree, _ right: DeferredControlTree) -> DeferredControlTree {
        DeferredControlTree {
            switch try left.shape() {
            case .list(let children):
                return .list(children.indices.map { self.logical(operation, children[$0], self.item(right, at: $0, count: children.count)) })
            case .atom(let id):
                let first = try truth(self.frame.evaluate(id, depth: self.depth + 1))
                if operation == "and" && !first || operation == "or" && first {
                    return try self.literal(.boolean(first)).shape()
                }
                return try self.boolean(right).shape()
            }
        }
    }

    private func boolean(_ tree: DeferredControlTree) -> DeferredControlTree {
        DeferredControlTree {
            switch try tree.shape() {
            case .list(let children): return .list(children.map(self.boolean))
            case .atom(let id):
                return try self.literal(.boolean(truth(self.frame.evaluate(id, depth: self.depth + 1)))).shape()
            }
        }
    }

    private func choose(_ condition: DeferredControlTree, _ selected: DeferredControlTree,
                        _ otherwise: DeferredControlTree?) -> DeferredControlTree {
        DeferredControlTree {
            switch try condition.shape() {
            case .list(let children):
                return .list(children.indices.map { index in
                    self.choose(children[index], self.item(selected, at: index, count: children.count),
                                otherwise.map { self.item($0, at: index, count: children.count) })
                })
            case .atom(let id):
                if try truth(self.frame.evaluate(id, depth: self.depth + 1)) { return try selected.shape() }
                guard let otherwise else { throw MathError.domain("No conditional branch applies at this list position") }
                return try otherwise.shape()
            }
        }
    }

    private func broadcast(_ values: [DeferredControlTree], eligible: Set<Int>,
                           build: @escaping ([Int]) throws -> DeferredControlTree) -> DeferredControlTree {
        DeferredControlTree {
            var shapes: [Int: DeferredControlTree.Shape] = [:]
            var count: Int?
            for index in values.indices where eligible.contains(index) {
                let shape = try values[index].shape(); shapes[index] = shape
                if case .list(let children) = shape {
                    if let count, children.count != count { throw MathError.dimensionMismatch("Broadcast lists must have equal lengths") }
                    count = children.count
                }
            }
            if let count {
                return .list((0..<count).map { position in
                    let inputs = values.indices.map { index -> DeferredControlTree in
                        if case .list(let children)? = shapes[index] { return children[position] }
                        return values[index]
                    }
                    return self.broadcast(inputs, eligible: eligible, build: build)
                })
            }
            let atoms = try values.map { tree -> Int in
                switch try tree.shape() {
                case .atom(let id): return id
                case .list: return try self.capturedNode(self.materialized(tree))
                }
            }
            return try build(atoms).shape()
        }
    }

    private func expression(_ source: MathExpression, context: Context, depth: Int) -> DeferredControlTree {
        DeferredControlTree {
            try self.frame.evaluator.consumeStep(depth: depth)
            switch source {
            case .number(let number): return try self.literal(.exact(number)).shape()
            case .real(let number): return try self.literal(.real(number)).shape()
            case .symbol(let rawName):
                let name = MathEngine.canonicalIdentifier(rawName)
                if let value = context.locals[name] { return try value.shape() }
                if let value = context.globals[name] { return try value.shape() }
                if let value = context.values[name] { return try self.literal(value, source: context.valueSources[name]).shape() }
                if (name == "pi" || name == "tau"), context.globalValues[name] == nil {
                    return .atom(try self.node(.call(name, [], builtinOnly: true, globals: [:]), kind: .scalar))
                }
                return try self.literal(self.ordinaryValue(source, context: context, depth: depth)).shape()
            case .list(let elements):
                guard elements.count <= 100_000 else { throw MathError.resourceLimit("A delayed list exceeds 100000 entries") }
                return .list(elements.map { self.expression($0, context: context, depth: depth + 1) })
            case .unary(let operation, let child):
                return try self.broadcast([self.expression(child, context: context, depth: depth + 1)], eligible: [0]) { values in
                    try self.observed(self.node(.unary(operation, values[0])))
                }.shape()
            case .binary(let operation, let left, let right):
                if operation == "~" || (operation == "^" && right == .symbol("T")) {
                    return try self.literal(self.ordinaryValue(source, context: context, depth: depth)).shape()
                }
                let a = self.expression(left, context: context, depth: depth + 1)
                let b = self.expression(right, context: context, depth: depth + 1)
                if operation == "and" || operation == "or" { return try self.logical(operation, a, b).shape() }
                return try self.broadcast([a, b], eligible: [0, 1]) { values in
                    try self.observed(self.node(.binary(operation, values[0], values[1])))
                }.shape()
            case .piecewise(let branches, let otherwise):
                var fallback = otherwise.map { self.expression($0, context: context, depth: depth + 1) }
                for branch in branches.reversed() {
                    fallback = self.choose(self.expression(branch.condition, context: context, depth: depth + 1),
                                           self.expression(branch.value, context: context, depth: depth + 1), fallback)
                }
                guard let fallback else { throw MathError.domain("No piecewise branch applies at this point") }
                return try fallback.shape()
            case .call(let originalName, let arguments):
                let name = MathEngine.canonicalIdentifier(originalName)
                if name == "if" {
                    guard arguments.count == 2 || arguments.count == 3 else { throw MathError.functionArity(name, expected: "2 or 3", actual: arguments.count) }
                    return try self.choose(self.expression(arguments[0], context: context, depth: depth + 1),
                                           self.expression(arguments[1], context: context, depth: depth + 1),
                                           arguments.count == 3 ? self.expression(arguments[2], context: context, depth: depth + 1) : nil).shape()
                }
                if name == "with" { return try self.scoped(arguments, context: context, depth: depth).shape() }
                if name == "onDomain" {
                    guard arguments.count == 2 else { throw MathError.functionArity(name, expected: "2", actual: arguments.count) }
                    _ = try self.ordinary(arguments[0], context: context, depth: depth + 1)
                    return try self.expression(arguments[1], context: context, depth: depth + 1).shape()
                }
                if name == "for" { return try self.comprehension(arguments, context: context, depth: depth).shape() }
                return try self.call(source, name: name, arguments: arguments, context: context, depth: depth).shape()
            }
        }
    }

    private func scoped(_ arguments: [MathExpression], context: Context, depth: Int) throws -> DeferredControlTree {
        guard arguments.count >= 3, arguments.count % 2 == 1 else { throw MathError.functionArity("with", expected: "expression, variable, value, ...", actual: arguments.count) }
        var local = context
        for index in stride(from: 1, to: arguments.count, by: 2) {
            guard case .symbol(let variable) = arguments[index] else { throw MathError.domain("with requires variable names in odd argument positions") }
            let name = MathEngine.canonicalIdentifier(variable)
            let value = try literal(ordinaryValue(arguments[index + 1], context: context, depth: depth + 1))
            local.locals[name] = value; local.globals[name] = value
        }
        return expression(arguments[0], context: local, depth: depth + 1)
    }

    private func comprehension(_ arguments: [MathExpression], context: Context, depth: Int) throws -> DeferredControlTree {
        guard arguments.count >= 3, arguments.count % 2 == 1 else { throw MathError.functionArity("for", expected: "expression, variable, list, ...", actual: arguments.count) }
        guard arguments.count <= 129 else { throw MathError.resourceLimit("A comprehension supports at most 64 bound variables") }
        var names: [String] = [], collections: [[MathValue]] = [], collectionSources: [RadianSource?] = [], count = 1
        for index in stride(from: 1, to: arguments.count, by: 2) {
            guard case .symbol(let variable) = arguments[index] else { throw MathError.domain("A comprehension binder must be a variable name") }
            let name = MathEngine.canonicalIdentifier(variable)
            guard !names.contains(name) else { throw MathError.domain("A comprehension cannot bind the same variable twice") }
            names.append(name)
            let input = try ordinaryValue(arguments[index + 1], context: context, depth: depth + 1)
            collections.append(try input.value.requireList())
            collectionSources.append(input.source)
        }
        if collections.contains(where: \.isEmpty) { return DeferredControlTree(.list([])) }
        for values in collections {
            let product = count.multipliedReportingOverflow(by: values.count)
            guard !product.overflow, product.partialValue <= 100_000 else { throw MathError.resourceLimit("A comprehension exceeds 100000 combinations") }
            count = product.partialValue
        }
        var results: [DeferredControlTree] = []
        func visit(_ index: Int, _ local: Context) throws {
            try Task.checkCancellation()
            if index == names.count { results.append(expression(arguments[0], context: local, depth: depth + 1)); return }
            for (position, value) in collections[index].enumerated() {
                var nested = local; nested.locals[names[index]] = try literal(value, source: collectionSources[index]?.element(position))
                try visit(index + 1, nested)
            }
        }
        try visit(0, context)
        return DeferredControlTree(.list(results))
    }

    private func call(_ source: MathExpression, name: String, arguments: [MathExpression], context: Context, depth: Int) throws -> DeferredControlTree {
        var actualName = name, inputs = arguments, builtinOnly = name == "point"
        if name == "builtin" {
            guard let first = arguments.first, case .symbol(let function) = first else { throw MathError.domain("builtin requires a standard function name") }
            actualName = MathEngine.canonicalIdentifier(function); inputs = Array(arguments.dropFirst()); builtinOnly = true
            if inputs.isEmpty && (actualName == "pi" || actualName == "tau") {
                return DeferredControlTree(.atom(try node(.call(actualName, [], builtinOnly: true, globals: [:]), kind: .scalar)))
            }
        }
        let engine = frame.evaluator.engine
        let mode: FunctionBroadcast
        if !builtinOnly, engine.nativeFunctions[actualName] != nil { mode = engine.nativeBroadcasts[actualName] ?? .none }
        else if !builtinOnly, engine.userFunctions[actualName] != nil { mode = .none }
        else if !builtinOnly, engine.primeReference(actualName) != nil { mode = .all }
        else if !builtinOnly, StatisticalConstructors.distributionNames.contains(actualName.lowercased()), actualName.lowercased() != "discretedist" { mode = .all }
        else {
            // The ordinary scalar builtin checks arity before it broadcasts.
            // Keep that contract even when a demanded nested list has no
            // atomic leaves on which applyCall could otherwise run the check.
            try validateScalarBuiltinArity(actualName, count: inputs.count)
            mode = BuiltinFunctions.broadcastMode(actualName)
        }
        let eligible: Set<Int>
        switch mode {
        case .none: return try literal(ordinaryValue(source, context: context, depth: depth))
        case .all: eligible = Set(inputs.indices)
        case .arguments(let positions): eligible = positions
        }
        let values = inputs.enumerated().map { index, source -> DeferredControlTree in
            if eligible.contains(index) { return expression(source, context: context, depth: depth + 1) }
            return DeferredControlTree {
                .atom(try self.capturedNode(self.ordinaryValue(source, context: context, depth: depth + 1)))
            }
        }
        return broadcast(values, eligible: eligible) { ids in
            let arguments = try ids.map { try self.frame.evaluate($0, depth: depth + 1) }
            let result: EvaluatedMathValue = try self.inScope(context) { globals in
                if let angle = try self.frame.circularSource(actualName, arguments: ids, builtinOnly: builtinOnly) {
                    return .init(angle)
                }
                return try self.frame.evaluator.applyCallValue(actualName, values: arguments, variables: globals, depth: depth,
                                                               builtinOnly: builtinOnly, evaluatedSources: ids.map { self.frame.capturedTurns[$0] })
            }
            return try self.literal(result)
        }
    }

    private func validateScalarBuiltinArity(_ rawName: String, count: Int) throws {
        guard let expected = listControlScalarArity(rawName) else { return }
        guard expected.contains(count) else {
            let description = expected.lowerBound == expected.upperBound ? String(expected.lowerBound) : "\(expected.lowerBound)...\(expected.upperBound)"
            throw MathError.functionArity(rawName, expected: description, actual: count)
        }
    }

    private func inScope<T>(_ context: Context, _ body: ([String: MathValue]) throws -> T) throws -> T {
        var globals = context.globalValues
        var turns = context.globalSources
        for name in context.globals.keys.sorted() {
            let input = try materialized(context.globals[name]!)
            globals[name] = input.value
            turns[name] = input.source
        }
        let previous = frame.evaluator.globalBindings, previousTurns = frame.evaluator.globalTurns
        frame.evaluator.globalBindings = globals
        frame.evaluator.globalTurns = turns
        defer { frame.evaluator.globalBindings = previous; frame.evaluator.globalTurns = previousTurns }
        return try body(globals)
    }

    private func ordinary(_ expression: MathExpression, context: Context, depth: Int) throws -> MathValue {
        try ordinaryValue(expression, context: context, depth: depth).value
    }

    private func ordinaryValue(_ expression: MathExpression, context: Context, depth: Int) throws -> EvaluatedMathValue {
        try inScope(context) { globals in
            var variables = globals
            var turns = frame.evaluator.globalTurns
            variables.merge(context.values) { _, value in value }
            for name in context.values.keys { turns[name] = context.valueSources[name] }
            for name in expression.symbols {
                if let local = context.locals[name] {
                    let input = try materialized(local)
                    variables[name] = input.value; turns[name] = input.source
                } else if let global = context.globals[name] {
                    let input = try materialized(global)
                    variables[name] = input.value; turns[name] = input.source
                }
            }
            let previous = frame.evaluator.localTurns
            frame.evaluator.localTurns = turns
            defer { frame.evaluator.localTurns = previous }
            return try frame.evaluator.evaluated(expression, variables: variables, depth: depth)
        }
    }
}

extension ExpressionEvaluator {
    func evaluateListControl(_ kind: ListControlOperation.Kind, condition: MathValue,
                             variables: [String: MathValue], depth: Int) throws -> MathValue {
        try evaluatedListControl(kind, condition: condition, variables: variables, depth: depth).value
    }

    func evaluatedListControl(_ kind: ListControlOperation.Kind, condition: MathValue,
                              variables: [String: MathValue], depth: Int) throws -> EvaluatedMathValue {
        let captured = variables.map { key, value -> (String, ListControlBinding) in
            if let source = localTurns[key] { return (key, .captured(value, source)) }
            return (key, .value(value))
        }
        let operation = ListControlOperation(kind: kind, condition: .value(condition),
                                             locals: Dictionary(uniqueKeysWithValues: captured), globals: [:])
        let frame = ComponentEvaluationFrame(nodes: [], evaluator: self, bindings: variables)
        // The builder deliberately does not retain its owning frame. Keep the
        // standalone frame alive through evaluation as well as construction.
        return try withExtendedLifetime(frame) {
            try ListControlRuntime(operation: operation, frame: frame, depth: depth).evaluated()
        }
    }
}
