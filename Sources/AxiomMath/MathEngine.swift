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
    func evaluate(_ expression: MathExpression, variables: [String: MathValue], depth: Int) throws -> MathValue {
        try evaluated(expression, variables: variables, depth: depth).value
    }

    /// Values and their temporary mathematical source travel together through
    /// the actual execution. A sibling evaluation cannot overwrite this pair.
    func evaluated(_ expression: MathExpression, variables: [String: MathValue], depth: Int) throws -> EvaluatedMathValue {
        try consumeStep(depth: depth)
        switch expression {
        case .number(let value): return .init(.exact(value))
        case .real(let value): return .init(try checked(.real(value)))
        case .symbol(let originalName):
            let name = MathEngine.canonicalIdentifier(originalName)
            if let value = variables[name] { return .init(try checked(value), source: localTurns[name]) }
            switch name {
            case "pi": return .init(.real(.pi), source: .constant(name))
            case "tau": return .init(.real(2 * .pi), source: .constant(name))
            case "e": return .init(.real(exp(1)))
            case "i": return .init(.complex(ComplexNumber(real: 0, imaginary: 1)))
            case "true": return .init(.boolean(true))
            case "false": return .init(.boolean(false))
            default: throw MathError.undefinedSymbol(name)
            }
        case .list(let values):
            return .list(try values.map { try evaluated($0, variables: variables, depth: depth + 1) })
        case .piecewise(let branches, let otherwise):
            for (index, branch) in branches.enumerated() {
                let condition = try evaluate(branch.condition, variables: variables, depth: depth + 1)
                if condition.listValue != nil {
                    let remaining = Array(branches.dropFirst(index + 1))
                    let fallback: MathExpression? = remaining.isEmpty ? otherwise : .piecewise(remaining, otherwise: otherwise)
                    return try evaluatedListControl(.conditional(value: branch.value, otherwise: fallback), condition: condition, variables: variables, depth: depth)
                }
                if try truth(condition) { return try evaluated(branch.value, variables: variables, depth: depth + 1) }
            }
            if let otherwise { return try evaluated(otherwise, variables: variables, depth: depth + 1) }
            throw MathError.domain("No piecewise branch applies at this point")
        case .unary(let operation, let child):
            let input = try evaluated(child, variables: variables, depth: depth + 1)
            let value = try applyUnary(operation, value: input.value)
            return try .init(value, source: input.source?.unary(operation))
        case .binary(let operation, let left, let right):
            if operation == "~" {
                guard variables == globalBindings else { throw MathError.unsupported("A regression relation requires a standalone global scope; publish its coefficients before using them inside a function or comprehension") }
                return .init(.regression(try engine.regression(expression, bindings: variables)))
            }
            let a = try evaluated(left, variables: variables, depth: depth + 1)
            if operation == "^", case .symbol("T") = right, let matrix = a.value.matrixValue {
                return .init(.matrix(try matrix.transposed()))
            }
            if (operation == "and" || operation == "or"), a.value.listValue != nil {
                return try evaluatedListControl(.logical(operation, right: right), condition: a.value, variables: variables, depth: depth)
            }
            if operation == "and", try !truth(a.value) { return .init(.boolean(false)) }
            if operation == "or", try truth(a.value) { return .init(.boolean(true)) }
            let b = try evaluated(right, variables: variables, depth: depth + 1)
            if operation == "and" || operation == "or" {
                return .init(try broadcastArguments([b.value]) { .boolean(try truth($0[0])) })
            }
            let value = try arithmetic(operation, a.value, b.value, matrixBackend: engine.matrixBackend)
            return try .init(value, source: RadianSource.combining(operation, left: a.value, right: b.value,
                                                                  leftSource: a.source, rightSource: b.source))
        case .call(let originalName, let arguments):
            let name = MathEngine.canonicalIdentifier(originalName)
            let matrixBindings = try MatrixComprehension.bindings(name, arguments)
            if name == "builtin", matrixBindings == nil {
                guard let first = arguments.first, case .symbol(let rawFunction) = first else { throw MathError.domain("builtin requires the name of a standard mathematical function followed by its arguments") }
                let function = MathEngine.canonicalIdentifier(rawFunction)
                let inputs = try arguments.dropFirst().map { try evaluated($0, variables: variables, depth: depth + 1) }
                let values = inputs.map(\.value)
                if values.isEmpty {
                    switch function {
                    case "pi": return .init(.real(.pi), source: .constant(function))
                    case "tau": return .init(.real(2 * .pi), source: .constant(function))
                    case "e": return .init(.real(exp(1)))
                    case "i": return .init(.complex(ComplexNumber(real: 0, imaginary: 1)))
                    default: break
                    }
                }
                if values.count == 1, let angle = try circularSource(function, expression: arguments[1],
                        argument: values[0], variables: variables, builtinOnly: true, evaluated: inputs[0].source) {
                    return .init(angle)
                }
                return .init(try checked(BuiltinFunctions.apply(function, values, options: engine.options, matrixBackend: engine.matrixBackend, geometryBackend: engine.geometryBackend)))
            }
            if name == "onDomain" {
                guard arguments.count == 2 else { throw MathError.functionArity(name, expected: "source, value", actual: arguments.count) }
                _ = try evaluate(arguments[0], variables: variables, depth: depth + 1)
                return try evaluated(arguments[1], variables: variables, depth: depth + 1)
            }
            if name == "member" {
                guard arguments.count >= 2, case .symbol(let member) = arguments[1] else { throw MathError.domain("A member call requires a receiver and a property name") }
                let receiver = try evaluate(arguments[0], variables: variables, depth: depth + 1)
                let values = try arguments.dropFirst(2).map { try evaluate($0, variables: variables, depth: depth + 1) }
                return .init(try applyMember(member, receiver: receiver, arguments: values))
            }
            if name == "point" {
                guard arguments.count == 2 || arguments.count == 3 else { throw MathError.functionArity(name, expected: "two or three real coordinates", actual: arguments.count) }
                let values = try arguments.map { try evaluate($0, variables: variables, depth: depth + 1) }
                return .init(try BuiltinFunctions.apply(name, values, options: engine.options))
            }
            if name == "if" {
                guard arguments.count == 2 || arguments.count == 3 else { throw MathError.functionArity(name, expected: "2 or 3", actual: arguments.count) }
                let condition = try evaluate(arguments[0], variables: variables, depth: depth + 1)
                if condition.listValue != nil {
                    return try evaluatedListControl(.conditional(value: arguments[1], otherwise: arguments.count == 3 ? arguments[2] : nil), condition: condition, variables: variables, depth: depth)
                }
                if try truth(condition) { return try evaluated(arguments[1], variables: variables, depth: depth + 1) }
                guard arguments.count == 3 else { throw MathError.domain("Condition does not hold") }
                return try evaluated(arguments[2], variables: variables, depth: depth + 1)
            }
            if name == "for" || matrixBindings != nil {
                let arguments = matrixBindings ?? arguments
                guard arguments.count >= 3, arguments.count % 2 == 1 else { throw MathError.functionArity(name, expected: "expression, variable, list, ...", actual: arguments.count) }
                guard arguments.count <= 129 else { throw MathError.resourceLimit("A comprehension supports at most 64 bound variables") }
                var names: [String] = [], collections: [[MathValue]] = [], collectionSources: [RadianSource?] = []
                for index in stride(from: 1, to: arguments.count, by: 2) {
                    guard case .symbol(let variable) = arguments[index] else { throw MathError.domain("A comprehension binder must be a variable name") }
                    let key = MathEngine.canonicalIdentifier(variable)
                    guard !names.contains(key) else { throw MathError.domain("A comprehension cannot bind the same variable twice") }
                    names.append(key)
                    let input = try evaluated(arguments[index + 1], variables: variables, depth: depth + 1)
                    collections.append(try input.value.requireList())
                    collectionSources.append(input.source)
                }
                let matrix = try matrixBindings.map { _ in try MatrixComprehension(axes: collections) }
                if collections.contains(where: \.isEmpty) { return .init(.list([])) }
                var count = 1
                for list in collections {
                    let product = count.multipliedReportingOverflow(by: list.count)
                    guard !product.overflow, product.partialValue <= 100_000 else { throw MathError.resourceLimit("A comprehension exceeds 100000 combinations") }
                    count = product.partialValue
                }
                var result: [EvaluatedMathValue] = []; result.reserveCapacity(count)
                func visit(_ index: Int, local: [String: MathValue]) throws {
                    if index == names.count { result.append(try evaluated(arguments[0], variables: local, depth: depth + 1)); return }
                    for (position, value) in collections[index].enumerated() {
                        var nested = local; nested[names[index]] = value
                        localTurns[names[index]] = collectionSources[index]?.element(position)
                        try visit(index + 1, local: nested)
                    }
                }
                let savedTurns = localTurns
                for name in names { localTurns.removeValue(forKey: name) }
                defer { localTurns = savedTurns }
                try visit(0, local: variables)
                if let matrix {
                    let rows = try matrix.grouped(result.map(\.value)).map(MathValue.list)
                    return .init(.matrix(try MatrixBuiltins.matrix(.list(rows))))
                }
                return .list(result)
            }
            if ["sum", "product", "sequence"].contains(name), arguments.count == 4 || arguments.count == 5 {
                guard case .symbol(let variable) = arguments[1] else { throw MathError.domain("The second argument must name the sequence index") }
                let start = try BuiltinFunctions.integer(evaluate(arguments[2], variables: variables, depth: depth + 1))
                let end = try BuiltinFunctions.integer(evaluate(arguments[3], variables: variables, depth: depth + 1))
                let stride = arguments.count == 5 ? try BuiltinFunctions.integer(evaluate(arguments[4], variables: variables, depth: depth + 1)) : 1
                guard stride != 0 else { throw MathError.domain("Sequence step cannot be zero") }
                var index = start; var result: EvaluatedMathValue?; var values: [EvaluatedMathValue] = []
                var local = variables
                let savedTurns = localTurns
                localTurns.removeValue(forKey: variable)
                defer { localTurns = savedTurns }
                while stride > 0 ? index <= end : index >= end {
                    local[variable] = .integer(Int64(index))
                    let input = try evaluated(arguments[0], variables: local, depth: depth + 1)
                    if name == "sequence" { values.append(input) }
                    else if let previous = result {
                        let operation = name == "sum" ? "+" : "*"
                        let value = try arithmetic(operation, previous.value, input.value, matrixBackend: engine.matrixBackend)
                        result = try .init(value, source: RadianSource.combining(operation, left: previous.value, right: input.value,
                                                                               leftSource: previous.source, rightSource: input.source))
                    } else { result = input }
                    let next = index.addingReportingOverflow(stride)
                    guard !next.overflow else { throw MathError.resourceLimit("Sequence index overflow") }
                    index = next.partialValue
                }
                return name == "sequence" ? .list(values) : (result ?? .init(.integer(name == "product" ? 1 : 0)))
            }
            if name == "with" {
                guard arguments.count >= 3, arguments.count % 2 == 1 else { throw MathError.functionArity(name, expected: "expression, variable, value, ...", actual: arguments.count) }
                var local = variables
                var overrides: [String: MathValue] = [:]
                var turns: [String: RadianSource] = [:]
                for index in stride(from: 1, to: arguments.count, by: 2) {
                    guard case .symbol(let variable) = arguments[index] else { throw MathError.domain("with requires variable names in odd argument positions") }
                    let key = MathEngine.canonicalIdentifier(variable)
                    let input = try evaluated(arguments[index + 1], variables: variables, depth: depth + 1)
                    local[key] = input.value; overrides[key] = input.value
                    turns[key] = try turnForBinding(arguments[index + 1], value: input.value, variables: variables, evaluated: input.source)
                }
                let savedGlobals = globalBindings, savedGlobalTurns = globalTurns, savedLocalTurns = localTurns
                globalBindings.merge(overrides) { _, new in new }
                for key in overrides.keys { globalTurns[key] = turns[key]; localTurns[key] = turns[key] }
                defer { globalBindings = savedGlobals; globalTurns = savedGlobalTurns; localTurns = savedLocalTurns }
                return try evaluated(arguments[0], variables: local, depth: depth + 1)
            }
            if name == "derivative" {
                guard arguments.count == 2 || arguments.count == 3, case .symbol(let variable) = arguments[1] else { throw MathError.functionArity(name, expected: "expression, variable, [point]", actual: arguments.count) }
                var local = variables
                let savedTurns = localTurns
                defer { localTurns = savedTurns }
                if arguments.count == 3 {
                    let input = try evaluated(arguments[2], variables: variables, depth: depth + 1)
                    local[variable] = input.value
                    localTurns[variable] = try turnForBinding(arguments[2], value: input.value, variables: variables, evaluated: input.source)
                }
                let derived = try engine.derivative(arguments[0], variable: variable)
                return try evaluated(derived, variables: local, depth: depth + 1)
            }
            if name == "integral" {
                guard arguments.count == 4, case .symbol(let variable) = arguments[1] else { throw MathError.functionArity(name, expected: "expression, variable, lower, upper", actual: arguments.count) }
                let a = try evaluate(arguments[2], variables: variables, depth: depth + 1).requireReal()
                let b = try evaluate(arguments[3], variables: variables, depth: depth + 1).requireReal()
                let globals = globalBindings, key = MathEngine.canonicalIdentifier(variable)
                let value = try NumericalQuadrature.typed(lower: a, upper: b, tolerance: 1e-9, emptyShape: {
                    try self.emptyIntegralShape(arguments[0], variable: key, variables: variables)
                }) { x in
                    var local = variables; local[key] = .real(x)
                    let integrand = ExpressionEvaluator(engine: self.engine, globalBindings: globals, componentSelection: self.componentSelection)
                    integrand.globalTurns = self.globalTurns
                    integrand.localTurns = self.localTurns
                    integrand.localTurns.removeValue(forKey: key)
                    return try integrand.evaluate(arguments[0], variables: local, depth: depth + 1)
                }.resolvedValue()
                return .init(value)
            }
            let inputs = try arguments.map { try evaluated($0, variables: variables, depth: depth + 1) }
            let values = inputs.map(\.value)
            if values.count == 1, let angle = try circularSource(name, expression: arguments[0],
                    argument: values[0], variables: variables, evaluated: inputs[0].source) { return .init(angle) }
            return try applyCallValue(name, values: values, variables: variables, depth: depth,
                                      sources: arguments, evaluatedSources: inputs.map(\.source))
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
                   builtinOnly: Bool = false, sources: [MathExpression]? = nil) throws -> MathValue {
        try applyCallValue(name, values: values, variables: variables, depth: depth,
                           builtinOnly: builtinOnly, sources: sources).value
    }

    func applyCallValue(_ name: String, values: [MathValue], variables: [String: MathValue], depth: Int,
                        builtinOnly: Bool = false, sources: [MathExpression]? = nil,
                        evaluatedSources: [RadianSource?]? = nil) throws -> EvaluatedMathValue {
        try Task.checkCancellation()
        if builtinOnly, values.isEmpty {
            if name == "pi" { return .init(.real(.pi), source: .constant(name)) }
            if name == "tau" { return .init(.real(2 * .pi), source: .constant(name)) }
        }
        if builtinOnly || name == "point" {
            return .init(try checked(BuiltinFunctions.apply(name, values, options: engine.options, matrixBackend: engine.matrixBackend, geometryBackend: engine.geometryBackend)))
        }
        if let native = engine.nativeFunctions[name] {
            return .init(try broadcastArguments(values, mode: engine.nativeBroadcasts[name] ?? .none, function: native))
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
                if let sources {
                    turns[parameter] = try turnForBinding(sources[i], value: values[i], variables: variables,
                                                          evaluated: evaluatedSources?[i])
                } else { turns[parameter] = evaluatedSources?[i] }
            }
            let savedTurns = localTurns
            localTurns = turns
            defer { localTurns = savedTurns }
            let savedSeed = randomFrameSeed, savedOrdinal = randomOrdinal
            randomFrameSeed = SimulationSeed.derive(engine.randomSeed, components: ["function", name] + (try values.map(SimulationSeed.key)))
            randomOrdinal = 0
            defer { randomFrameSeed = savedSeed; randomOrdinal = savedOrdinal }
            return try evaluated(function.expression, variables: local, depth: depth + 1)
        }
        if name.lowercased() == "random" { return .init(try random(receiver: nil, arguments: values)) }
        if name.lowercased() == "shuffle" {
            try BuiltinFunctions.arity(name, values, 1...2)
            return .init(try shuffled(receiver: values[0], arguments: Array(values.dropFirst())))
        }
        if let result = try StatisticalConstructors.apply(name, values, engine: engine) { return .init(result) }
        if let reference = engine.primeReference(name) {
            guard values.count == 1 else { throw MathError.functionArity(name, expected: "one argument", actual: values.count) }
            let function = try engine.functionDerivative(reference.name, order: reference.order)
            func apply(_ input: MathValue, source: RadianSource?) throws -> EvaluatedMathValue {
                try Task.checkCancellation()
                if case .list(let items) = input {
                    let output = EvaluatedMathValue.list(try items.enumerated().map { try apply($1, source: source?.element($0)) })
                    return .init(try checked(output.value), source: output.source)
                }
                var local = globalBindings; local[function.parameter] = input
                let savedTurns = localTurns
                var turns = globalTurns
                if let argument = sources?.first {
                    turns[function.parameter] = try turnForBinding(argument, value: input, variables: variables, evaluated: source)
                } else { turns[function.parameter] = source }
                localTurns = turns
                defer { localTurns = savedTurns }
                return try evaluated(function.expression, variables: local, depth: depth + 1)
            }
            return try apply(values[0], source: evaluatedSources?.first ?? nil)
        }
        return .init(try checked(BuiltinFunctions.apply(name, values, options: engine.options, matrixBackend: engine.matrixBackend, geometryBackend: engine.geometryBackend)))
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
