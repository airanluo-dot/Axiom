import Foundation

/// A temporary description of a real argument q*pi + r in the current
/// evaluation. The presence of pi follows the source, never its Double value.
/// No user callbacks, conditionals or new graph samples are executed here.
struct RadianForm: Sendable {
    let multiple: Rational
    let offset: Rational
    let usesPi: Bool

    static func constant(_ name: String) -> Self? {
        guard name == "pi" || name == "tau" else { return nil }
        return Self(multiple: name == "pi" ? 1 : 2, offset: 0, usesPi: true)
    }

    static func numeric(_ value: MathValue) throws -> Self? {
        switch value {
        case .exact(let x): return Self(multiple: 0, offset: x, usesPi: false)
        case .real(let x): return try Self(multiple: 0, offset: Rational(exactBinary64: x), usesPi: false)
        default: return nil
        }
    }

    static func applies(_ name: String, engine: MathEngine, builtinOnly: Bool) -> Bool {
        guard engine.options.angleUnit == .radians else { return false }
        switch name.lowercased() {
        case "sin", "cos", "tan", "sec", "csc", "cot":
            return builtinOnly || (engine.nativeFunctions[name] == nil && engine.userFunctions[name] == nil)
        default: return false
        }
    }

    func result(_ name: String) throws -> MathValue? {
        guard usesPi else { return nil }
        let operation = name.lowercased()
        let value = try ScalarElementary.circular(operation, piMultiple: multiple, offset: offset)
        if case .real(0) = value, offset.isZero, multiple < 0, ["sin", "tan", "cot"].contains(operation) {
            return .real(-0.0)
        }
        return value
    }

    func unary(_ op: String) -> Self? {
        if op == "+" { return self }
        if op == "-" { return Self(multiple: -multiple, offset: -offset, usesPi: usesPi) }
        return nil
    }

    func combining(_ op: String, with other: Self) throws -> Self? {
        let q: Rational, r: Rational
        switch op {
        case "+": q = multiple + other.multiple; r = offset + other.offset
        case "-": q = multiple - other.multiple; r = offset - other.offset
        case "*" where multiple.isZero || other.multiple.isZero:
            q = multiple * other.offset + other.multiple * offset
            r = offset * other.offset
        case "/" where other.multiple.isZero && !other.offset.isZero:
            q = try multiple.divided(by: other.offset)
            r = try offset.divided(by: other.offset)
        case "^" where !usesPi && !other.usesPi && other.offset.isInteger:
            guard let power = other.offset.numerator.int64Value, (-100_000...100_000).contains(power),
                  !(power < 0 && offset.isZero),
                  max(offset.numerator.decimalDigitCount, offset.denominator.decimalDigitCount) * abs(Int(power)) <= 100_000 else { return nil }
            q = 0
            r = try offset.power(Int(power))
        default: return nil
        }
        _ = try checked(.exact(q))
        _ = try checked(.exact(r))
        return Self(multiple: q, offset: r, usesPi: usesPi || other.usesPi)
    }
}

extension ExpressionEvaluator {
    private func hasTurn(_ source: MathExpression, _ variables: [String: MathValue]) -> Bool {
        switch source {
        case .symbol(let key):
            let key = MathEngine.canonicalIdentifier(key)
            return localTurns[key] != nil || (variables[key] == nil && (key == "pi" || key == "tau"))
        case .call("builtin", let args) where args.count == 1:
            if case .symbol(let symbol) = args[0] {
                return RadianForm.constant(MathEngine.canonicalIdentifier(symbol)) != nil
            }
            return false
        case .unary(_, let a): return hasTurn(a, variables)
        case .binary(let op, let a, let b) where ["+", "-", "*", "/"].contains(op):
            return hasTurn(a, variables) || hasTurn(b, variables)
        case .list(let items): return items.contains { hasTurn($0, variables) }
        default: return false
        }
    }

    private func form(_ source: MathExpression, _ variables: [String: MathValue], _ path: ArraySlice<Int>) throws -> RadianForm? {
        try Task.checkCancellation()
        switch source {
        case .number(let value): return try .numeric(.exact(value))
        case .real(let value): return try .numeric(.real(value))
        case .symbol(let key):
            let key = MathEngine.canonicalIdentifier(key)
            if let phase = localTurns[key]?.form(at: path) { return phase }
            guard var value = variables[key] else { return .constant(key) }
            for index in path {
                guard let list = value.listValue else { break }
                guard list.indices.contains(index) else { return nil }
                value = list[index]
            }
            return try .numeric(value)
        case .call("builtin", let args) where args.count == 1:
            if case .symbol(let symbol) = args[0] { return .constant(MathEngine.canonicalIdentifier(symbol)) }
            return nil
        case .list(let items):
            guard let i = path.first, items.indices.contains(i) else { return nil }
            return try form(items[i], variables, path.dropFirst())
        case .unary(let operation, let a): return try form(a, variables, path)?.unary(operation)
        case .binary(let operation, let a, let b):
            guard let left = try form(a, variables, path), let right = try form(b, variables, path) else { return nil }
            return try left.combining(operation, with: right)
        default: return nil
        }
    }

    /// Capture only the value that was evaluated. The structural path
    /// retains existing exact affine arithmetic where it is available; a
    /// returned or selected source comes from this same evaluation.
    func turnForBinding(_ source: MathExpression, value: MathValue,
                        variables: [String: MathValue], evaluated: RadianSource? = nil) throws -> RadianSource? {
        guard engine.options.angleUnit == .radians else { return nil }
        let structural = hasTurn(source, variables)
        guard structural || evaluated != nil else { return nil }
        func capture(_ value: MathValue, path: [Int]) throws -> RadianSource? {
            if case .list(let values) = value {
                return try .grouped(values.enumerated().map { try capture($1, path: path + [$0]) })
            }
            guard case .real = value else { return nil }
            let result = try (structural ? form(source, variables, path[...]) : nil)
                ?? evaluated?.form(at: path[...])
            guard let result, result.usesPi else { return nil }
            return .scalar(result)
        }
        return try capture(value, path: [])
    }

    /// Original evaluation has already checked arity, domains and shape.
    /// Neither source route executes an AST or calls a user function again.
    func circularSource(_ name: String, expression: MathExpression, argument: MathValue,
                        variables: [String: MathValue], builtinOnly: Bool = false,
                        evaluated: RadianSource? = nil) throws -> MathValue? {
        guard RadianForm.applies(name, engine: engine, builtinOnly: builtinOnly) else { return nil }
        let structural = hasTurn(expression, variables)
        guard structural || evaluated != nil else { return nil }
        func apply(_ value: MathValue, path: [Int]) throws -> MathValue {
            if case .list(let list) = value {
                return try .list(list.enumerated().map { try apply($1, path: path + [$0]) })
            }
            let phase = try (structural ? form(expression, variables, path[...]) : nil)
                ?? evaluated?.form(at: path[...])
            if case .real = value, let answer = try phase?.result(name) { return answer }
            return try BuiltinFunctions.apply(name, [value], options: engine.options,
                                               matrixBackend: engine.matrixBackend, geometryBackend: engine.geometryBackend)
        }
        return try checked(apply(argument, path: []))
    }
}

extension ComponentEvaluationFrame {
    /// A selected component may retain a formal pi even when inlined through
    /// a user function. Inspect its already evaluated DAG. Never visit a
    /// discarded alternative or rerun a function to recover a coefficient.
    func circularSource(_ name: String, arguments: [Int], builtinOnly: Bool) throws -> MathValue? {
        guard arguments.count == 1, case .real? = cache[arguments[0]],
              RadianForm.applies(name, engine: evaluator.engine, builtinOnly: builtinOnly) else { return nil }
        let root = arguments[0]
        var turns = [Int: Bool]()
        func hasTurn(_ id: Int) -> Bool {
            if let found = turns[id] { return found }
            guard cache[id] != nil else { return false }
            if capturedTurns[id] != nil { return true }
            let found: Bool
            switch nodes[id].operation {
            case .binding(let key, let path):
                found = path.isEmpty && bindings[key] == nil && (key == "pi" || key == "tau")
            case .call(let key, let args, true, _) where args.isEmpty: found = key == "pi" || key == "tau"
            case .unary(_, let a), .required(_, let a): found = hasTurn(a)
            case .binary(let op, let a, let b) where ["+", "-", "*", "/"].contains(op):
                found = hasTurn(a) || hasTurn(b)
            default: found = false
            }
            turns[id] = found
            return found
        }
        guard hasTurn(root) else { return nil }
        var known = [Int: RadianForm]()
        func form(_ id: Int) throws -> RadianForm? {
            if let item = known[id] { return item }
            guard let value = cache[id] else { return nil }
            try Task.checkCancellation()
            let result: RadianForm?
            let captured = capturedTurns[id]?.form(at: [])
            switch nodes[id].operation {
            case .binding(let key, let path) where path.isEmpty && bindings[key] == nil: result = .constant(key)
            case .call(let key, let args, true, _) where args.isEmpty: result = .constant(key)
            case .required(_, let a): result = try form(a)
            case .unary(let op, let a): result = try form(a)?.unary(op)
            case .binary(let op, let a, let b):
                guard let lhs = try form(a), let rhs = try form(b) else { return captured }
                result = try lhs.combining(op, with: rhs)
            case .literal, .slot, .binding: result = try captured ?? .numeric(value)
            default: result = captured
            }
            known[id] = result
            return result
        }
        return try form(root)?.result(name)
    }
}
