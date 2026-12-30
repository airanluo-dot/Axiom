import Foundation

/// A symbolic derivative of one formal function input. The fresh parameter
/// keeps document globals distinct from the function's argument. `expression`
/// retains the domains of the source and all preceding derivative orders.
public struct FunctionDerivative: Codable, Sendable, Equatable {
    public let functionName: String
    public let parameter: String
    public let order: Int
    public let source: MathExpression
    public let expression: MathExpression
}

extension MathEngine {
    /// Builds an actual symbolic derivative, without numerical differencing.
    /// Prime notation is unambiguous only for a one-argument function; use an
    /// explicit differentiation variable for a multivariable partial derivative.
    public func functionDerivative(_ rawName: String, order: Int = 1) throws -> FunctionDerivative {
        try Task.checkCancellation()
        var name = Self.canonicalIdentifier(rawName), totalOrder = order
        guard (1...10).contains(order) else { throw MathError.resourceLimit("Function derivative order must be in 1...10") }
        if userFunctions[name] == nil, nativeFunctions[name] == nil, let reference = primeReference(name) {
            name = reference.name; totalOrder += reference.order
        }
        guard totalOrder <= 10 else { throw MathError.resourceLimit("Function derivative order exceeds 10") }
        guard nativeFunctions[name] == nil else { throw MathError.unsupported("Native function \(name) has no registered symbolic definition; its derivative cannot be inferred from a same-named builtin") }
        var used = Set(Self.canonicalBindings(constants).keys)
        for function in userFunctions.values { used.formUnion(function.expression.allSymbolNames); used.formUnion(function.parameters) }
        var parameter = "t", suffix = 0
        while used.contains(parameter) { suffix += 1; parameter = "t_\(suffix)" }
        let source: MathExpression
        if let function = userFunctions[name] {
            guard function.parameters.count == 1 else { throw MathError.unsupported("Prime notation requires a one-argument function; differentiate an expression with an explicit variable for a partial derivative") }
            source = substitute(function.expression, bindings: [function.parameters[0]: .symbol(parameter)])
        } else {
            guard Self.builtinFunctionNames.contains(name) || Self.builtinFunctionNames.contains(name.lowercased()) || name.lowercased().hasPrefix("log_") else { throw MathError.unknownFunction(name) }
            source = .call(name, [.symbol(parameter)])
        }
        try validateSymbolicFunctionGraph(source)
        var result = source, domains: [MathExpression] = []
        for _ in 0..<totalOrder {
            try Task.checkCancellation()
            domains.append(result)
            result = try self.derivative(result, variable: parameter)
        }
        let domain: MathExpression = domains.count == 1 ? domains[0] : .list(domains)
        return FunctionDerivative(functionName: name, parameter: parameter, order: totalOrder, source: source, expression: .call("onDomain", [domain, result]))
    }

    /// The longest explicitly defined prefix wins. Thus a user-defined h′ has
    /// its own derivative h″, while an unbound f″ means the second derivative
    /// of f. Interior apostrophes in an identifier are not removed.
    func primeReference(_ name: String) -> (name: String, order: Int)? {
        guard name.last == "'" else { return nil }
        var base = name, order = 0
        while base.last == "'" {
            base.removeLast(); order += 1
            if userFunctions[base] != nil || nativeFunctions[base] != nil || Self.builtinFunctionNames.contains(base) || Self.builtinFunctionNames.contains(base.lowercased()) { return (base, order) }
        }
        return base.isEmpty ? nil : (base, order)
    }

    /// A derivative rule refers to standard mathematical functions. If a
    /// document shadows one of those names, qualify the rule's generated call
    /// so its meaning does not silently change to the replacement function.
    func symbolicBuiltin(_ name: String, _ arguments: [MathExpression]) -> MathExpression {
        if userFunctions[name] != nil || nativeFunctions[name] != nil { return .call("builtin", [.symbol(name)] + arguments) }
        return .call(name, arguments)
    }

    /// Reject recursive symbolic expansion before entering the recursive rule
    /// walker. Numerical evaluation of bounded recursive functions is separate.
    func validateSymbolicFunctionGraph(_ expression: MathExpression) throws {
        var active = Set<String>(), completed = Set<String>(), visits = 0
        func visit(_ rawName: String, depth: Int) throws {
            try Task.checkCancellation()
            visits += 1
            guard depth <= 128, visits <= 10_000 else { throw MathError.resourceLimit("Symbolic function expansion exceeds its dependency budget") }
            let name = Self.canonicalIdentifier(rawName)
            guard nativeFunctions[name] == nil else { throw MathError.unsupported("Native function \(name) has no symbolic definition; a builtin rule cannot replace its implementation") }
            guard let function = userFunctions[name] else {
                if let reference = primeReference(name) { try visit(reference.name, depth: depth + 1) }
                return
            }
            if completed.contains(name) { return }
            guard !active.contains(name) else { throw MathError.unsupported("Recursive function \(name) needs a separate mathematical derivative proof; symbolic expansion is not attempted") }
            active.insert(name)
            for child in function.expression.functionCalls.sorted() { try visit(child, depth: depth + 1) }
            active.remove(name); completed.insert(name)
        }
        for name in expression.functionCalls.sorted() { try visit(name, depth: 0) }
    }
}

extension MathExpression {
    /// Includes bound identifiers, which must also be avoided by fresh formal
    /// parameters. `symbols` intentionally exposes only free dependencies.
    var allSymbolNames: Set<String> {
        switch self {
        case .number, .real: return []
        case .symbol(let name): return [MathEngine.canonicalIdentifier(name)]
        case .unary(_, let value): return value.allSymbolNames
        case .binary(_, let a, let b): return a.allSymbolNames.union(b.allSymbolNames)
        case .call(_, let arguments), .list(let arguments): return arguments.reduce(into: Set<String>()) { $0.formUnion($1.allSymbolNames) }
        case .piecewise(let branches, let otherwise):
            return branches.reduce(into: otherwise?.allSymbolNames ?? []) { $0.formUnion($1.condition.allSymbolNames); $0.formUnion($1.value.allSymbolNames) }
        }
    }
}
