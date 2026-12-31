import Foundation

public typealias AngleMode = EvaluationOptions.AngleUnit
public typealias NativeMathFunction = @Sendable ([MathValue]) throws -> MathValue

/// Shared, deterministic calculation engine used by the GUI, CLI and MCP.
/// Rational operations are arbitrary precision; transcendental operations use IEEE binary64.
public struct MathEngine: Sendable {
    public var options: EvaluationOptions
    public var constants: [String: MathValue]
    public private(set) var userFunctions: [String: UserFunction]
    var nativeFunctions: [String: NativeMathFunction]
    var nativeBroadcasts: [String: FunctionBroadcast]
    var matrixBackend: MatrixBackend?
    var distributionBackend: DistributionBackend?
    var inferenceBackend: InferenceBackend?
    var regressionBackend: RegressionBackend?
    var geometryBackend: GeometryBackend?
    /// Persist this seed in the owning document to reproduce simulation results.
    public var randomSeed: UInt64
    public var angleMode: AngleMode {
        get { options.angleUnit }
        set { options.angleUnit = newValue }
    }
    public init(angleMode: AngleMode = .radians, randomSeed: UInt64 = 0) {
        options = EvaluationOptions(angleUnit: angleMode)
        constants = [:]; userFunctions = [:]; nativeFunctions = [:]; nativeBroadcasts = [:]; matrixBackend = nil
        distributionBackend = nil; inferenceBackend = nil; regressionBackend = nil; geometryBackend = nil; self.randomSeed = randomSeed
    }
    public init(options: EvaluationOptions, randomSeed: UInt64 = 0) {
        self.options = options; constants = [:]; userFunctions = [:]; nativeFunctions = [:]; nativeBroadcasts = [:]; matrixBackend = nil
        distributionBackend = nil; inferenceBackend = nil; regressionBackend = nil; geometryBackend = nil; self.randomSeed = randomSeed
    }
    public static let builtinFunctionNames: Set<String> = Set([
        "sin", "cos", "tan", "sec", "csc", "cot", "asin", "acos", "atan", "atan2", "arcsin", "arccos", "arctan", "asec", "acsc", "acot", "arcsec", "arccsc", "arccot",
        "sinh", "cosh", "tanh", "sech", "csch", "coth", "asinh", "acosh", "atanh", "asech", "acsch", "acoth", "arcsinh", "arccosh", "arctanh",
        "sqrt", "root", "nthroot", "cbrt", "exp", "ln", "log", "log10", "log2", "abs", "sign", "sgn", "floor", "ceil", "round", "trunc", "mod", "remainder", "factorial", "nCr", "nPr", "ncr", "npr", "gcd", "lcm",
        "real", "imag", "imaginary", "conj", "arg", "complex", "polar", "degrees", "radians", "min", "max", "sum", "total", "product", "mean", "median", "count", "length", "join", "sort", "reverse", "unique", "repeat", "range", "sequence", "at", "quantile", "quartile", "variance", "var", "varp", "stdev", "stdevp", "mad", "cov", "covp", "corr",
        "if", "with", "for", "rangePattern", "slice", "derivative", "integral", "onDomain", "builtin", "erf", "gamma", "lgamma", "hypot", "clamp",
        "matrix", "identity", "zeros", "matmul", "matadd", "matsub", "transpose", "trace", "det", "determinant", "inverse", "rref", "rank", "rows", "columns", "eigenvalues", "eigenvectors", "nullspace", "leftnullspace", "rowspace", "columnspace", "pseudoinverse", "singularvalues", "matrixAt", "matrixRows", "matrixColumns", "matrixSlice",
        "normaldist", "tdist", "chisqdist", "uniformdist", "binomialdist", "poissondist", "geodist", "discretedist", "exponentialdist", "gammadist", "betadist", "fdist",
        "ztest", "ttest", "pairedttest", "slopetest", "zproptest", "chisqtest", "chisqgof", "member", "random", "shuffle",
        "point", "rgb", "hsv", "okhsv", "oklab", "oklch"
    ]).union(SpatialFunctions.names).union(GeometryFunctions.names)
    public static let builtinConstantNames: Set<String> = ["pi", "tau", "e", "i", "true", "false"]
    public static let geometryFunctionNames: Set<String> = GeometryFunctions.names
    public var functionNames: Set<String> { Self.builtinFunctionNames.union(userFunctions.keys).union(nativeFunctions.keys) }
    /// User and installed native functions, excluding built-ins and special forms.
    /// Consumers use this dispatch metadata before interpreting a call structurally.
    public var customFunctionNames: Set<String> { Set(userFunctions.keys).union(nativeFunctions.keys) }
    /// Native implementations take precedence over same-named user definitions.
    /// Structural consumers must retain that dispatch order when expanding calls.
    public var nativeFunctionNames: Set<String> { Set(nativeFunctions.keys) }
    /// Use this spelling for dependency keys and externally supplied bindings.
    /// It follows the parser's Unicode, Greek and TeX-subscript normalization.
    /// Validation is separate so existing nonthrowing variable setters remain
    /// source compatible; malformed identifiers are not made into valid ones.
    public static func canonicalIdentifier(_ source: String) -> String {
        let name = source.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        if name.utf8.allSatisfy({ $0 < 128 }), !name.contains("\\"), !name.contains("{") { return name }
        return (try? MathInputNormalizer.normalize(name).text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? name
    }
    public static func validatedIdentifier(_ source: String) throws -> String {
        let name = canonicalIdentifier(source)
        guard let first = name.first, first.isLetter || first == "_",
              name.dropFirst().allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "'" }),
              !["and", "or", "not", "for", "with"].contains(name) else { throw MathError.domain("Expected one mathematical identifier: \(source)") }
        return name
    }
    static func canonicalBindings<Value>(_ values: [String: Value]) -> [String: Value] {
        var result: [String: Value] = [:]
        // Apply canonical spellings first, then aliases deterministically.
        // Explicit per-call bindings are merged after all persistent constants.
        for key in values.keys.sorted() where canonicalIdentifier(key) == key { result[key] = values[key] }
        for key in values.keys.sorted() where canonicalIdentifier(key) != key { result[canonicalIdentifier(key)] = values[key] }
        return result
    }
    public mutating func setVariable(name: String, value: MathValue) {
        let key = Self.canonicalIdentifier(name)
        for existing in Array(constants.keys) where Self.canonicalIdentifier(existing) == key { constants.removeValue(forKey: existing) }
        constants[key] = value
    }
    public mutating func removeVariable(name: String) {
        let key = Self.canonicalIdentifier(name)
        for existing in Array(constants.keys) where Self.canonicalIdentifier(existing) == key { constants.removeValue(forKey: existing) }
    }
    public mutating func define(name: String, parameters: [String], expression: String) throws {
        try defineAll([UserFunctionSource(name: name, parameters: parameters, expression: expression)])
    }
    /// Reserve the real signatures before parsing any body. Forward references
    /// and mutual recursion therefore never depend on document order, and no
    /// executable placeholder is installed if one of the bodies is invalid.
    public mutating func defineAll(_ definitions: [UserFunctionSource]) throws {
        let normalized = try definitions.map { definition in
            UserFunctionSource(name: try Self.validatedIdentifier(definition.name), parameters: try definition.parameters.map(Self.validatedIdentifier), expression: definition.expression)
        }
        let names = normalized.map(\.name)
        guard Set(names).count == names.count else { throw MathError.domain("A function definition batch contains duplicate names") }
        for definition in normalized {
            guard !definition.name.isEmpty, Set(definition.parameters).count == definition.parameters.count, !definition.parameters.contains(where: \.isEmpty) else { throw MathError.domain("Function names and unique parameters must be nonempty") }
            guard !["onDomain", "builtin", "point"].contains(definition.name) else { throw MathError.domain("\(definition.name) is a reserved calculation operation") }
        }
        let parser = MathParser(knownFunctions: functionNames.union(names), customFunctions: customFunctionNames.union(names))
        let parsed = try normalized.map { definition in
            UserFunction(name: definition.name, parameters: definition.parameters, expression: try parser.parse(definition.expression))
        }
        for function in parsed { userFunctions[function.name] = function }
    }
    public mutating func defineFunctions(_ definitions: [UserFunctionSource]) throws {
        try defineAll(definitions)
    }
    public mutating func registerFunction(name: String, broadcast: FunctionBroadcast = .none, implementation: @escaping NativeMathFunction) {
        let key = Self.canonicalIdentifier(name)
        nativeFunctions[key] = implementation; nativeBroadcasts[key] = broadcast
    }
    public func parse(_ source: String) throws -> MathExpression {
        try Task.checkCancellation()
        return try MathParser(knownFunctions: functionNames, customFunctions: customFunctionNames).parse(source)
    }
    public func evaluate(_ source: String, variables: [String: Double] = [:]) throws -> MathValue {
        try evaluate(parse(source), variables: variables)
    }
    public func evaluate(_ expression: MathExpression, variables: [String: Double] = [:]) throws -> MathValue {
        try evaluate(expression, bindings: variables.mapValues(MathValue.real))
    }
    public func evaluate(_ source: String, bindings: [String: MathValue]) throws -> MathValue {
        try evaluate(parse(source), bindings: bindings)
    }
    public func evaluate(_ expression: MathExpression, bindings: [String: MathValue]) throws -> MathValue {
        try Task.checkCancellation()
        guard options.maximumSteps > 0, options.maximumRecursionDepth > 0 else { throw MathError.resourceLimit("Evaluation limits must be positive") }
        var variables = Self.canonicalBindings(constants)
        variables.merge(Self.canonicalBindings(bindings)) { _, new in new }
        let evaluator = ExpressionEvaluator(engine: self, globalBindings: variables, randomSource: expression.description)
        return try evaluator.evaluate(expression, variables: variables, depth: 0)
    }
    public func evaluateReal(_ source: String, variables: [String: Double] = [:]) throws -> Double {
        try evaluate(source, variables: variables).requireReal()
    }
    public func evaluateReal(_ expression: MathExpression, variables: [String: Double] = [:]) throws -> Double {
        try evaluate(expression, variables: variables).requireReal()
    }
}

final class ExpressionEvaluator {
    let engine: MathEngine
    let componentSelection: Bool
    var globalBindings: [String: MathValue]
    // Symbolic turns are scoped exactly like numeric arguments. Do not
    // attach expression provenance to serializable binary64 MathValues.
    var localTurns: [String: RadianSource] = [:]
    var globalTurns: [String: RadianSource] = [:]
    var steps = 0
    var randomFrameSeed: UInt64
    var randomOrdinal: UInt64 = 0
    init(engine: MathEngine, globalBindings: [String: MathValue], randomSource: String = "", componentSelection: Bool = false) {
        self.engine = engine; self.globalBindings = globalBindings
        self.componentSelection = componentSelection
        randomFrameSeed = SimulationSeed.derive(engine.randomSeed, components: ["expression", randomSource])
    }
    func nextRandomSeed(_ operation: String, values: [MathValue]) throws -> UInt64 {
        let ordinal = randomOrdinal; randomOrdinal &+= 1
        return SimulationSeed.derive(randomFrameSeed, components: [operation, String(ordinal)] + (try values.map(SimulationSeed.key)))
    }
    func random(receiver: MathValue?, arguments: [MathValue]) throws -> MathValue {
        try requireRandomCallOrder()
        try BuiltinFunctions.arity("random", arguments, 0...2)
        var remaining = 100_000
        return try broadcastArguments(arguments) { values in
            let count = values.isEmpty ? 1 : try BuiltinFunctions.integer(values[0])
            guard count >= 0, count <= remaining else { throw MathError.resourceLimit("One random call may produce at most 100000 samples, including broadcast results") }
            remaining -= count
            if values.count == 2 { try SimulationSeed.validateExtraSeed(values[1]) }
            let seed = try nextRandomSeed("random", values: (receiver.map { [$0] } ?? []) + values)
            let result = try SimulationExpressions.sample(receiver: receiver, count: count, seed: seed, engine: engine)
            return values.isEmpty ? result[0] : .list(result)
        }
    }
    func shuffled(receiver: MathValue, arguments: [MathValue]) throws -> MathValue {
        try requireRandomCallOrder()
        try BuiltinFunctions.arity("shuffle", arguments, 0...1)
        let count = try receiver.requireList().count
        var remaining = 100_000
        return try broadcastArguments(arguments) { values in
            guard count <= remaining else { throw MathError.resourceLimit("One shuffle call may produce at most 100000 elements, including broadcast results") }
            remaining -= count
            if let extraSeed = values.first { try SimulationSeed.validateExtraSeed(extraSeed) }
            let seed = try nextRandomSeed("shuffle", values: [receiver] + values)
            return try SimulationExpressions.shuffle(receiver, seed: seed)
        }
    }
    private func requireRandomCallOrder() throws {
        guard !componentSelection else {
            throw MathError.unsupported("Materialize seeded random/shuffled results as a document list before planning components; selected evaluation must not change random call order")
        }
    }
    func evaluate(_ expression: MathExpression, variables: [String: MathValue], depth: Int,
                  capture: RadianCapture? = nil) throws -> MathValue {
        try consumeStep(depth: depth)
        capture?.source = nil
        switch expression {
        case .number(let value): return .exact(value)
        case .real(let value): return try checked(.real(value))
        case .symbol(let originalName):
            let name = MathEngine.canonicalIdentifier(originalName)
            if let value = variables[name] {
                capture?.source = localTurns[name]
                return try checked(value)
            }
            if engine.angleMode == .radians { capture?.source = .constant(name) }
            switch name {
            case "pi": return .real(.pi)
            case "tau": return .real(2 * .pi)
            case "e": return .real(exp(1))
            case "i": return .complex(ComplexNumber(real: 0, imaginary: 1))
            case "true": return .boolean(true)
            case "false": return .boolean(false)
            default: throw MathError.undefinedSymbol(name)
            }
        case .list(let values):
            let (items, sources) = try callArguments(values, variables: variables, depth: depth, preserving: capture != nil)
            capture?.source = .members(sources)
            return .list(items)
        case .piecewise(let branches, let otherwise):
            for (index, branch) in branches.enumerated() {
                let condition = try evaluate(branch.condition, variables: variables, depth: depth + 1)
                if condition.listValue != nil {
                    let remaining = Array(branches.dropFirst(index + 1))
                    let fallback: MathExpression? = remaining.isEmpty ? otherwise : .piecewise(remaining, otherwise: otherwise)
                    return try evaluateListControl(.conditional(value: branch.value, otherwise: fallback), condition: condition, variables: variables, depth: depth, capture: capture)
                }
                if try truth(condition) { return try evaluate(branch.value, variables: variables, depth: depth + 1, capture: capture) }
            }
            if let otherwise { return try evaluate(otherwise, variables: variables, depth: depth + 1, capture: capture) }
            throw MathError.domain("No piecewise branch applies at this point")
        case .unary(let operation, let child):
            let value = try evaluate(child, variables: variables, depth: depth + 1, capture: capture)
            let result = try applyUnary(operation, value: value)
            capture?.source = capture?.source?.unary(operation)
            return result
        case .binary(let operation, let left, let right):
            if operation == "~" {
                guard variables == globalBindings else { throw MathError.unsupported("A regression relation requires a standalone global scope; publish its coefficients before using them inside a function or comprehension") }
                return .regression(try engine.regression(expression, bindings: variables))
            }
            let leftCapture = capture.map { _ in RadianCapture() }
            let a = try evaluate(left, variables: variables, depth: depth + 1, capture: leftCapture)
            if operation == "^", case .symbol("T") = right, let matrix = a.matrixValue { return .matrix(try matrix.transposed()) }
            if (operation == "and" || operation == "or"), a.listValue != nil {
                return try evaluateListControl(.logical(operation, right: right), condition: a, variables: variables, depth: depth)
            }
            if operation == "and", try !truth(a) { return .boolean(false) }
            if operation == "or", try truth(a) { return .boolean(true) }
            let rightCapture = capture.map { _ in RadianCapture() }
            let b = try evaluate(right, variables: variables, depth: depth + 1, capture: rightCapture)
            if operation == "and" || operation == "or" {
                return try broadcastArguments([b]) { .boolean(try truth($0[0])) }
            }
            let result = try arithmetic(operation, a, b, matrixBackend: engine.matrixBackend)
            capture?.source = try RadianSource.combine(operation, a, b, leftCapture?.source, rightCapture?.source, result: result)
            return result
        case .call(let originalName, let arguments):
            let name = MathEngine.canonicalIdentifier(originalName)
            let matrixBindings = try MatrixComprehension.bindings(name, arguments)
            if name == "builtin", matrixBindings == nil {
                guard let first = arguments.first, case .symbol(let rawFunction) = first else { throw MathError.domain("builtin requires the name of a standard mathematical function followed by its arguments") }
                let function = MathEngine.canonicalIdentifier(rawFunction)
                let (values, origins) = try callArguments(Array(arguments.dropFirst()), variables: variables, depth: depth,
                    preserving: RadianForm.applies(function, engine: engine, builtinOnly: true))
                if values.isEmpty {
                    if engine.angleMode == .radians { capture?.source = .constant(function) }
                    switch function {
                    case "pi": return .real(.pi)
                    case "tau": return .real(2 * .pi)
                    case "e": return .real(exp(1))
                    case "i": return .complex(ComplexNumber(real: 0, imaginary: 1))
                    default: break
                    }
                }
                return try applyCall(function, values: values, variables: variables, depth: depth, builtinOnly: true,
                                     sources: origins, capture: capture)
            }
            if name == "onDomain" {
                guard arguments.count == 2 else { throw MathError.functionArity(name, expected: "source, value", actual: arguments.count) }
                _ = try evaluate(arguments[0], variables: variables, depth: depth + 1)
                return try evaluate(arguments[1], variables: variables, depth: depth + 1, capture: capture)
            }
            if name == "member" {
                guard arguments.count >= 2, case .symbol(let member) = arguments[1] else { throw MathError.domain("A member call requires a receiver and a property name") }
                let receiver = try evaluate(arguments[0], variables: variables, depth: depth + 1)
                let values = try arguments.dropFirst(2).map { try evaluate($0, variables: variables, depth: depth + 1) }
                return try applyMember(member, receiver: receiver, arguments: values)
            }
            if name == "point" {
                guard arguments.count == 2 || arguments.count == 3 else { throw MathError.functionArity(name, expected: "two or three real coordinates", actual: arguments.count) }
                let values = try arguments.map { try evaluate($0, variables: variables, depth: depth + 1) }
                return try BuiltinFunctions.apply(name, values, options: engine.options)
            }
            if name == "if" {
                guard arguments.count == 2 || arguments.count == 3 else { throw MathError.functionArity(name, expected: "2 or 3", actual: arguments.count) }
                let condition = try evaluate(arguments[0], variables: variables, depth: depth + 1)
                if condition.listValue != nil {
                    return try evaluateListControl(.conditional(value: arguments[1], otherwise: arguments.count == 3 ? arguments[2] : nil), condition: condition, variables: variables, depth: depth, capture: capture)
                }
                if try truth(condition) { return try evaluate(arguments[1], variables: variables, depth: depth + 1, capture: capture) }
                guard arguments.count == 3 else { throw MathError.domain("Condition does not hold") }
                return try evaluate(arguments[2], variables: variables, depth: depth + 1, capture: capture)
            }
            if name == "for" || matrixBindings != nil {
                let arguments = matrixBindings ?? arguments
                guard arguments.count >= 3, arguments.count % 2 == 1 else { throw MathError.functionArity(name, expected: "expression, variable, list, ...", actual: arguments.count) }
                guard arguments.count <= 129 else { throw MathError.resourceLimit("A comprehension supports at most 64 bound variables") }
                var names: [String] = [], collections: [[MathValue]] = []
                var axes: [RadianSource?] = [], origins: [RadianSource?] = []
                for index in stride(from: 1, to: arguments.count, by: 2) {
                    guard case .symbol(let variable) = arguments[index] else { throw MathError.domain("A comprehension binder must be a variable name") }
                    let key = MathEngine.canonicalIdentifier(variable)
                    guard !names.contains(key) else { throw MathError.domain("A comprehension cannot bind the same variable twice") }
                    names.append(key)
                    let axis = RadianCapture()
                    collections.append(try evaluate(arguments[index + 1], variables: variables, depth: depth + 1, capture: axis).requireList())
                    axes.append(axis.source)
                }
                let matrix = try matrixBindings.map { _ in try MatrixComprehension(axes: collections) }
                if collections.contains(where: \.isEmpty) { return .list([]) }
                var count = 1
                for list in collections {
                    let product = count.multipliedReportingOverflow(by: list.count)
                    guard !product.overflow, product.partialValue <= 100_000 else { throw MathError.resourceLimit("A comprehension exceeds 100000 combinations") }
                    count = product.partialValue
                }
                var result: [MathValue] = []; result.reserveCapacity(count)
                func visit(_ index: Int, local: [String: MathValue]) throws {
                    if index == names.count {
                        let item = capture.map { _ in RadianCapture() }
                        result.append(try evaluate(arguments[0], variables: local, depth: depth + 1, capture: item))
                        if let item { origins.append(item.source) }
                        return
                    }
                    for (position, value) in collections[index].enumerated() {
                        localTurns[names[index]] = axes[index]?.element(position)
                        var nested = local; nested[names[index]] = value
                        try visit(index + 1, local: nested)
                    }
                }
                let savedTurns = localTurns
                for name in names { localTurns.removeValue(forKey: name) }
                defer { localTurns = savedTurns }
                try visit(0, local: variables)
                if let matrix {
                    let rows = try matrix.grouped(result).map(MathValue.list)
                    return .matrix(try MatrixBuiltins.matrix(.list(rows)))
                }
                capture?.source = .members(origins)
                return .list(result)
            }
            if ["sum", "product", "sequence"].contains(name), arguments.count == 4 || arguments.count == 5 {
                guard case .symbol(let variable) = arguments[1] else { throw MathError.domain("The second argument must name the sequence index") }
                let start = try BuiltinFunctions.integer(evaluate(arguments[2], variables: variables, depth: depth + 1))
                let end = try BuiltinFunctions.integer(evaluate(arguments[3], variables: variables, depth: depth + 1))
                let stride = arguments.count == 5 ? try BuiltinFunctions.integer(evaluate(arguments[4], variables: variables, depth: depth + 1)) : 1
                guard stride != 0 else { throw MathError.domain("Sequence step cannot be zero") }
                var index = start; var result: MathValue?; var values: [MathValue] = []
                var origins: [RadianSource?] = []
                var local = variables
                let savedTurns = localTurns
                localTurns.removeValue(forKey: variable)
                defer { localTurns = savedTurns }
                while stride > 0 ? index <= end : index >= end {
                    local[variable] = .integer(Int64(index))
                    let item = capture.map { _ in RadianCapture() }
                    let value = try evaluate(arguments[0], variables: local, depth: depth + 1, capture: item)
                    if name == "sequence" {
                        values.append(value)
                        if let item { origins.append(item.source) }
                    }
                    else if let previous = result { result = try arithmetic(name == "sum" ? "+" : "*", previous, value, matrixBackend: engine.matrixBackend) }
                    else { result = value }
                    let next = index.addingReportingOverflow(stride)
                    guard !next.overflow else { throw MathError.resourceLimit("Sequence index overflow") }
                    index = next.partialValue
                }
                if name == "sequence" { capture?.source = .members(origins) }
                return name == "sequence" ? .list(values) : (result ?? .integer(name == "product" ? 1 : 0))
            }
            if name == "with" {
                guard arguments.count >= 3, arguments.count % 2 == 1 else { throw MathError.functionArity(name, expected: "expression, variable, value, ...", actual: arguments.count) }
                var local = variables
                var overrides: [String: MathValue] = [:]
                var turns: [String: RadianSource] = [:]
                for index in stride(from: 1, to: arguments.count, by: 2) {
                    guard case .symbol(let variable) = arguments[index] else { throw MathError.domain("with requires variable names in odd argument positions") }
                    let key = MathEngine.canonicalIdentifier(variable)
                    let source = RadianCapture()
                    let value = try evaluate(arguments[index + 1], variables: variables, depth: depth + 1, capture: source)
                    local[key] = value; overrides[key] = value
                    turns[key] = source.source
                }
                let savedGlobals = globalBindings, savedGlobalTurns = globalTurns, savedLocalTurns = localTurns
                globalBindings.merge(overrides) { _, new in new }
                for key in overrides.keys { globalTurns[key] = turns[key]; localTurns[key] = turns[key] }
                defer { globalBindings = savedGlobals; globalTurns = savedGlobalTurns; localTurns = savedLocalTurns }
                return try evaluate(arguments[0], variables: local, depth: depth + 1, capture: capture)
            }
            if name == "derivative" {
                guard arguments.count == 2 || arguments.count == 3, case .symbol(let variable) = arguments[1] else { throw MathError.functionArity(name, expected: "expression, variable, [point]", actual: arguments.count) }
                var local = variables
                let savedTurns = localTurns
                defer { localTurns = savedTurns }
                if arguments.count == 3 {
                    let source = RadianCapture()
                    let value = try evaluate(arguments[2], variables: variables, depth: depth + 1, capture: source)
                    local[variable] = value
                    localTurns[variable] = source.source
                }
                let derived = try engine.derivative(arguments[0], variable: variable)
                return try evaluate(derived, variables: local, depth: depth + 1, capture: capture)
            }
            if name == "integral" {
                guard arguments.count == 4, case .symbol(let variable) = arguments[1] else { throw MathError.functionArity(name, expected: "expression, variable, lower, upper", actual: arguments.count) }
                let a = try evaluate(arguments[2], variables: variables, depth: depth + 1).requireReal()
                let b = try evaluate(arguments[3], variables: variables, depth: depth + 1).requireReal()
                let globals = globalBindings, key = MathEngine.canonicalIdentifier(variable)
                return try NumericalQuadrature.typed(lower: a, upper: b, tolerance: 1e-9, emptyShape: {
                    try self.emptyIntegralShape(arguments[0], variable: key, variables: variables)
                }) { x in
                    var local = variables; local[key] = .real(x)
                    let integrand = ExpressionEvaluator(engine: self.engine, globalBindings: globals, componentSelection: self.componentSelection)
                    integrand.globalTurns = self.globalTurns
                    integrand.localTurns = self.localTurns
                    integrand.localTurns.removeValue(forKey: key)
                    return try integrand.evaluate(arguments[0], variables: local, depth: depth + 1)
                }.resolvedValue()
            }
            let preserve = RadianForm.applies(name, engine: engine, builtinOnly: false)
                || engine.userFunctions[name] != nil || engine.primeReference(name) != nil
            let (values, origins) = try callArguments(arguments, variables: variables, depth: depth, preserving: preserve)
            return try applyCall(name, values: values, variables: variables, depth: depth, sources: origins, capture: capture)
        }
    }

    func consumeStep(depth: Int) throws {
        steps += 1
        if steps == 1 || steps & 255 == 0 { try Task.checkCancellation() }
        guard steps <= engine.options.maximumSteps else { throw MathError.resourceLimit("Evaluation exceeded \(engine.options.maximumSteps) steps") }
        guard depth <= engine.options.maximumRecursionDepth else { throw MathError.resourceLimit("Function recursion exceeded \(engine.options.maximumRecursionDepth) levels") }
    }

    func applyUnary(_ operation: String, value: MathValue) throws -> MathValue {
        switch operation {
        case "+": return value
        case "-": return try arithmetic("*", .integer(-1), value)
        case "not": return try broadcastArguments([value]) { .boolean(try !truth($0[0])) }
        case "%": return try arithmetic("/", value, .integer(100))
        case "!": return try BuiltinFunctions.apply("factorial", [value], options: engine.options)
        default: throw MathError.unsupported("Unary operator \(operation)")
        }
    }

    func applyMember(_ member: String, receiver: MathValue, arguments: [MathValue]) throws -> MathValue {
        if member.lowercased() == "random" { return try random(receiver: receiver, arguments: arguments) }
        if member.lowercased() == "shuffle" { return try shuffled(receiver: receiver, arguments: arguments) }
        if let value = try GeometryFunctions.member(member, receiver: receiver, arguments: arguments, options: engine.options) { return value }
        if let value = try SpatialFunctions.member(member, receiver: receiver, arguments: arguments, options: engine.options) { return value }
        if let value = try ColorFunctions.member(member, receiver: receiver, arguments: arguments) { return value }
        if let value = try RegressionExpressions.member(member, receiver: receiver, arguments: arguments) { return value }
        return try engine.statisticalMember(member, receiver: receiver, arguments: arguments)
    }

    /// The ordinary evaluator and selective list-component evaluator use this
    /// same dispatcher; a native override must never become a builtin guess.
    func applyCall(_ name: String, values: [MathValue], variables: [String: MathValue], depth: Int,
                   builtinOnly: Bool = false, sources: [RadianSource?] = [], capture: RadianCapture? = nil) throws -> MathValue {
        try Task.checkCancellation()
        if values.count == 1, sources.count == 1, let origin = sources[0],
           RadianForm.applies(name, engine: engine, builtinOnly: builtinOnly) {
            return try checked(origin.circular(name, value: values[0], engine: engine))
        }
        if builtinOnly, values.isEmpty {
            if engine.angleMode == .radians { capture?.source = .constant(name) }
            if name == "pi" { return .real(.pi) }
            if name == "tau" { return .real(2 * .pi) }
        }
        if builtinOnly || name == "point" {
            return try checked(BuiltinFunctions.apply(name, values, options: engine.options, matrixBackend: engine.matrixBackend, geometryBackend: engine.geometryBackend))
        }
        if let native = engine.nativeFunctions[name] {
            return try broadcastArguments(values, mode: engine.nativeBroadcasts[name] ?? .none, function: native)
        }
        if let function = engine.userFunctions[name] {
            guard values.count == function.parameters.count else { throw MathError.functionArity(name, expected: String(function.parameters.count), actual: values.count) }
            // Only the function's own parameters shadow document globals.
            // Caller parameters are not free variables of another function.
            var local = globalBindings
            var turns = globalTurns
            for i in values.indices {
                let parameter = function.parameters[i]
                local[parameter] = values[i]
                turns[parameter] = sources.indices.contains(i) ? sources[i] : nil
            }
            let savedTurns = localTurns
            localTurns = turns
            defer { localTurns = savedTurns }
            let savedSeed = randomFrameSeed, savedOrdinal = randomOrdinal
            randomFrameSeed = SimulationSeed.derive(engine.randomSeed, components: ["function", name] + (try values.map(SimulationSeed.key)))
            randomOrdinal = 0
            defer { randomFrameSeed = savedSeed; randomOrdinal = savedOrdinal }
            return try evaluate(function.expression, variables: local, depth: depth + 1, capture: capture)
        }
        if name.lowercased() == "random" { return try random(receiver: nil, arguments: values) }
        if name.lowercased() == "shuffle" {
            try BuiltinFunctions.arity(name, values, 1...2)
            return try shuffled(receiver: values[0], arguments: Array(values.dropFirst()))
        }
        if let result = try StatisticalConstructors.apply(name, values, engine: engine) { return result }
        if let reference = engine.primeReference(name) {
            guard values.count == 1 else { throw MathError.functionArity(name, expected: "one argument", actual: values.count) }
            let function = try engine.functionDerivative(reference.name, order: reference.order)
            return try broadcastArguments(values) { inputs in
                var local = globalBindings; local[function.parameter] = inputs[0]
                let savedTurns = localTurns
                var turns = globalTurns
                turns[function.parameter] = values[0].listValue == nil && sources.count == 1 ? sources[0] : nil
                localTurns = turns
                defer { localTurns = savedTurns }
                return try evaluate(function.expression, variables: local, depth: depth + 1, capture: capture)
            }
        }
        return try checked(BuiltinFunctions.apply(name, values, options: engine.options, matrixBackend: engine.matrixBackend, geometryBackend: engine.geometryBackend))
    }
}

func truth(_ value: MathValue) throws -> Bool {
    guard case .boolean(let truth) = value else { throw MathError.domain("A comparison or Boolean condition is required") }
    return truth
}

func checked(_ value: MathValue) throws -> MathValue {
    switch value {
    case .real(let value): guard value.isFinite else { throw MathError.domain("Result is undefined or exceeds binary64 range") }
    case .complex(let value): guard value.isFinite else { throw MathError.domain("Complex result is undefined or exceeds binary64 range") }
    case .exact(let value): guard value.numerator.decimalDigitCount <= 100_000, value.denominator.decimalDigitCount <= 100_000 else { throw MathError.resourceLimit("Exact result exceeds 100000 digits") }
    case .list(let values): guard values.count <= 100_000 else { throw MathError.resourceLimit("List exceeds 100000 entries") }; for value in values { _ = try checked(value) }
    case .matrix, .point, .spatial, .geometry, .color, .regression, .regressionParameter, .distribution, .inferenceTest, .confidenceInterval: break // Validated immutable value types.
    case .boolean: break
    }
    return value
}

/// Compare an exact scalar with the actual value of a finite real operand,
/// including a complex value whose imaginary part is zero. Other pairs keep
/// their existing complex, Boolean and typed-value comparison rules.
private func exactRealComparisonOperands(_ a: MathValue, _ b: MathValue) throws -> (Rational, Rational)? {
    switch (a, b) {
    case (.exact, .exact): break
    case (.exact, _): guard b.isRealScalar else { return nil }
    case (_, .exact): guard a.isRealScalar else { return nil }
    default: return nil
    }
    let values = try ListStatistics.exactValues([a, b])
    return (values[0], values[1])
}

func arithmetic(_ operation: String, _ a: MathValue, _ b: MathValue, matrixBackend: MatrixBackend? = nil) throws -> MathValue {
    if case .list(let left) = a {
        if case .list(let right) = b {
            guard left.count == right.count else { throw MathError.dimensionMismatch("List lengths must match") }
            return .list(try zip(left, right).map { try arithmetic(operation, $0, $1, matrixBackend: matrixBackend) })
        }
        return .list(try left.map { try arithmetic(operation, $0, b, matrixBackend: matrixBackend) })
    }
    if case .list(let right) = b { return .list(try right.map { try arithmetic(operation, a, $0, matrixBackend: matrixBackend) }) }
    if let result = try geometryArithmetic(operation, a, b, matrixBackend: matrixBackend) { return result }
    if let result = try spatialArithmetic(operation, a, b) { return result }
    if a.pointValue != nil || b.pointValue != nil { return try pointArithmetic(operation, a, b) }
    if a.matrixValue != nil || b.matrixValue != nil { return try matrixArithmetic(operation, a, b, backend: matrixBackend) }
    if ["=", "!=", "<", ">", "<=", ">="].contains(operation) {
        if let (left, right) = try exactRealComparisonOperands(a, b) {
            switch operation {
            case "=": return .boolean(left == right)
            case "!=": return .boolean(left != right)
            case "<": return .boolean(left < right)
            case ">": return .boolean(left > right)
            case "<=": return .boolean(left <= right)
            default: return .boolean(left >= right)
            }
        }
        if operation == "=" || operation == "!=" {
            let left = try a.projectedComplex(), right = try b.projectedComplex()
            if a.binary64Underflows(projected: left?.real) || b.binary64Underflows(projected: right?.real) { return .boolean(operation == "!=") }
            let equal: Bool
            if let left, let right { equal = left == right } else { equal = a == b }
            return .boolean(operation == "=" ? equal : !equal)
        }
        let left = try a.requireReal(), right = try b.requireReal()
        switch operation { case "<": return .boolean(left < right); case ">": return .boolean(left > right); case "<=": return .boolean(left <= right); default: return .boolean(left >= right) }
    }
    if case .exact(let left) = a, case .exact(let right) = b {
        switch operation {
        case "+": return try checked(.exact(left + right))
        case "-": return try checked(.exact(left - right))
        case "*": return try checked(.exact(left * right))
        case "/": return try checked(.exact(left.divided(by: right)))
        case "^" where right.isInteger:
            guard let integer = right.numerator.int64Value, integer >= -100_000, integer <= 100_000 else { throw MathError.resourceLimit("Exact exponent must be in -100000...100000") }
            guard !(left.isZero && integer == 0) else { throw MathError.domain("0^0 is undefined") }
            return try checked(.exact(left.power(Int(integer))))
        default: break
        }
    }
    let projectedLeft = try a.projectedComplex(), projectedRight = try b.projectedComplex()
    if a.binary64Underflows(projected: projectedLeft?.real) || b.binary64Underflows(projected: projectedRight?.real) { throw MathError.resourceLimit("A nonzero exact operand is below binary64 range; use high-precision arithmetic") }
    if operation == "^", let left = projectedLeft, left.real < 0, left.imaginary == 0,
       case .exact(let exponent) = b, !exponent.isInteger,
       let right = projectedRight, right.real.isFinite, right.imaginary == 0, right.real.rounded() == right.real {
        throw MathError.resourceLimit("A noninteger exact exponent becomes an integer in binary64; preserving the principal complex branch requires greater precision")
    }
    let leftIsComplex: Bool, rightIsComplex: Bool
    if case .complex = a { leftIsComplex = true } else { leftIsComplex = false }
    if case .complex = b { rightIsComplex = true } else { rightIsComplex = false }
    let hasExplicitComplex = leftIsComplex || rightIsComplex
    if !hasExplicitComplex, let left = projectedLeft?.real, let right = projectedRight?.real, operation != "^" || left >= 0 || right.rounded() == right {
        let result: Double
        switch operation {
        case "+": result = left + right
        case "-": result = left - right
        case "*": result = left * right
        case "/": guard right != 0 else { throw MathError.divisionByZero }; result = left / right
        case "^": guard !(left == 0 && right <= 0) else { throw MathError.domain("Zero to a nonpositive power is undefined") }; result = pow(left, right)
        default: throw MathError.unsupported("Unknown operation: \(operation)")
        }
        return try checked(.real(result))
    }
    guard let left = projectedLeft, let right = projectedRight else { throw MathError.domain("Arithmetic requires numeric values") }
    let result: ComplexNumber
    switch operation {
    case "+":
        result = ComplexNumber(real: left.real + right.real,
            imaginary: !leftIsComplex ? right.imaginary : (!rightIsComplex ? left.imaginary : left.imaginary + right.imaginary))
    case "-":
        result = ComplexNumber(real: left.real - right.real,
            imaginary: !leftIsComplex ? -right.imaginary : (!rightIsComplex ? left.imaginary : left.imaginary - right.imaginary))
    case "*":
        if !rightIsComplex { result = try NativeComplexArithmetic.scale(left, by: right.real) }
        else if !leftIsComplex { result = try NativeComplexArithmetic.scale(right, by: left.real) }
        else { result = try left.multiplied(by: right) }
    case "/":
        if !rightIsComplex {
            result = try NativeComplexArithmetic.scale(left, by: right.real, divide: true)
        } else if !leftIsComplex {
            result = try NativeComplexArithmetic.scalarDivided(left.real, by: right)
        } else { result = try left.divided(by: right) }
    case "^": result = try left.power(right)
    default: throw MathError.unsupported("Unknown operation: \(operation)")
    }
    return try checked(hasExplicitComplex || result.imaginary != 0 ? .complex(result) : .real(result.real))
}
