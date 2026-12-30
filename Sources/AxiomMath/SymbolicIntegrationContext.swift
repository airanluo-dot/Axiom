import Foundation

extension MathEngine {
    /// Expand actual user definitions before matching integration rules. A
    /// function body gets its own formal parameters and the document globals;
    /// caller parameters and sum/integral indices must not capture its free
    /// variables. Explicit `with` bindings also change the lexical globals,
    /// matching ExpressionEvaluator's documented behavior.
    func integrationSource(_ source: MathExpression, variable: String) throws -> MathExpression {
        var used = source.allSymbolNames.union(functionNames).union(Self.canonicalBindings(constants).keys)
        used.insert(variable)
        for function in userFunctions.values { used.formUnion(function.parameters); used.formUnion(function.expression.allSymbolNames) }
        var freshIndex = 0, visits = 0, active = Set<String>()
        func fresh() -> String {
            while true {
                freshIndex += 1
                let name = "_axiom_integral_\(freshIndex)"
                if used.insert(name).inserted { return name }
            }
        }
        func expand(_ expression: MathExpression, locals: [String: MathExpression], globals: [String: MathExpression], depth: Int) throws -> MathExpression {
            try Task.checkCancellation()
            visits += 1
            guard depth <= 128, visits <= 20_000 else { throw MathError.resourceLimit("Symbolic integration function expansion exceeded its expression/dependency budget") }
            switch expression {
            case .number, .real: return expression
            case .symbol(let name):
                let key = Self.canonicalIdentifier(name)
                return locals[key] ?? globals[key] ?? .symbol(key)
            case .unary(let operation, let child): return .unary(operation, try expand(child, locals: locals, globals: globals, depth: depth + 1))
            case .binary(let operation, let left, let right):
                let a = try expand(left, locals: locals, globals: globals, depth: depth + 1)
                let b = try expand(right, locals: locals, globals: globals, depth: depth + 1)
                return .binary(operation, a, b)
            case .list(let items): return .list(try items.map { try expand($0, locals: locals, globals: globals, depth: depth + 1) })
            case .piecewise(let branches, let otherwise):
                let pieces = try branches.map { branch in
                    (condition: try expand(branch.condition, locals: locals, globals: globals, depth: depth + 1),
                     value: try expand(branch.value, locals: locals, globals: globals, depth: depth + 1))
                }
                let fallback = try otherwise.map { try expand($0, locals: locals, globals: globals, depth: depth + 1) }
                return .piecewise(pieces, otherwise: fallback)
            case .call(let rawName, let arguments):
                let name = Self.canonicalIdentifier(rawName)
                if name == "builtin" {
                    guard let first = arguments.first, case .symbol(let rawFunction) = first else { throw MathError.domain("builtin requires a function name") }
                    let function = Self.canonicalIdentifier(rawFunction)
                    let values = try arguments.dropFirst().map { try expand($0, locals: locals, globals: globals, depth: depth + 1) }
                    if values.isEmpty, ["pi", "tau", "e", "i"].contains(function) { return .call("builtin", [.symbol(function)]) }
                    guard Self.builtinFunctionNames.contains(function) || Self.builtinFunctionNames.contains(function.lowercased()) || function.lowercased().hasPrefix("log_") else { throw MathError.unknownFunction(function) }
                    // These AST operators cannot be invoked through the
                    // scalar builtin dispatcher used by actual evaluation.
                    guard !Self.integrationSpecialCall(function, count: values.count), !["random", "shuffle"].contains(function.lowercased()) else { throw MathError.unsupported("This builtin-qualified operation has no verified scalar integration rule") }
                    let standard = function.lowercased()
                    return .call(Self.integrationSpecialCall(standard, count: values.count) ? function : standard, values)
                }
                if name == "onDomain" {
                    guard arguments.count == 2 else { throw MathError.functionArity(name, expected: "source, value", actual: arguments.count) }
                    _ = try expand(arguments[0], locals: locals, globals: globals, depth: depth + 1)
                    return try expand(arguments[1], locals: locals, globals: globals, depth: depth + 1)
                }
                if name == "with" {
                    guard arguments.count >= 3, arguments.count % 2 == 1 else { throw MathError.functionArity(name, expected: "expression, variable, value, ...", actual: arguments.count) }
                    var overrides: [String: MathExpression] = [:]
                    for index in stride(from: 1, to: arguments.count, by: 2) {
                        guard case .symbol(let rawVariable) = arguments[index] else { throw MathError.domain("with requires variable identifiers") }
                        overrides[Self.canonicalIdentifier(rawVariable)] = try expand(arguments[index + 1], locals: locals, globals: globals, depth: depth + 1)
                    }
                    var bodyLocals = locals, bodyGlobals = globals
                    bodyLocals.merge(overrides) { _, replacement in replacement }
                    bodyGlobals.merge(overrides) { _, replacement in replacement }
                    return try expand(arguments[0], locals: bodyLocals, globals: bodyGlobals, depth: depth + 1)
                }
                if (["sum", "product", "sequence"].contains(name) && (arguments.count == 4 || arguments.count == 5)) || (name == "integral" && arguments.count == 4) {
                    guard case .symbol(let rawVariable) = arguments[1] else { throw MathError.domain("The bound index must be an identifier") }
                    let index = fresh()
                    var bodyLocals = locals
                    bodyLocals[Self.canonicalIdentifier(rawVariable)] = .symbol(index)
                    let body = try expand(arguments[0], locals: bodyLocals, globals: globals, depth: depth + 1)
                    let bounds = try arguments.dropFirst(2).map { try expand($0, locals: locals, globals: globals, depth: depth + 1) }
                    return .call(name, [body, .symbol(index)] + bounds)
                }
                if name == "for" {
                    guard arguments.count >= 3, arguments.count % 2 == 1 else { throw MathError.functionArity(name, expected: "expression, variable, list, ...", actual: arguments.count) }
                    var bodyLocals = locals, bindings: [MathExpression] = []
                    for index in stride(from: 1, to: arguments.count, by: 2) {
                        guard case .symbol(let rawVariable) = arguments[index] else { throw MathError.domain("A comprehension binder must be an identifier") }
                        let bound = fresh()
                        bodyLocals[Self.canonicalIdentifier(rawVariable)] = .symbol(bound)
                        bindings.append(.symbol(bound))
                        bindings.append(try expand(arguments[index + 1], locals: locals, globals: globals, depth: depth + 1))
                    }
                    return .call(name, [try expand(arguments[0], locals: bodyLocals, globals: globals, depth: depth + 1)] + bindings)
                }
                if name == "derivative" {
                    throw MathError.unsupported("Expand a derivative explicitly before symbolic integration; substituting its variable as a function argument would change its meaning")
                }
                if name == "member" {
                    throw MathError.unsupported("Symbolic integration has no verified rule for a structured member operation")
                }
                let values = try arguments.map { try expand($0, locals: locals, globals: globals, depth: depth + 1) }
                // if/point are intercepted before the registered-function
                // tables by the actual evaluator, so overrides cannot replace
                // their reserved AST semantics here either.
                if name == "if" || name == "point" { return .call(name, values) }
                guard nativeFunctions[name] == nil else {
                    throw MathError.unsupported("Native function \(name) has no verified symbolic definition; a same-named builtin integration rule cannot replace it")
                }
                if let function = userFunctions[name] {
                    guard values.count == function.parameters.count else { throw MathError.functionArity(name, expected: String(function.parameters.count), actual: values.count) }
                    guard !active.contains(name) else { throw MathError.unsupported("Recursive function \(name) has no verified finite symbolic expansion for integration") }
                    active.insert(name); defer { active.remove(name) }
                    let parameters = Dictionary(uniqueKeysWithValues: zip(function.parameters, values))
                    return try expand(function.expression, locals: parameters, globals: globals, depth: depth + 1)
                }
                if let reference = primeReference(name) {
                    guard values.count == 1 else { throw MathError.functionArity(name, expected: "one argument", actual: values.count) }
                    let function = try functionDerivative(reference.name, order: reference.order)
                    return try expand(function.expression, locals: [function.parameter: values[0]], globals: globals, depth: depth + 1)
                }
                if name.lowercased() == "random" || name.lowercased() == "shuffle" {
                    throw MathError.unsupported("A sampling operation is not a verified deterministic symbolic integrand; store the sampled value before integrating it")
                }
                guard Self.builtinFunctionNames.contains(name) || Self.builtinFunctionNames.contains(name.lowercased()) || name.lowercased().hasPrefix("log_") else { throw MathError.unknownFunction(name) }
                let standard = name.lowercased()
                return .call(Self.integrationSpecialCall(standard, count: values.count) ? name : standard, values)
            }
        }
        return try expand(source, locals: [:], globals: [:], depth: 0)
    }

    /// Protect all standard function calls produced by a verified rule, even
    /// when the source only shadows an auxiliary primitive (cos/ln/atan/etc.).
    /// Qualifying after rule matching keeps existing algebraic kernels simple.
    func qualifyIntegrationBuiltins(_ expression: MathExpression) -> MathExpression {
        switch expression {
        case .number, .real, .symbol: return expression
        case .unary(let op, let value): return .unary(op, qualifyIntegrationBuiltins(value))
        case .binary(let op, let a, let b): return .binary(op, qualifyIntegrationBuiltins(a), qualifyIntegrationBuiltins(b))
        case .list(let values): return .list(values.map(qualifyIntegrationBuiltins))
        case .piecewise(let branches, let otherwise):
            return .piecewise(branches.map { (qualifyIntegrationBuiltins($0.condition), qualifyIntegrationBuiltins($0.value)) }, otherwise: otherwise.map(qualifyIntegrationBuiltins))
        case .call(let name, let arguments):
            if name == "builtin", let first = arguments.first {
                return .call(name, [first] + arguments.dropFirst().map(qualifyIntegrationBuiltins))
            }
            let values = arguments.map(qualifyIntegrationBuiltins)
            if Self.integrationSpecialCall(name, count: arguments.count) { return .call(name, values) }
            return .call("builtin", [.symbol(name)] + values)
        }
    }

    private static func integrationSpecialCall(_ name: String, count: Int) -> Bool {
        if ["onDomain", "with", "for", "if", "derivative", "integral", "member", "point"].contains(name) { return true }
        return ["sum", "product", "sequence"].contains(name) && (count == 4 || count == 5)
    }
}
