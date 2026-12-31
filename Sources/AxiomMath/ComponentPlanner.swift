import Foundation

extension MathEngine {
    public func componentPlan(_ source: String, independentVariables: Set<String>, maximumComponents: Int = 1024) throws -> MathComponentPlan {
        try ComponentPlanner(engine: self, independentVariables: independentVariables, maximumComponents: maximumComponents)
            .plan(parse(source), source: source)
    }

    public func componentPlan(_ expression: MathExpression, independentVariables: Set<String>, maximumComponents: Int = 1024) throws -> MathComponentPlan {
        try ComponentPlanner(engine: self, independentVariables: independentVariables, maximumComponents: maximumComponents)
            .plan(expression, source: expression.description)
    }
}

private struct ComponentTree {
    enum Content { case leaf(Int), list([ComponentTree]) }
    let content: Content
    let shape: ComponentShape
    let symbols: Set<String>
    let exactShape: Bool
    // A bounded changing list may be consumed as one real value by reducers.
    // Rebuilding it from every possible leaf would request absent elements.
    var wholeCollection: Int?
    var list: [ComponentTree]? { if case .list(let values) = content { return values }; return nil }
    var leaf: Int? { if case .leaf(let index) = content { return index }; return nil }
    var isList: Bool { list != nil }
    var controlBinding: ListControlBinding {
        if let wholeCollection { return .node(wholeCollection) }
        switch content {
        case .leaf(let id): return .node(id)
        case .list(let children): return .list(children.map(\.controlBinding))
        }
    }

    func at(_ path: [Int]) -> ComponentTree? {
        var tree = self
        for index in path {
            guard let children = tree.list, index >= 1, index <= children.count else { return nil }
            tree = children[index - 1]
        }
        return tree
    }
    func leaves(path: [Int] = []) -> [(path: [Int], node: Int)] {
        switch content {
        case .leaf(let index): return [(path, index)]
        case .list(let values): return values.enumerated().flatMap { $0.element.leaves(path: path + [$0.offset + 1]) }
        }
    }
}

/// The compiler only distributes known list structure. It never replaces an
/// operation's mathematical implementation: every leaf still calls the shared
/// evaluator, including native overrides and typed point/matrix arithmetic.
private final class ComponentPlanner {
    struct Environment {
        var local: [String: ComponentTree] = [:]
        var global: [String: ComponentTree] = [:]
    }
    let engine: MathEngine
    let independentVariables: Set<String>
    let maximumComponents: Int
    let constants: [String: MathValue]
    var nodes: [ComponentNode] = []
    var globalTrees: [String: ComponentTree] = [:]
    var globalShapes: [String: ComponentShape] = [:]
    var structuralConstants: [String: MathValue] = [:]
    var functionStack: [String] = []
    var diagnostics: [String] = []
    var staticSteps = 0
    var nextSlot = 0

    init(engine: MathEngine, independentVariables: Set<String>, maximumComponents: Int) throws {
        guard (1...100_000).contains(maximumComponents), engine.options.maximumSteps > 0, engine.options.maximumRecursionDepth > 0 else {
            throw MathError.resourceLimit("Component planning needs positive evaluation limits and 1...100000 components")
        }
        self.engine = engine
        self.independentVariables = try Set(independentVariables.map(MathEngine.validatedIdentifier))
        self.maximumComponents = maximumComponents
        constants = MathEngine.canonicalBindings(engine.constants)
    }

    func plan(_ expression: MathExpression, source: String) throws -> MathComponentPlan {
        let root = try compile(expression, environment: .init(), depth: 0)
        let leaves = root.leaves()
        guard leaves.count <= maximumComponents else { throw MathError.resourceLimit("The expression exceeds \(maximumComponents) planned components") }
        var roots: [MathComponentPath: Int] = [:]
        let descriptors = leaves.map { item -> MathComponentDescriptor in
            let path = MathComponentPath(indices: item.path)
            roots[path] = item.node
            return .init(path: path, label: item.path.isEmpty ? "scalar" : "[" + item.path.map(String.init).joined(separator: ",") + "]",
                         valueKind: nodes[item.node].kind, independentSymbols: nodes[item.node].symbols)
        }
        return .init(source: source, isList: root.isList, components: descriptors, diagnostics: diagnostics,
                     independentSymbols: root.symbols, engine: engine, nodes: nodes, roots: roots,
                     globalShapes: globalShapes, structuralConstants: structuralConstants, candidates: independentVariables)
    }

    func node(_ operation: ComponentNode.Operation, symbols: Set<String> = [], kind: MathComponentValueKind = .unknown, boolean: Bool = false) throws -> Int {
        if nodes.count & 255 == 0 { try Task.checkCancellation() }
        guard nodes.count < 250_000 else { throw MathError.resourceLimit("Component planning exceeded 250000 expression nodes") }
        nodes.append(.init(operation: operation, symbols: symbols, kind: kind, isBoolean: boolean))
        return nodes.count - 1
    }
    func leaf(_ id: Int) -> ComponentTree {
        .init(content: .leaf(id), shape: .atom(nodes[id].kind), symbols: nodes[id].symbols, exactShape: true)
    }
    func list(_ values: [ComponentTree], extraSymbols: Set<String> = [], exact: Bool = true) throws -> ComponentTree {
        guard values.count <= 100_000 else { throw MathError.resourceLimit("A planned list exceeds 100000 entries") }
        var symbols = extraSymbols
        for value in values { symbols.formUnion(value.symbols) }
        return .init(content: .list(values), shape: .list(values.map(\.shape)), symbols: symbols,
                     exactShape: exact && values.allSatisfy(\.exactShape))
    }
    func literal(_ value: MathValue) throws -> ComponentTree {
        if let values = value.listValue { return try list(values.map(literal)) }
        let boolean: Bool
        if case .boolean = value { boolean = true } else { boolean = false }
        return try leaf(node(.literal(value), kind: ComponentShape.kind(value), boolean: boolean))
    }
    func materialize(_ tree: ComponentTree) throws -> Int {
        if let id = tree.leaf ?? tree.wholeCollection { return id }
        guard tree.exactShape else { throw MathError.unsupported("This operation consumes a list whose length changes with the input; bind a fixed list or use direct component operations") }
        return try node(.list(tree.list!.map(materialize)), symbols: tree.symbols)
    }
    func symbols(_ arguments: [Int]) -> Set<String> { arguments.reduce(into: Set<String>()) { $0.formUnion(nodes[$1].symbols) } }
    func scalar(_ tree: ComponentTree, operation: String) throws -> Int {
        guard let id = tree.leaf else { throw MathError.domain("\(operation) requires an atomic value at this position") }
        return id
    }

    func binding(_ name: String, environment: Environment) throws -> ComponentTree {
        if let value = environment.local[name] { return value }
        if let value = environment.global[name] { return value }
        if let value = globalTrees[name] { return value }
        let tree: ComponentTree
        if let value = constants[name] {
            globalShapes[name] = ComponentShape(value)
            tree = try bindingValue(value, name: name, path: [])
        } else if MathEngine.builtinConstantNames.contains(name) {
            let value = try MathEngine(options: engine.options).evaluate(.symbol(name))
            globalShapes[name] = ComponentShape(value)
            tree = try bindingValue(value, name: name, path: [])
        } else if independentVariables.contains(name) {
            tree = try leaf(node(.binding(name, path: []), symbols: [name], kind: .scalar))
        } else { throw MathError.undefinedSymbol(name) }
        globalTrees[name] = tree
        return tree
    }
    func bindingValue(_ value: MathValue, name: String, path: [Int]) throws -> ComponentTree {
        if let values = value.listValue {
            return try list(values.enumerated().map { try bindingValue($0.element, name: name, path: path + [$0.offset + 1]) })
        }
        let boolean: Bool
        if case .boolean = value { boolean = true } else { boolean = false }
        return try leaf(node(.binding(name, path: path), kind: ComponentShape.kind(value), boolean: boolean))
    }

    func compile(_ expression: MathExpression, environment: Environment, depth: Int) throws -> ComponentTree {
        try Task.checkCancellation()
        guard depth <= engine.options.maximumRecursionDepth else { throw MathError.resourceLimit("Component structure exceeds the engine recursion limit") }
        switch expression {
        case .number(let value): return try literal(.exact(value))
        case .real(let value): return try literal(.real(value))
        case .symbol(let name): return try binding(MathEngine.canonicalIdentifier(name), environment: environment)
        case .list(let expressions): return try list(expressions.map { try compile($0, environment: environment, depth: depth + 1) })
        case .unary(let operation, let child):
            let argument = try compile(child, environment: environment, depth: depth + 1)
            if operation == "not" {
                return try broadcast([argument], eligible: [0]) { values in
                    try self.leaf(self.node(.unary(operation, values[0]), symbols: self.symbols(values), kind: .scalar, boolean: true))
                }
            }
            return try broadcast([argument], eligible: [0]) { values in
                let originalKind = self.nodes[values[0]].kind
                let kind: MathComponentValueKind = operation == "!" || (originalKind == .angle2D && operation != "+") ? .scalar : originalKind
                return try self.leaf(self.node(.unary(operation, values[0]), symbols: self.symbols(values), kind: kind))
            }
        case .binary(let operation, let left, let right):
            guard operation != "~" else { throw MathError.unsupported("A regression relation is a fitted data operation; graph its published model or coefficients") }
            let a = try compile(left, environment: environment, depth: depth + 1)
            if operation == "^", case .symbol("T") = right, let source = a.leaf {
                let fallback: Int?
                if constants["T"] != nil || environment.local["T"] != nil || environment.global["T"] != nil || independentVariables.contains("T") {
                    fallback = try materialize(binding("T", environment: environment))
                } else { fallback = nil }
                return try leaf(node(.transposePower(source, fallback: fallback), symbols: symbols([source] + (fallback.map { [$0] } ?? []))))
            }
            if operation == "and" || operation == "or" {
                if a.isList {
                    return try listControl(.logical(operation, right: right), condition: a, expressions: [right], environment: environment)
                }
                let first = try scalar(a, operation: operation)
                if let known = try knownTruth(first), (operation == "and" && !known) || (operation == "or" && known) {
                    return try require(a, before: literal(.boolean(known)))
                }
                let b = try compile(right, environment: environment, depth: depth + 1)
                if b.isList {
                    guard try knownTruth(first) != nil else {
                        throw MathError.unsupported("A scalar short-circuit condition and a list RHS have an input-dependent result rank")
                    }
                    return try broadcast([a, b], eligible: [1]) { values in
                        try self.leaf(self.node(.binary(operation, values[0], values[1]), symbols: self.symbols(values), kind: .scalar, boolean: true))
                    }
                }
                let second = try scalar(b, operation: operation)
                return try leaf(node(.binary(operation, first, second), symbols: symbols([first, second]), kind: .scalar, boolean: true))
            }
            let b = try compile(right, environment: environment, depth: depth + 1)
            return try binary(operation, a, b)
        case .piecewise(let branches, let otherwise):
            var choices: [(condition: Int, value: ComponentTree)] = []
            for (index, branch) in branches.enumerated() {
                let tree = try compile(branch.condition, environment: environment, depth: depth + 1)
                if tree.isList {
                    let remaining = Array(branches.dropFirst(index + 1))
                    let fallback: MathExpression? = remaining.isEmpty ? otherwise : .piecewise(remaining, otherwise: otherwise)
                    let selected = try listControl(.conditional(value: branch.value, otherwise: fallback), condition: tree,
                                                   expressions: [branch.value] + (fallback.map { [$0] } ?? []), environment: environment)
                    return choices.isEmpty ? selected : try choice(choices, otherwise: selected)
                }
                let condition = try scalar(tree, operation: "A piecewise condition")
                if let known = try knownTruth(condition) {
                    if !known { continue }
                    let selected = try require(leaf(condition), before: compile(branch.value, environment: environment, depth: depth + 1))
                    if choices.isEmpty { return selected }
                    return try choice(choices, otherwise: selected)
                }
                choices.append((condition, try compile(branch.value, environment: environment, depth: depth + 1)))
            }
            let fallback = try otherwise.map { try compile($0, environment: environment, depth: depth + 1) }
            return try choice(choices, otherwise: fallback)
        case .call(let originalName, let arguments):
            return try call(MathEngine.canonicalIdentifier(originalName), arguments, environment: environment, depth: depth + 1)
        }
    }

    func binary(_ operation: String, _ a: ComponentTree, _ b: ComponentTree) throws -> ComponentTree {
        try broadcast([a, b], eligible: [0, 1]) { values in
            let kinds = values.map { self.nodes[$0].kind == .angle2D ? MathComponentValueKind.scalar : self.nodes[$0].kind }
            let comparison = ["=", "!=", "<", "<=", ">", ">="].contains(operation)
            let kind: MathComponentValueKind
            if comparison || kinds.allSatisfy({ $0 == .scalar }) { kind = .scalar }
            else if let point = kinds.first(where: { $0 == .point2D || $0 == .point3D }), kinds.allSatisfy({ $0 == point || $0 == .scalar }) { kind = point }
            else if let spatial = kinds.first(where: { $0 == .spatial2D || $0 == .spatial3D }), ["+", "-", "*", "/"].contains(operation) {
                let point: MathComponentValueKind = spatial == .spatial2D ? .point2D : .point3D
                kind = kinds.allSatisfy({ $0 == spatial || $0 == point || $0 == .scalar }) ? spatial : .unknown
            }
            else { kind = .unknown }
            return try self.leaf(self.node(.binary(operation, values[0], values[1]), symbols: self.symbols(values), kind: kind, boolean: comparison))
        }
    }

    /// The argument positions eligible for broadcasting are the same metadata
    /// passed to `broadcastArguments`, including native data-list exclusions.
    func broadcast(_ arguments: [ComponentTree], eligible: Set<Int>, build: ([Int]) throws -> ComponentTree) throws -> ComponentTree {
        let listArguments = arguments.enumerated().filter { eligible.contains($0.offset) && $0.element.isList }
        guard let first = listArguments.first?.element.list else { return try build(arguments.map(materialize)) }
        guard listArguments.count == 1 || listArguments.allSatisfy({ $0.element.exactShape }) else {
            throw MathError.unsupported("Broadcasting lists with input-dependent lengths requires a fixed structural shape")
        }
        guard listArguments.allSatisfy({ $0.element.list!.count == first.count }) else { throw MathError.dimensionMismatch("Broadcast lists must have equal lengths") }
        var output: [ComponentTree] = []
        for index in first.indices {
            let values = arguments.enumerated().map { item in
                eligible.contains(item.offset) ? (item.element.list?[index] ?? item.element) : item.element
            }
            output.append(try broadcast(values, eligible: eligible, build: build))
        }
        return try list(output, extraSymbols: arguments.reduce(into: Set<String>()) { $0.formUnion($1.symbols) }, exact: listArguments.allSatisfy { $0.element.exactShape })
    }

    func choice(_ branches: [(condition: Int, value: ComponentTree)], otherwise: ComponentTree?) throws -> ComponentTree {
        let trees = branches.map(\.value) + (otherwise.map { [$0] } ?? [])
        guard !trees.isEmpty else { return try leaf(node(.choice([], otherwise: nil))) }
        let controls = symbols(branches.map(\.condition))
        let result = try merge(trees.map(Optional.some)) { _, candidates in
            let values = candidates.map { $0?.leaf }
            var mapped: [ComponentBranch] = []
            for (index, branch) in branches.enumerated() { mapped.append(.init(condition: branch.condition, value: values[index])) }
            let fallback: Int? = otherwise == nil ? nil : values.last!
            let available = values.compactMap { $0 }
            let kind = self.commonKind(available)
            let id = try self.node(.choice(mapped, otherwise: fallback), symbols: controls.union(self.symbols(available)), kind: kind,
                                   boolean: !available.isEmpty && available.allSatisfy { self.nodes[$0].isBoolean })
            return self.leaf(id)
        }
        return .init(content: result.content, shape: result.shape, symbols: result.symbols.union(controls), exactShape: result.exactShape)
    }

    /// A structural union preserves absent entries as conditional domain holes.
    /// Scalar/list rank conflicts cannot share one stable family path.
    func merge(_ trees: [ComponentTree?], path: [Int] = [], build: ([Int], [ComponentTree?]) throws -> ComponentTree) throws -> ComponentTree {
        let present = trees.compactMap { $0 }
        guard let first = present.first else { throw MathError.unsupported("A component has no structural branch") }
        if first.isList {
            guard present.allSatisfy(\.isList) else { throw MathError.unsupported("A piecewise result mixes a scalar and a list at the same component path") }
            let count = present.compactMap { $0.list?.count }.max() ?? 0
            var children: [ComponentTree] = []
            for index in 0..<count {
                let candidates = trees.map { tree -> ComponentTree? in
                    guard let values = tree?.list, index < values.count else { return nil }
                    return values[index]
                }
                children.append(try merge(candidates, path: path + [index + 1], build: build))
            }
            let exact = present.count == trees.count && present.allSatisfy { $0.shape == first.shape && $0.exactShape }
            return try list(children, extraSymbols: present.reduce(into: Set<String>()) { $0.formUnion($1.symbols) }, exact: exact)
        }
        guard present.allSatisfy({ !$0.isList }) else { throw MathError.unsupported("A component path is both a list and a scalar in different branches") }
        return try build(path, trees)
    }
    func commonKind(_ values: [Int]) -> MathComponentValueKind {
        guard let first = values.first else { return .unknown }
        let kind = nodes[first].kind
        return values.allSatisfy({ nodes[$0].kind == kind }) ? kind : .unknown
    }

    /// A shape proof reads syntax and already captured bindings only. Unknown
    /// leaves retain their runtime checks; no callback or mathematical branch
    /// is executed merely to discover an extra list axis.
    indirect enum ControlShape {
        case atom(MathComponentValueKind), list([ControlShape]), unknown
        var children: [ControlShape]? { if case .list(let values) = self { return values }; return nil }
    }
    struct ShapeEnvironment {
        var local: [String: ControlShape] = [:]
        var global: [String: ControlShape] = [:]
    }
    func controlShape(_ tree: ComponentTree) -> ControlShape {
        if let values = tree.list { return .list(values.map(controlShape)) }
        let kind = tree.leaf.map { nodes[$0].kind } ?? .unknown
        return kind == .unknown ? .unknown : .atom(kind)
    }
    func controlShape(_ value: MathValue) -> ControlShape {
        if let values = value.listValue { return .list(values.map(controlShape)) }
        return .atom(ComponentShape.kind(value))
    }
    func mergedShape(_ shapes: [ControlShape]) -> ControlShape {
        guard let first = shapes.first else { return .unknown }
        switch first {
        case .list(let children):
            guard shapes.allSatisfy({ $0.children?.count == children.count }) else { return .unknown }
            return .list(children.indices.map { index in mergedShape(shapes.map { $0.children![index] }) })
        case .atom(let kind):
            var sameKind = true
            for shape in shapes {
                guard case .atom(let next) = shape else { return .unknown }
                sameKind = sameKind && next == kind
            }
            return .atom(sameKind ? kind : .unknown)
        case .unknown: return .unknown
        }
    }
    func broadcastShape(_ shapes: [ControlShape], eligible: Set<Int>, result: ControlShape,
                        atom: (([ControlShape]) -> ControlShape)? = nil) -> ControlShape {
        let axes = shapes.enumerated().filter { eligible.contains($0.offset) }
        if axes.contains(where: { if case .unknown = $0.element { return true }; return false }) { return .unknown }
        let lists = axes.compactMap { $0.element.children }
        guard let first = lists.first else { return atom?(shapes) ?? result }
        // Computing a broadcast can validate arguments even when its output
        // is empty. Keep such a leaf for the runtime instead of losing guards.
        guard !first.isEmpty else { return .unknown }
        guard lists.allSatisfy({ $0.count == first.count }) else { return .unknown }
        return .list(first.indices.map { index in
            let items = shapes.enumerated().map { eligible.contains($0.offset) ? ($0.element.children?[index] ?? $0.element) : $0.element }
            return broadcastShape(items, eligible: eligible, result: result, atom: atom)
        })
    }
    /// Branch axes are zipped only while the condition itself has an axis.
    /// A scalar branch broadcasts over that axis; its selected child may then
    /// contain additional list dimensions which must keep their own paths.
    func selectedShape(_ shape: ControlShape, path: [Int], condition: ComponentTree) -> ControlShape {
        var selected = shape, control = condition
        for index in path {
            guard let controls = control.list, index >= 1, index <= controls.count else { return .unknown }
            if let children = selected.children {
                guard children.count == controls.count else { return .unknown }
                selected = children[index - 1]
            }
            control = controls[index - 1]
        }
        return selected
    }
    /// A required guard or an eager call still has to run if its mathematical
    /// output is empty. An opaque leaf keeps that runtime contract observable.
    func retainingEmptyGuards(_ shape: ControlShape) -> ControlShape {
        if let children = shape.children {
            return children.isEmpty ? .unknown : .list(children.map(retainingEmptyGuards))
        }
        return shape
    }
    /// Infer a nested list control by the same axis-by-axis zip used at runtime.
    /// Both value shapes are inspected, but no value branch or condition runs.
    /// A leaf needs compatible result shapes; opaque ranks stay opaque.
    func nestedConditionalShape(_ condition: ControlShape, branches: [ControlShape], depth: Int = 0) throws -> ControlShape {
        try Task.checkCancellation()
        guard depth <= engine.options.maximumRecursionDepth else { return .unknown }
        staticSteps += 1
        guard staticSteps <= min(engine.options.maximumSteps, 1_000_000) else {
            throw MathError.resourceLimit("Structural component preparation exhausted its step budget")
        }
        if let children = condition.children {
            return .list(try children.indices.map { index in
                let selected = branches.map { branch -> ControlShape in
                    guard let values = branch.children else { return branch }
                    guard values.count == children.count else { return .unknown }
                    return values[index]
                }
                return try nestedConditionalShape(children[index], branches: selected, depth: depth + 1)
            })
        }
        guard case .atom = condition else { return .unknown }
        return retainingEmptyGuards(mergedShape(branches))
    }
    func syntacticTruth(_ expression: MathExpression, environment: ShapeEnvironment) -> Bool? {
        if case .symbol(let raw) = expression {
            let name = MathEngine.canonicalIdentifier(raw)
            guard environment.local[name] == nil, environment.global[name] == nil, constants[name] == nil else { return nil }
            if name == "true" || name == "false", !independentVariables.contains(name) {
                structuralConstants[name] = .boolean(name == "true")
                return name == "true"
            }
        }
        if case .unary("not", let child) = expression { return syntacticTruth(child, environment: environment).map { !$0 } }
        return nil
    }
    // A control branch may never be evaluated. Read only numeric literals
    // (and a unary sign) for sizes. Calls, symbols and comparisons never
    // execute to infer a structural result.
    private func countLiteral(_ expression: MathExpression) -> Int? {
        func positiveOrSigned(_ value: MathExpression) -> Int? {
            guard case .number(let number) = value, number.isInteger,
                  let raw = number.numerator.int64Value else { return nil }
            return Int(exactly: raw)
        }
        if case .unary(let operation, let value) = expression,
           let n = positiveOrSigned(value) {
            if operation == "-" && n != Int.min { return -n }
            if operation == "+" { return n }
            return nil
        }
        return positiveOrSigned(expression)
    }

    /// Return nil for a computed empty collection. A missing runtime guard
    /// for this branch could otherwise hide an arity, domain or binder error.
    private func rangeCount(_ inputs: [MathExpression], pattern: Bool = false) -> Int? {
        guard inputs.count == 2 || inputs.count == 3, let last = countLiteral(inputs[1]) else { return nil }
        let first: Int, step: Int
        if pattern {
            guard inputs.count == 2, case .list(let prefix) = inputs[0], prefix.count >= 2,
                  let a = countLiteral(prefix[0]), let b = countLiteral(prefix[1]) else { return nil }
            let difference = b.subtractingReportingOverflow(a)
            guard !difference.overflow else { return nil }
            first = a; step = difference.partialValue
            var previous = b
            for value in prefix.dropFirst(2) {
                let next = previous.addingReportingOverflow(step)
                guard !next.overflow, countLiteral(value) == next.partialValue else { return nil }
                previous = next.partialValue
            }
        } else {
            guard let start = countLiteral(inputs[0]),
                  let increment = inputs.count == 3 ? countLiteral(inputs[2]) : 1 else { return nil }
            first = start; step = increment
        }
        let distance = last.subtractingReportingOverflow(first)
        guard !distance.overflow, step != 0,
              first == last || ((first < last) == (step > 0)) else { return nil }
        let quotient = distance.partialValue.magnitude / step.magnitude
        return quotient < 100_000 ? Int(quotient) + 1 : nil
    }

    /// Limit all inferred nodes, including the inner dimensions of repeated
    /// values. A cheap count of the outer axis alone would allow exponential
    /// expansion of nested repeats before the component limit is checked.
    private func repeatedShape(_ shape: ControlShape, count: Int) throws -> ControlShape {
        guard (1...100_000).contains(count) else { return .unknown }
        var remaining = min(engine.options.maximumSteps, 1_000_000) - staticSteps
        func charge(_ item: ControlShape) throws {
            try Task.checkCancellation()
            guard remaining >= count else { throw MathError.resourceLimit("Structural list expansion exceeds the planning step budget") }
            remaining -= count
            if case .list(let values) = item {
                for child in values { try charge(child) }
            }
        }
        try charge(shape)
        staticSteps = min(engine.options.maximumSteps, 1_000_000) - remaining
        return .list(Array(repeating: retainingEmptyGuards(shape), count: count))
    }

    private func collectionShape(_ name: String, inputs: [MathExpression],
                                 shapes: [ControlShape], environment: ShapeEnvironment) throws -> ControlShape? {
        switch name {
        case "repeat":
            guard inputs.count == 2 else { return .unknown }
            if let count = countLiteral(inputs[1]) { return try repeatedShape(shapes[0], count: count) }
            guard case .list(let frequencies) = inputs[1], let values = shapes[0].children,
                  frequencies.count == values.count else { return .unknown }
            var output: [ControlShape] = []
            for (frequency, value) in zip(frequencies, values) {
                guard let n = countLiteral(frequency), n >= 0, n <= 100_000 - output.count else { return .unknown }
                if n > 0, let repeated = try repeatedShape(value, count: n).children { output += repeated }
            }
            return output.isEmpty ? .unknown : .list(output)
        case "range", "rangepattern":
            guard let count = rangeCount(inputs, pattern: name == "rangepattern") else { return .unknown }
            return try repeatedShape(.atom(.scalar), count: count)
        case "slice":
            guard (2...3).contains(inputs.count), let values = shapes[0].children,
                  let first = countLiteral(inputs[1]),
                  let last = inputs.count == 3 ? countLiteral(inputs[2]) : values.count,
                  first >= 1, last >= first, last <= values.count else { return .unknown }
            return retainingEmptyGuards(.list(Array(values[(first - 1)..<last])))
        case "at":
            guard inputs.count == 2, let values = shapes[0].children else { return .unknown }
            if let i = countLiteral(inputs[1]), i > 0 && i <= values.count {
                return retainingEmptyGuards(values[i - 1])
            }
            guard case .list(let indices) = inputs[1], !indices.isEmpty else { return .unknown }
            var selected: [ControlShape] = []
            if indices.count == values.count {
                let mask = indices.compactMap { syntacticTruth($0, environment: environment) }
                if mask.count == values.count {
                    return retainingEmptyGuards(.list(zip(values, mask).compactMap { $0.1 ? $0.0 : nil }))
                }
            }
            for index in indices {
                guard let i = countLiteral(index), i > 0 && i <= values.count else { return .unknown }
                selected.append(values[i - 1])
            }
            return retainingEmptyGuards(.list(selected))
        case "join":
            var joined: [ControlShape] = []
            for shape in shapes {
                switch shape {
                case .atom: joined.append(shape)
                case .list(let items): joined += items
                case .unknown: return .unknown
                }
                guard joined.count <= 100_000 else { return .unknown }
            }
            return retainingEmptyGuards(.list(joined))
        default: return nil
        }
    }

    func expressionShape(_ expression: MathExpression, environment: ShapeEnvironment,
                         depth: Int = 0, functions: Set<String> = []) throws -> ControlShape {
        try Task.checkCancellation()
        guard depth <= engine.options.maximumRecursionDepth else { return .unknown }
        staticSteps += 1
        guard staticSteps <= min(engine.options.maximumSteps, 1_000_000) else {
            throw MathError.resourceLimit("Structural component preparation exhausted its step budget")
        }
        func infer(_ source: MathExpression, _ scope: ShapeEnvironment? = nil) throws -> ControlShape {
            try expressionShape(source, environment: scope ?? environment, depth: depth + 1, functions: functions)
        }
        switch expression {
        case .number, .real: return .atom(.scalar)
        case .symbol(let raw):
            let name = MathEngine.canonicalIdentifier(raw)
            if let shape = environment.local[name] ?? environment.global[name] { return shape }
            if let tree = globalTrees[name] { return controlShape(tree) }
            if let value = constants[name] { return controlShape(value) }
            return independentVariables.contains(name) || MathEngine.builtinConstantNames.contains(name) ? .atom(.scalar) : .unknown
        case .list(let values): return .list(try values.map { try infer($0) })
        case .unary(_, let child): return try infer(child)
        case .binary(let operation, let a, let b):
            let left = try infer(a), right = try infer(b)
            if operation == "and" || operation == "or" {
                if let known = syntacticTruth(a, environment: environment) {
                    if operation == "and" && !known || operation == "or" && known { return .atom(.scalar) }
                    return right
                }
                // A scalar short circuit can return either a Boolean or the
                // RHS tree. Do not pretend that those different ranks agree.
                if left.children == nil { return mergedShape([.atom(.scalar), right]) }
                return .unknown
            }
            return broadcastShape([left, right], eligible: [0, 1], result: .atom(.unknown)) { values in
                let kinds = values.map { value -> MathComponentValueKind in
                    if case .atom(let kind) = value { return kind == .angle2D ? .scalar : kind }
                    return .unknown
                }
                if ["=", "!=", "<", "<=", ">", ">="].contains(operation) || kinds.allSatisfy({ $0 == .scalar }) { return .atom(.scalar) }
                if let point = kinds.first(where: { $0 == .point2D || $0 == .point3D }), kinds.allSatisfy({ $0 == point || $0 == .scalar }) { return .atom(point) }
                return .atom(.unknown)
            }
        case .piecewise(let branches, let otherwise):
            var shapes: [ControlShape] = []
            for (index, branch) in branches.enumerated() {
                if let known = syntacticTruth(branch.condition, environment: environment) {
                    if !known { continue }
                    let selected = try infer(branch.value)
                    return shapes.isEmpty ? selected : retainingEmptyGuards(mergedShape(shapes + [selected]))
                }
                let condition = try infer(branch.condition)
                if let children = condition.children {
                    let selected: ControlShape
                    if children.isEmpty { selected = .list([]) }
                    else {
                        let remaining = Array(branches.dropFirst(index + 1))
                        let fallback = remaining.isEmpty ? otherwise : .piecewise(remaining, otherwise: otherwise)
                        var alternatives = [try infer(branch.value)]
                        if let fallback { alternatives.append(try infer(fallback)) }
                        selected = try nestedConditionalShape(condition, branches: alternatives)
                    }
                    return shapes.isEmpty ? selected : retainingEmptyGuards(mergedShape(shapes + [selected]))
                }
                shapes.append(try infer(branch.value))
            }
            if let otherwise { shapes.append(try infer(otherwise)) }
            return retainingEmptyGuards(mergedShape(shapes))
        case .call(let rawName, let arguments):
            var name = MathEngine.canonicalIdentifier(rawName), inputs = arguments
            var builtinOnly = name == "point"
            if name == "if" {
                guard inputs.count == 2 || inputs.count == 3 else { return .unknown }
                if let known = syntacticTruth(inputs[0], environment: environment) {
                    if known { return try infer(inputs[1]) }
                    return inputs.count == 3 ? try infer(inputs[2]) : .unknown
                }
                let condition = try infer(inputs[0])
                if let children = condition.children {
                    if children.isEmpty { return .list([]) }
                    return try nestedConditionalShape(condition, branches: inputs.dropFirst().map { try infer($0) })
                }
                return try retainingEmptyGuards(mergedShape(inputs.dropFirst().map { try infer($0) }))
            }
            if name == "onDomain" { return inputs.count == 2 ? try retainingEmptyGuards(infer(inputs[1])) : .unknown }
            if name == "with" {
                guard inputs.count >= 3, inputs.count % 2 == 1 else { return .unknown }
                var scope = environment
                for index in stride(from: 1, to: inputs.count, by: 2) {
                    guard case .symbol(let variable) = inputs[index] else { return .unknown }
                    let value = try infer(inputs[index + 1]), key = MathEngine.canonicalIdentifier(variable)
                    scope.local[key] = value; scope.global[key] = value
                }
                return try retainingEmptyGuards(infer(inputs[0], scope))
            }
            if name == "sequence", (4...5).contains(inputs.count) {
                guard case .symbol(let variable) = inputs[1], let count = rangeCount(Array(inputs.dropFirst(2))) else { return .unknown }
                var scope = environment
                scope.local[MathEngine.canonicalIdentifier(variable)] = .atom(.scalar)
                return try repeatedShape(infer(inputs[0], scope), count: count)
            }
            if name == "for" {
                guard (3...129).contains(inputs.count), inputs.count % 2 == 1 else { return .unknown }
                var scope = environment, count = 1, names: Set<String> = []
                for index in stride(from: 1, to: inputs.count, by: 2) {
                    guard case .symbol(let raw) = inputs[index],
                          let values = try infer(inputs[index + 1]).children, !values.isEmpty,
                          values.count <= 100_000 / count else { return .unknown }
                    let key = MathEngine.canonicalIdentifier(raw)
                    guard names.insert(key).inserted else { return .unknown }
                    count *= values.count
                    scope.local[key] = mergedShape(values)
                }
                return try repeatedShape(infer(inputs[0], scope), count: count)
            }
            if name == "builtin" {
                guard let first = inputs.first, case .symbol(let standard) = first else { return .unknown }
                name = MathEngine.canonicalIdentifier(standard); inputs = Array(inputs.dropFirst()); builtinOnly = true
            }
            let shapes = try inputs.map { try infer($0) }
            let native = !builtinOnly && engine.nativeFunctions[name] != nil
            if !builtinOnly, !native, let function = engine.userFunctions[name] {
                guard shapes.count == function.parameters.count, !functions.contains(name) else { return .unknown }
                var scope = ShapeEnvironment(global: environment.global)
                for (parameter, shape) in zip(function.parameters, shapes) { scope.local[parameter] = shape }
                return try retainingEmptyGuards(expressionShape(function.expression, environment: scope, depth: depth + 1, functions: functions.union([name])))
            }
            let mode = native ? engine.nativeBroadcasts[name] ?? .none : BuiltinFunctions.broadcastMode(name)
            let eligible = eligibleArguments(mode, count: shapes.count)
            if native { return broadcastShape(shapes, eligible: eligible, result: .unknown) }
            let standard = name.lowercased()
            if let arity = listControlScalarArity(standard), !arity.contains(inputs.count) { return .unknown }
            if ["sum", "total", "product", "mean"].contains(standard), inputs.count != 4 && inputs.count != 5 {
                let values = shapes.flatMap { $0.children ?? [$0] }
                return broadcastShape(values, eligible: Set(values.indices), result: .atom(.scalar))
            }
            if standard == "reverse", let children = shapes.first?.children { return retainingEmptyGuards(.list(Array(children.reversed()))) }
            if standard == "sort", let children = shapes.first?.children {
                let common = mergedShape(children)
                return retainingEmptyGuards(.list(children.map { _ in common }))
            }
            if let collection = try collectionShape(standard, inputs: inputs, shapes: shapes, environment: environment) {
                return collection
            }
            let atom: ControlShape
            if StatisticalPlotFunctions.names.contains(standard) { atom = .atom(.statistical2D) }
            else if standard == "point", inputs.count == 2 || inputs.count == 3 { atom = .atom(inputs.count == 2 ? .point2D : .point3D) }
            else if BuiltinFunctions.scalarUnaryNames.contains(standard) || BuiltinFunctions.scalarBinaryNames.contains(standard)
                || ["round", "log", "clamp", "min", "max", "count", "length", "variance", "var", "varp", "stdev", "stdevp", "quantile", "median"].contains(standard) { atom = .atom(.scalar) }
            else { atom = .unknown }
            return broadcastShape(shapes, eligible: eligible, result: atom)
        }
    }

    /// The control shape is known without evaluating either branch. Each leaf
    /// requests one path from a shared runtime tree in the same component frame.
    /// In particular, preparing a graph never calls an unreachable native body
    /// or binds a reducer's data list to the control's current element.
    func listControl(_ kind: ListControlOperation.Kind, condition: ComponentTree,
                     expressions: [MathExpression], environment: Environment) throws -> ComponentTree {
        guard condition.exactShape else { throw MathError.unsupported("List conditions need a fixed structural shape for component planning") }
        let explicitNames = expressions.reduce(into: Set<String>()) { $0.formUnion($1.symbols) }
        var globalNames = explicitNames.subtracting(environment.local.keys)
        for expression in expressions {
            for function in expression.functionCalls where engine.nativeFunctions[function] == nil {
                globalNames.formUnion(recursiveGlobals(function, seen: []))
            }
        }
        let locals = environment.local.filter { explicitNames.contains($0.key) }
        var globals: [String: ComponentTree] = [:]
        var dependencies = condition.symbols
        for name in globalNames {
            if let value = environment.global[name] { globals[name] = value }
            else if constants[name] != nil || MathEngine.builtinConstantNames.contains(name) || independentVariables.contains(name) {
                // Ordinary globals already exist in the frame's actual value
                // bindings. Record their structure/dependency without turning
                // every possible branch reference into an eager scope read.
                // Only with's explicit overrides need captured global nodes.
                let value = try binding(name, environment: .init(global: environment.global))
                dependencies.formUnion(value.symbols)
            }
            // An unknown symbol in a branch remains an error only when that
            // branch is needed. No coordinate is sampled to decide reachability.
        }
        for tree in Array(locals.values) + Array(globals.values) { dependencies.formUnion(tree.symbols) }
        let operation = ListControlOperation(kind: kind, condition: condition.controlBinding,
                                             locals: locals.mapValues(\.controlBinding), globals: globals.mapValues(\.controlBinding))
        let root = try node(.listControl(operation), symbols: dependencies)
        let logical: Bool
        if case .logical = kind { logical = true } else { logical = false }
        let shapeEnvironment = ShapeEnvironment(local: environment.local.mapValues(controlShape), global: environment.global.mapValues(controlShape))
        var inferred: [Int: ControlShape] = [:]
        func branchShape(_ index: Int, at path: [Int]) throws -> ControlShape {
            if inferred[index] == nil { inferred[index] = try expressionShape(expressions[index], environment: shapeEnvironment) }
            return selectedShape(inferred[index]!, path: path, condition: condition)
        }
        func project(_ shape: ControlShape, path: [Int]) throws -> ComponentTree {
            if let children = shape.children {
                return try list(children.enumerated().map { try project($0.element, path: path + [$0.offset + 1]) }, extraSymbols: dependencies)
            }
            let valueKind: MathComponentValueKind
            if logical { valueKind = .scalar }
            else if case .atom(let kind) = shape { valueKind = kind }
            else { valueKind = .unknown }
            return try leaf(node(.listControlProjection(root, path: path), symbols: dependencies, kind: valueKind, boolean: logical))
        }
        func result(_ shape: ComponentTree, path: [Int]) throws -> ComponentTree {
            if let children = shape.list {
                return try list(children.enumerated().map { try result($0.element, path: path + [$0.offset + 1]) }, extraSymbols: dependencies)
            }
            let known = try shape.leaf.flatMap { try knownTruth($0) }
            let selected: ControlShape
            switch kind {
            case .conditional:
                if let known {
                    selected = known ? try branchShape(0, at: path) : (expressions.count == 2 ? try branchShape(1, at: path) : .unknown)
                } else {
                    selected = try retainingEmptyGuards(mergedShape(expressions.indices.map { try branchShape($0, at: path) }))
                }
            case .logical(let name, _):
                if let known {
                    selected = name == "and" && !known || name == "or" && known ? .atom(.scalar) : try branchShape(0, at: path)
                } else { selected = try mergedShape([.atom(.scalar), branchShape(0, at: path)]) }
            }
            return try project(selected, path: path)
        }
        return try result(condition, path: [])
    }

    func call(_ name: String, _ arguments: [MathExpression], environment: Environment, depth: Int) throws -> ComponentTree {
        // These special forms have the same precedence as ExpressionEvaluator:
        // they bind names or preserve laziness before ordinary function lookup.
        if name == "if" {
            guard arguments.count == 2 || arguments.count == 3 else { throw MathError.functionArity(name, expected: "2 or 3", actual: arguments.count) }
            let tree = try compile(arguments[0], environment: environment, depth: depth)
            if tree.isList {
                return try listControl(.conditional(value: arguments[1], otherwise: arguments.count == 3 ? arguments[2] : nil), condition: tree,
                                       expressions: Array(arguments.dropFirst()), environment: environment)
            }
            let condition = try scalar(tree, operation: "if")
            if let known = try knownTruth(condition) {
                if known { return try require(leaf(condition), before: compile(arguments[1], environment: environment, depth: depth)) }
                if arguments.count == 3 { return try require(leaf(condition), before: compile(arguments[2], environment: environment, depth: depth)) }
                return try leaf(node(.choice([], otherwise: nil), symbols: nodes[condition].symbols))
            }
            let branch = try compile(arguments[1], environment: environment, depth: depth)
            let fallback: ComponentTree?
            if arguments.count == 3 { fallback = try compile(arguments[2], environment: environment, depth: depth) }
            else { fallback = nil }
            return try choice([(condition, branch)], otherwise: fallback)
        }
        if name == "with" { return try scoped(arguments, environment: environment, depth: depth) }
        if name == "for" { return try comprehension(arguments, environment: environment, depth: depth) }
        if let bindings = try MatrixComprehension.bindings(name, arguments) {
            return try comprehension(bindings, environment: environment, depth: depth, asMatrix: true)
        }
        if ["sum", "product", "sequence"].contains(name), arguments.count == 4 || arguments.count == 5 {
            return try sequence(name, arguments, environment: environment, depth: depth)
        }
        if name == "onDomain" {
            guard arguments.count == 2 else { throw MathError.functionArity(name, expected: "2", actual: arguments.count) }
            let source = try compile(arguments[0], environment: environment, depth: depth)
            let value = try compile(arguments[1], environment: environment, depth: depth)
            return try require(source, before: value)
        }
        if name == "derivative" {
            guard arguments.count == 2 || arguments.count == 3, case .symbol(let variable) = arguments[1] else {
                throw MathError.functionArity(name, expected: "expression, variable, [point]", actual: arguments.count)
            }
            var local = environment
            if arguments.count == 3 { local.local[MathEngine.canonicalIdentifier(variable)] = try compile(arguments[2], environment: environment, depth: depth) }
            return try compile(engine.derivative(arguments[0], variable: variable), environment: local, depth: depth)
        }
        if name == "integral" {
            guard arguments.count == 4, case .symbol(let variable) = arguments[1] else { throw MathError.functionArity(name, expected: "expression, variable, lower, upper", actual: arguments.count) }
            let lower = try scalar(compile(arguments[2], environment: environment, depth: depth), operation: "An integral bound")
            let upper = try scalar(compile(arguments[3], environment: environment, depth: depth), operation: "An integral bound")
            let slot = nextSlot; nextSlot += 1
            var local = environment; local.local[MathEngine.canonicalIdentifier(variable)] = try leaf(node(.slot(slot), kind: .scalar))
            let integrand = try materialize(compile(arguments[0], environment: local, depth: depth))
            return try leaf(node(.integral(integrand: integrand, slot: slot, lower: lower, upper: upper), symbols: symbols([integrand, lower, upper]), kind: nodes[integrand].kind == .scalar ? .scalar : .unknown))
        }
        if name == "member" { return try member(arguments, environment: environment, depth: depth) }
        var actualName = name, actualArguments = arguments, builtinOnly = name == "point"
        if name == "builtin" {
            guard let first = arguments.first, case .symbol(let function) = first else { throw MathError.domain("builtin requires a standard function name") }
            actualName = MathEngine.canonicalIdentifier(function); actualArguments = Array(arguments.dropFirst()); builtinOnly = true
            if actualArguments.isEmpty, MathEngine.builtinConstantNames.contains(actualName), !["true", "false"].contains(actualName) {
                if actualName == "pi" || actualName == "tau" {
                    return try leaf(node(.call(actualName, [], builtinOnly: true, globals: [:]), kind: .scalar))
                }
                return try literal(MathEngine(options: engine.options).evaluate(.symbol(actualName)))
            }
        }
        let values = try actualArguments.map { try compile($0, environment: environment, depth: depth) }
        if !builtinOnly, engine.nativeFunctions[actualName] == nil, let function = engine.userFunctions[actualName] {
            return try userCall(function, arguments: values, environment: environment, depth: depth)
        }
        let native = !builtinOnly && engine.nativeFunctions[actualName] != nil
        if !native, !builtinOnly, let reference = engine.primeReference(actualName) {
            let derivative = try engine.functionDerivative(reference.name, order: reference.order)
            let function = UserFunction(name: actualName, parameters: [derivative.parameter], expression: derivative.expression)
            return try userCall(function, arguments: values, environment: environment, depth: depth)
        }
        if !native, ["random", "shuffle"].contains(actualName.lowercased()) {
            throw MathError.unsupported("Materialize seeded random/shuffled results as a document list before planning components; selected evaluation must not change random call order")
        }
        if !native, !builtinOnly || name == "builtin" {
            if let result = try listCall(actualName, values, environment: environment) { return result }
        }
        let mode: FunctionBroadcast
        if native { mode = engine.nativeBroadcasts[actualName] ?? .none }
        else if !builtinOnly, StatisticalConstructors.distributionNames.contains(actualName.lowercased()), actualName.lowercased() != "discretedist" { mode = .all }
        else if !builtinOnly, engine.primeReference(actualName) != nil { mode = .all }
        else { mode = BuiltinFunctions.broadcastMode(actualName) }
        let eligible = eligibleArguments(mode, count: values.count)
        let global = try environment.global.mapValues(materialize)
        return try broadcast(values, eligible: eligible) { arguments in
            let kind = native ? MathComponentValueKind.unknown : self.callKind(actualName, arguments)
            let id = try self.node(.call(actualName, arguments, builtinOnly: builtinOnly, globals: global),
                                   symbols: self.symbols(arguments + Array(global.values)), kind: kind)
            return try self.opaque(id)
        }
    }

    func eligibleArguments(_ mode: FunctionBroadcast, count: Int) -> Set<Int> {
        switch mode { case .none: return []; case .all: return Set(0..<count); case .arguments(let positions): return positions }
    }
    func callKind(_ name: String, _ arguments: [Int]) -> MathComponentValueKind {
        let name = name.lowercased()
        if StatisticalPlotFunctions.names.contains(name) { return .statistical2D }
        if ["angle", "directedangle", "angleobject", "coterminal", "supplement"].contains(name) { return .angle2D }
        if ["line", "linecoefficients", "supportingline", "ray", "raydirection", "circle", "polygon", "arc", "arccenter", "arcradians", "arcaffine", "ellipse", "ellipseradians", "hyperbola", "hyperbolaradians", "parabola", "parabolaradians", "conic", "parallel", "perpendicular", "perpendicularbisector", "anglebisector", "circumcircle"].contains(name) { return .spatial2D }
        if ["radius", "measure", "signedarea"].contains(name) { return .scalar }
        // Zero dilation can turn an entire geometric object into its center.
        // Do not promise a fixed spatial kind for a varying scale factor.
        if name == "dilate", let first = arguments.first,
           nodes[first].kind == .spatial2D || nodes[first].kind == .angle2D { return .unknown }
        if ["center", "glider", "gliderradians"].contains(name), let first = arguments.first {
            let kind = nodes[first].kind
            if kind == .spatial2D || kind == .point2D { return .point2D }
            if kind == .spatial3D || kind == .point3D { return .point3D }
        }
        if name == "point" { return arguments.count == 2 ? .point2D : (arguments.count == 3 ? .point3D : .unknown) }
        if name == "sphere", arguments.count == 2, nodes[arguments[0]].kind == .point3D { return .spatial3D }
        if ["segment", "triangle"].contains(name), let first = arguments.first {
            let kind = nodes[first].kind
            if arguments.allSatisfy({ nodes[$0].kind == kind }) {
                if kind == .point2D { return .spatial2D }
                if kind == .point3D { return .spatial3D }
            }
        }
        if name == "vector" {
            if arguments.count == 2 || arguments.count == 3, arguments.allSatisfy({ nodes[$0].kind == .scalar }) {
                return arguments.count == 2 ? .spatial2D : .spatial3D
            }
            if let first = arguments.first {
                let kind = nodes[first].kind
                if kind == .point2D || kind == .spatial2D { return .spatial2D }
                if kind == .point3D || kind == .spatial3D { return .spatial3D }
            }
        }
        if BuiltinFunctions.scalarUnaryNames.contains(name) || BuiltinFunctions.scalarBinaryNames.contains(name) || name.hasPrefix("log_") { return .scalar }
        if ["round", "log", "clamp", "min", "max", "sum", "total", "product", "mean", "median", "count", "length", "quantile", "quartile", "variance", "var", "varp", "stdev", "stdevp", "mad", "cov", "covp", "corr", "gcd", "lcm", "det", "determinant", "trace", "rank", "distance", "dot", "norm", "area", "perimeter"].contains(name) { return .scalar }
        if ["translate", "dilate", "rotate", "rotate3d", "reflect", "normalize", "midpoint"].contains(name), let first = arguments.first {
            let kind = nodes[first].kind
            if kind == .angle2D && name != "normalize" && name != "midpoint" { return .angle2D }
            if kind == .point2D || kind == .point3D { return kind }
            if name != "midpoint", kind == .spatial2D || kind == .spatial3D { return kind }
        }
        if name == "cross", arguments.count == 2, arguments.allSatisfy({ nodes[$0].kind == .point3D }) { return .point3D }
        return .unknown
    }

    func userCall(_ function: UserFunction, arguments: [ComponentTree], environment: Environment, depth: Int) throws -> ComponentTree {
        guard arguments.count == function.parameters.count else { throw MathError.functionArity(function.name, expected: String(function.parameters.count), actual: arguments.count) }
        if functionStack.contains(function.name) {
            // Recursive scalar calls retain the original evaluator and recursion
            // limit. A list returned by an opaque recursion is rejected at run
            // time rather than guessing its shape at a sample coordinate.
            let values = try arguments.map(materialize), global = try environment.global.mapValues(materialize)
            var dependencies = symbols(values + Array(global.values))
            for name in recursiveGlobals(function.name, seen: []) {
                dependencies.formUnion(try binding(name, environment: .init(global: environment.global)).symbols)
            }
            let id = try node(.call(function.name, values, builtinOnly: false, globals: global), symbols: dependencies)
            return try opaque(id)
        }
        functionStack.append(function.name)
        defer { functionStack.removeLast() }
        var local = Environment(global: environment.global)
        for (parameter, argument) in zip(function.parameters, arguments) { local.local[parameter] = argument }
        var result = try compile(function.expression, environment: local, depth: depth + 1)
        let used = reachable(result.leaves().map(\.node))
        for argument in arguments {
            // Scalar call arguments remain eager even if the body ignores them.
            // List arguments are demand-driven only where the body actually
            // selects their members; an entirely unused argument is still read.
            if !argument.isList || used.isDisjoint(with: Set(argument.leaves().map(\.node))) {
                result = try require(argument, before: result)
            }
        }
        return result
    }
    func recursiveGlobals(_ name: String, seen: Set<String>) -> Set<String> {
        guard !seen.contains(name), let function = engine.userFunctions[name] else { return [] }
        var result = function.expression.symbols.subtracting(function.parameters)
        for call in function.expression.functionCalls where engine.nativeFunctions[call] == nil {
            result.formUnion(recursiveGlobals(call, seen: seen.union([name])))
        }
        return result
    }

    func scoped(_ arguments: [MathExpression], environment: Environment, depth: Int) throws -> ComponentTree {
        guard arguments.count >= 3, arguments.count % 2 == 1 else { throw MathError.functionArity("with", expected: "expression, variable, value, ...", actual: arguments.count) }
        var local = environment, values: [ComponentTree] = []
        for index in stride(from: 1, to: arguments.count, by: 2) {
            guard case .symbol(let rawName) = arguments[index] else { throw MathError.domain("with requires variable names") }
            let name = MathEngine.canonicalIdentifier(rawName)
            let value = try compile(arguments[index + 1], environment: environment, depth: depth)
            local.local[name] = value; local.global[name] = value; values.append(value)
        }
        var result = try compile(arguments[0], environment: local, depth: depth)
        let used = reachable(result.leaves().map(\.node))
        for value in values where !value.isList || used.isDisjoint(with: Set(value.leaves().map(\.node))) { result = try require(value, before: result) }
        return result
    }

    func require(_ source: ComponentTree, before value: ComponentTree, path: [Int] = []) throws -> ComponentTree {
        if let children = value.list {
            return try list(children.enumerated().map { try require(source, before: $0.element, path: path + [$0.offset + 1]) }, extraSymbols: source.symbols.union(value.symbols), exact: value.exactShape)
        }
        let guardTree = source.wholeCollection == nil ? (source.at(path) ?? source) : source
        let guardID = try materialize(guardTree), valueID = value.leaf!
        return try leaf(node(.required([guardID], value: valueID), symbols: nodes[guardID].symbols.union(nodes[valueID].symbols),
                             kind: nodes[valueID].kind, boolean: nodes[valueID].isBoolean))
    }

    func comprehension(_ arguments: [MathExpression], environment: Environment, depth: Int, asMatrix: Bool = false) throws -> ComponentTree {
        guard arguments.count >= 3, arguments.count % 2 == 1, arguments.count <= 129 else { throw MathError.functionArity("for", expected: "expression and 1...64 variable/list pairs", actual: arguments.count) }
        var names: [String] = [], collections: [[ComponentTree]] = []
        var controls = Set<String>(), count = 1
        for index in stride(from: 1, to: arguments.count, by: 2) {
            guard case .symbol(let variable) = arguments[index] else { throw MathError.domain("A comprehension binder must be a variable name") }
            let name = MathEngine.canonicalIdentifier(variable)
            guard !names.contains(name) else { throw MathError.domain("A comprehension cannot bind the same variable twice") }
            let source = try compile(arguments[index + 1], environment: environment, depth: depth)
            guard let values = source.list else { throw MathError.domain("A comprehension requires list collections") }
            guard source.exactShape else { throw MathError.unsupported("A Cartesian comprehension requires collections with fixed structural lengths") }
            let multiplied = count.multipliedReportingOverflow(by: values.count)
            guard !multiplied.overflow, multiplied.partialValue <= 100_000 else { throw MathError.resourceLimit("A comprehension exceeds 100000 combinations") }
            count = multiplied.partialValue; names.append(name); collections.append(values); controls.formUnion(source.symbols)
        }
        let matrix = asMatrix ? try MatrixComprehension(axes: collections) : nil
        var output: [ComponentTree] = []
        func visit(_ index: Int, _ local: Environment, bound: [ComponentTree]) throws {
            if index == names.count {
                var value = try compile(arguments[0], environment: local, depth: depth + 1)
                let used = reachable(value.leaves().map(\.node))
                for input in bound where !input.isList || used.isDisjoint(with: Set(input.leaves().map(\.node))) { value = try require(input, before: value) }
                output.append(value); return
            }
            for value in collections[index] {
                var nested = local; nested.local[names[index]] = value
                try visit(index + 1, nested, bound: bound + [value])
            }
        }
        try visit(0, environment, bound: [])
        if let matrix {
            let rows = try matrix.grouped(output).map { try list($0) }
            let cells = try materialize(list(rows, extraSymbols: controls))
            // A matrix is one typed value, including when its axes have
            // length one. Preserve all cells until the matrix operation runs.
            return try leaf(node(.call("matrix", [cells], builtinOnly: true, globals: [:]), symbols: nodes[cells].symbols))
        }
        return try list(output, extraSymbols: controls)
    }

    func sequence(_ name: String, _ arguments: [MathExpression], environment: Environment, depth: Int) throws -> ComponentTree {
        guard case .symbol(let variable) = arguments[1] else { throw MathError.domain("A sequence index must be a variable name") }
        let start = try scalar(compile(arguments[2], environment: environment, depth: depth), operation: "A sequence bound")
        let end = try scalar(compile(arguments[3], environment: environment, depth: depth), operation: "A sequence bound")
        let step: Int?
        if arguments.count == 5 { step = try scalar(compile(arguments[4], environment: environment, depth: depth), operation: "A sequence stride") }
        else { step = nil }
        let dependencies = symbols([start, end] + (step.map { [$0] } ?? []))
        let indices = try node(.sequenceIndices(start: start, end: end, step: step), symbols: dependencies)
        guard let value = try constantValue(indices) else { throw MathError.unsupported("Sequence bounds depending on a plot coordinate have no fixed list shape") }
        let indexTree = try projected(indices, value: value)
        var output: [ComponentTree] = []
        for index in indexTree.list! {
            var local = environment; local.local[MathEngine.canonicalIdentifier(variable)] = index
            output.append(try require(index, before: compile(arguments[0], environment: local, depth: depth + 1)))
        }
        if name == "sequence" { return try list(output, extraSymbols: dependencies) }
        guard !output.isEmpty else {
            let guardID = try node(.projection(indices, path: [], shape: ComponentShape(value)), symbols: dependencies)
            return try require(leaf(guardID), before: literal(.integer(name == "product" ? 1 : 0)))
        }
        return try reduce(name, output)
    }

    func member(_ arguments: [MathExpression], environment: Environment, depth: Int) throws -> ComponentTree {
        guard arguments.count >= 2, case .symbol(let member) = arguments[1] else { throw MathError.domain("A member call requires a receiver and property name") }
        if ["random", "shuffle"].contains(member.lowercased()) { throw MathError.unsupported("Materialize seeded simulations in the document before selective component evaluation") }
        let values = try ([arguments[0]] + Array(arguments.dropFirst(2))).map { try compile($0, environment: environment, depth: depth) }
        return try broadcast(values, eligible: Set(values.indices)) { inputs in
            let numeric = ["x", "y", "z", "dot", "pdf", "pmf", "cdf", "inversecdf", "quantile", "mean", "median", "var", "variance", "stdev", "stddev", "p", "pleft", "pright", "score", "statistic", "dof", "df", "stderr", "estimate", "lower", "upper", "confidence", "level", "red", "green", "blue", "length", "magnitude", "radius", "area", "perimeter", "measure", "radians", "signedarea"].contains(member.lowercased())
            let id = try self.node(.member(member, inputs), symbols: self.symbols(inputs), kind: numeric ? .scalar : .unknown)
            return try self.opaque(id)
        }
    }

    /// A scalar piecewise count with only literal leaves has a finite upper
    /// bound without probing a coordinate. A missing branch remains a domain
    /// error at evaluation time. Do not try to bound arbitrary functions.
    private func maximumFrequency(_ index: Int, depth: Int = 0) throws -> Int? {
        try Task.checkCancellation()
        guard depth <= engine.options.maximumRecursionDepth else { return nil }
        staticSteps += 1
        guard staticSteps <= min(engine.options.maximumSteps, 1_000_000) else {
            throw MathError.resourceLimit("Structural frequency analysis exhausted its step budget")
        }
        switch nodes[index].operation {
        case .literal(.exact(let count)):
            guard count.isInteger, let n = count.numerator.int64Value, (0...100_000).contains(n) else { return nil }
            return Int(n)
        case .required(_, let value): return try maximumFrequency(value, depth: depth + 1)
        case .choice(let branches, let otherwise):
            var maximum = 0
            var choices = branches.compactMap(\.value)
            if let otherwise { choices.append(otherwise) }
            guard !choices.isEmpty else { return nil }
            for child in choices {
                guard let count = try maximumFrequency(child, depth: depth + 1) else { return nil }
                maximum = max(maximum, count)
            }
            return maximum
        default: return nil
        }
    }

    /// The list index is structural. The ordinary operation supplies the actual
    /// list at a coordinate and projection reports a local domain hole whenever
    /// that index is absent there. A reducer may never use the upper bound as
    /// the actual list length.
    private func boundedCollection(_ id: Int, count: Int, element: ComponentShape) throws -> ComponentTree {
        guard count > 0, count <= 100_000 else { throw MathError.unsupported("The changing collection needs a positive finite shape bound") }
        let dependencies = nodes[id].symbols
        func project(_ shape: ComponentShape, path: [Int]) throws -> ComponentTree {
            switch shape {
            case .atom(let kind):
                return try leaf(node(.projection(id, path: path, shape: nil), symbols: dependencies, kind: kind))
            case .list(let children):
                return try list(children.enumerated().map { try project($0.element, path: path + [$0.offset + 1]) })
            }
        }
        diagnostics.append("Collection length may vary. Each one-based position is drawn only where the result contains it.")
        var result = try list((1...count).map { try project(element, path: [$0]) }, extraSymbols: dependencies, exact: false)
        result.wholeCollection = id
        return result
    }

    func listCall(_ originalName: String, _ values: [ComponentTree], environment: Environment) throws -> ComponentTree? {
        let name = originalName.lowercased()
        if name == "join" {
            guard values.allSatisfy(\.exactShape) else { throw MathError.unsupported("Joining variable-length graph lists needs an explicitly fixed list") }
            return try list(values.flatMap { $0.list ?? [$0] })
        }
        if name == "reverse" {
            guard values.count == 1, let children = values[0].list else { throw MathError.domain("reverse requires one list") }
            guard values[0].exactShape else { throw MathError.unsupported("Reversing a variable-length graph list has no fixed structural index mapping") }
            return try list(Array(children.reversed()))
        }
        if name == "repeat" {
            guard values.count == 2 else { throw MathError.functionArity(name, expected: "2", actual: values.count) }
            let countID = try materialize(values[1])
            guard let counts = try constantValue(countID) else {
                guard let bound = try maximumFrequency(countID), bound > 0, values[0].exactShape else {
                    throw MathError.unsupported("Repeat counts depending on a plot coordinate have no fixed structural bound")
                }
                let arguments = try [materialize(values[0]), countID]
                let id = try node(.call("repeat", arguments, builtinOnly: true, globals: [:]), symbols: symbols(arguments))
                return try boundedCollection(id, count: bound, element: values[0].shape)
            }
            let indexSource: MathValue
            if counts.listValue != nil {
                guard let children = values[0].list else { throw MathError.domain("Frequency repeat requires a list of values") }
                indexSource = .list(children.indices.map { .integer(Int64($0 + 1)) })
            } else { indexSource = .integer(1) }
            let indices = try node(.call("repeat", [materialize(literal(indexSource)), countID], builtinOnly: true, globals: [:]), symbols: nodes[countID].symbols)
            let expected = try constantValue(indices)!
            let indexTree = try projected(indices, value: expected)
            let source = counts.listValue == nil ? [values[0]] : values[0].list!
            return try list(indexTree.list!.map { try selected(source, index: scalar($0, operation: "Repeat index")) })
        }
        if name == "range" || name == "rangepattern" || name == "unique" {
            let ids = try values.map(materialize)
            let id = try node(.call(originalName, ids, builtinOnly: true, globals: [:]), symbols: symbols(ids))
            if let result = try constantValue(id) { return try projected(id, value: result) }
            if name == "unique", values.count == 1, let source = values[0].list, let first = source.first,
               source.allSatisfy({ $0.shape == first.shape }) {
                // Reuses of a single binding node have exactly the same value
                // in one evaluation frame, even if it changes between samples.
                var encountered = Set<Int>()
                let bound = source.reduce(0) { n, item in
                    if let leaf = item.leaf, !encountered.insert(leaf).inserted { return n }
                    return n + 1
                }
                return try boundedCollection(id, count: bound, element: first.shape)
            }
            throw MathError.unsupported("\(originalName) has an input-dependent list shape; materialize it in a document list before plotting components")
        }
        if name == "at" {
            guard values.count == 2, let source = values[0].list else { throw MathError.domain("at requires a list and one-based indices") }
            if let indices = values[1].list {
                guard values[0].exactShape, values[1].exactShape else { throw MathError.unsupported("List filtering needs fixed source/index shapes") }
                let sourceIndices = try literal(.list(source.indices.map { .integer(Int64($0 + 1)) }))
                let selection = try node(.call("at", [materialize(sourceIndices), materialize(values[1])], builtinOnly: true, globals: [:]), symbols: values[1].symbols)
                if let actual = try constantValue(selection) {
                    let selectors = try projected(selection, value: actual)
                    return try list(selectors.list!.map { try selected(source, index: scalar($0, operation: "List index")) })
                }
                var output: [ComponentTree] = []
                for index in indices.indices {
                    let selector = try node(.projection(selection, path: [index + 1], shape: nil), symbols: nodes[selection].symbols, kind: .scalar)
                    output.append(try selected(source, index: selector))
                }
                return try list(output, extraSymbols: values[1].symbols, exact: false)
            }
            return try selected(source, index: scalar(values[1], operation: "A list index"))
        }
        if name == "slice" {
            guard values.count == 2 || values.count == 3, let source = values[0].list else { throw MathError.domain("slice requires a list and one-based endpoints") }
            guard values[0].exactShape else { throw MathError.unsupported("A slice requires a source list of fixed structural length") }
            let first = try scalar(values[1], operation: "Slice start")
            let last: Int?
            if values.count == 3 { last = try scalar(values[2], operation: "Slice end") }
            else { last = nil }
            let parameters: [Int] = [first] + (last.map { [$0] } ?? [])
            let sourceIndices = try materialize(literal(.list(source.indices.map { .integer(Int64($0 + 1)) })))
            let indexList = try node(.call("slice", [sourceIndices] + parameters, builtinOnly: true, globals: [:]), symbols: symbols(parameters))
            if let actual = try constantValue(indexList) {
                let selectors = try projected(indexList, value: actual)
                return try list(selectors.list!.map { try selected(source, index: scalar($0, operation: "Slice index")) })
            }
            var output: [ComponentTree] = []
            for offset in source.indices {
                let index = try node(.sliceIndex(first: first, last: last, count: source.count, offset: offset), symbols: symbols(parameters), kind: .scalar)
                output.append(try selected(source, index: index))
            }
            return try list(output, extraSymbols: symbols(parameters), exact: false)
        }
        if name == "sort" {
            guard values.count == 1 || values.count == 2, let source = values[0].list else { throw MathError.domain("sort requires a list and optional keys") }
            guard values.allSatisfy(\.exactShape) else { throw MathError.unsupported("Sorting requires a fixed structural list length") }
            let keys = values.count == 2 ? values[1] : values[0]
            let indices = try literal(.list(source.indices.map { .integer(Int64($0 + 1)) }))
            let order = try node(.call("sort", [materialize(indices), materialize(keys)], builtinOnly: true, globals: [:]), symbols: keys.symbols)
            var output: [ComponentTree] = []
            for index in source.indices {
                let selector = try node(.projection(order, path: [index + 1], shape: nil), symbols: keys.symbols, kind: .scalar)
                output.append(try selected(source, index: selector))
            }
            return try list(output)
        }
        if ["sum", "total", "product", "mean"].contains(name) {
            let elements = values.flatMap { $0.list ?? [$0] }
            if values.contains(where: { !$0.exactShape }) {
                // Only scalar collections have a statically scalar reduction.
                // Evaluate the original operation, never its maximum capacity.
                for element in elements {
                    guard case .leaf(let id) = element.content, nodes[id].kind == .scalar else {
                        throw MathError.unsupported("Reducing this changing collection has no fixed structural shape")
                    }
                }
                let ids = try values.map(materialize)
                return try leaf(node(.call(originalName, ids, builtinOnly: true, globals: [:]),
                                     symbols: symbols(ids), kind: .scalar))
            }
            guard !elements.isEmpty else {
                if name == "mean" { throw MathError.domain("mean requires at least one value") }
                return try literal(.integer(name == "product" ? 1 : 0))
            }
            return try reduce(name, elements)
        }
        return nil
    }

    func reduce(_ name: String, _ elements: [ComponentTree]) throws -> ComponentTree {
        // The shared reducer preserves its original left-to-right rounding and
        // iteration budget. Expanding a long sum into a deeply nested AST would
        // incorrectly spend recursion depth on ordinary data-list elements.
        try broadcast(elements, eligible: Set(elements.indices)) { arguments in
            let kind = arguments.allSatisfy({ self.nodes[$0].kind == .scalar }) ? MathComponentValueKind.scalar : self.commonKind(arguments)
            return try self.leaf(self.node(.call(name, arguments, builtinOnly: true, globals: [:]), symbols: self.symbols(arguments), kind: kind))
        }
    }

    func selected(_ candidates: [ComponentTree], index: Int) throws -> ComponentTree {
        if immutable(index) {
            do {
                if let constant = try constantValue(index) {
                    let position = try BuiltinFunctions.integer(constant)
                    if position >= 1, position <= candidates.count { return try require(leaf(index), before: candidates[position - 1]) }
                }
            } catch MathError.domain { /* A domain error remains local to this component. */ }
            catch MathError.divisionByZero { /* Evaluated only if this component is requested. */ }
        }
        guard !candidates.isEmpty else { return try leaf(node(.selection(index: index, candidates: []), symbols: nodes[index].symbols)) }
        return try merge(candidates.map(Optional.some)) { _, leaves in
            let choices = leaves.map { $0?.leaf }
            let available = choices.compactMap { $0 }
            return try self.leaf(self.node(.selection(index: index, candidates: choices), symbols: self.nodes[index].symbols.union(self.symbols(available)), kind: self.commonKind(available)))
        }
    }

    func immutable(_ index: Int) -> Bool {
        !reachable([index]).contains { identifier in
            switch nodes[identifier].operation {
            case .binding(let name, let path):
                return !(path.isEmpty && ["true", "false"].contains(name) && constants[name] == nil && !independentVariables.contains(name))
            case .slot: return true
            case .listControl, .listControlProjection: return true
            case .call(let name, _, let builtinOnly, _): return !builtinOnly && (engine.nativeFunctions[name] != nil || engine.userFunctions[name] != nil)
            default: return false
            }
        }
    }
    func knownTruth(_ index: Int) throws -> Bool? {
        guard immutable(index) else { return nil }
        do {
            let result = try constantValue(index).map(truth)
            if result != nil {
                for identifier in reachable([index]) {
                    if case .binding(let name, _) = nodes[identifier].operation, ["true", "false"].contains(name) {
                        structuralConstants[name] = .boolean(name == "true")
                    }
                }
            }
            return result
        }
        catch MathError.domain { return nil }
        catch MathError.divisionByZero { return nil }
    }

    /// Shape evaluation is permitted only when all actual inputs are already
    /// bound. In particular, an internal integration slot is not a sample at 0.
    func constantValue(_ index: Int) throws -> MathValue? {
        guard nodes[index].symbols.isEmpty else { return nil }
        let visited = reachable([index])
        if visited.contains(where: {
            switch nodes[$0].operation {
            case .slot, .listControl, .listControlProjection: return true
            case .call(let name, _, let builtinOnly, _):
                // A closed expression may still call an opaque native
                // implementation or recursive function. Probing it would
                // spend side effects before a component is even requested.
                return !builtinOnly && (engine.nativeFunctions[name] != nil || engine.userFunctions[name] != nil)
            default: return false
            }
        }) { return nil }
        var configured = engine
        let remaining = min(engine.options.maximumSteps, 1_000_000) - staticSteps
        guard remaining > 0 else { throw MathError.resourceLimit("Structural component preparation exhausted its step budget") }
        configured.options.maximumSteps = remaining
        let evaluator = ExpressionEvaluator(engine: configured, globalBindings: constants, componentSelection: true)
        defer { staticSteps += evaluator.steps }
        return try ComponentEvaluationFrame(nodes: nodes, evaluator: evaluator, bindings: constants).evaluate(index)
    }
    func opaque(_ index: Int) throws -> ComponentTree {
        if nodes[index].kind != .unknown { return leaf(index) }
        do {
            if let value = try constantValue(index) { return try projected(index, value: value) }
        } catch MathError.domain { return leaf(index) }
        catch MathError.divisionByZero { return leaf(index) }
        catch MathError.notReal { return leaf(index) }
        return leaf(index)
    }
    func projected(_ index: Int, value: MathValue, path: [Int] = [], shape: ComponentShape? = nil) throws -> ComponentTree {
        let shape = shape ?? ComponentShape(value)
        if let values = value.listValue {
            return try list(values.enumerated().map { try projected(index, value: $0.element, path: path + [$0.offset + 1], shape: shape) }, extraSymbols: nodes[index].symbols)
        }
        let id = try node(.projection(index, path: path, shape: shape), symbols: nodes[index].symbols, kind: ComponentShape.kind(value))
        return leaf(id)
    }
    func reachable(_ roots: [Int]) -> Set<Int> {
        var found = Set<Int>(), stack = roots
        while let value = stack.popLast() {
            if found.insert(value).inserted { stack.append(contentsOf: nodes[value].children) }
        }
        return found
    }
}
