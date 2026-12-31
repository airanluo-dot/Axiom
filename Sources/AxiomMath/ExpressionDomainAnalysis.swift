import Foundation

public struct ExpressionDomainCondition: Codable, Equatable, Sendable {
    public let condition: String
    /// Required only when this branch is actually selected.
    public let when: String?
    public let reason: String
}

public struct ExpressionDomainBoundary: Codable, Equatable, Sendable {
    public let expression: String
    /// A zero is a candidate in this branch, including its one-sided closure.
    /// Consumers must validate the original expression and nearby branch guard.
    public let when: String?
    public let reason: String
}

public struct ExpressionDomainAnalysis: Codable, Equatable, Sendable {
    public let conditions: [ExpressionDomainCondition]
    /// Compatibility projection; these are candidate equations, not proven singularities.
    public let boundaryExpressions: [String]
    /// Nil when decoding an older report without branch-aware boundary data.
    public let boundaryCandidates: [ExpressionDomainBoundary]?
    /// Conservative captured-scope dependencies. Nil means an opaque operation
    /// prevents completeness; callers must not then infer a constant function.
    public let freeSymbols: [String]?
    public let diagnostics: [String]
    public let convention: String
}

extension MathEngine {
    /// Describes inspectable real-elementary operations with lazy branch guards.
    /// Complex intermediates may extend the final real-valued result's domain;
    /// these conditions are not a general proof of that complete domain.
    public func inspectRealDomain(_ source: String) throws -> ExpressionDomainAnalysis {
        let expression = try parse(source)
        var inspector = RealDomainInspector(engine: self)
        _ = try inspector.scan(expression, scope: .init(), when: nil, depth: 0)
        return inspector.result()
    }
}

/// A captured argument is already resolved in its caller's scope. Looking up
/// a parameter returns it directly: an inner binder must not resolve its free
/// symbols again. Counts bound expansion before description serializes it.
private struct CapturedDomainValue {
    let expression: MathExpression?
    let count: Int
    let nesting: Int
    static let unknown = CapturedDomainValue(expression: nil, count: 1, nesting: 1)
    static func leaf(_ expression: MathExpression) -> Self { .init(expression: expression, count: 1, nesting: 1) }
}

private struct DomainSymbolicScope {
    var locals: [String: CapturedDomainValue] = [:]
    /// with changes globals for called functions; ordinary caller parameters do not.
    var globals: [String: CapturedDomainValue] = [:]
}

private struct RealDomainInspector {
    let engine: MathEngine
    private var conditions: [ExpressionDomainCondition] = []
    private var boundaries: [ExpressionDomainBoundary] = []
    private var diagnostics: [String] = []
    private var symbols = Set<String>()
    private var hasOpaqueScope = false
    private var stack: [String] = []
    private var remaining = 20_000
    private var remainingText = 1_000_000

    init(engine: MathEngine) { self.engine = engine }

    func result() -> ExpressionDomainAnalysis {
        var seen = Set<String>(), seenBoundaries = Set<String>()
        let unique = conditions.filter { seen.insert(($0.when ?? "") + "\u{0}" + $0.condition).inserted }
        let uniqueBoundaries = boundaries.filter { seenBoundaries.insert(($0.when ?? "") + "\u{0}" + $0.expression).inserted }
        var notes = diagnostics
        if !boundaries.isEmpty {
            notes.append("Boundary equations are candidates, not unconditional singularities; validate the original expression and the branch guard's one-sided neighborhood.")
        }
        return .init(conditions: unique, boundaryExpressions: Array(Set(boundaries.map(\.expression))).sorted(),
            boundaryCandidates: uniqueBoundaries, freeSymbols: hasOpaqueScope ? nil : symbols.sorted(),
            diagnostics: Array(Set(notes)).sorted(),
            convention: "real elementary operations with actual lazy branch guards; complex intermediates may extend the final real-valued domain")
    }

    mutating func scan(_ expression: MathExpression, scope: DomainSymbolicScope,
                       when: CapturedDomainValue?, depth: Int) throws -> CapturedDomainValue {
        try Task.checkCancellation()
        remaining -= 1
        guard remaining > 0, depth < 128 else { throw MathError.resourceLimit("Domain inspection exceeded its expression budget") }
        switch expression {
        case .number, .real: return .leaf(expression)
        case .symbol(let name):
            let captured = scope.locals[MathEngine.canonicalIdentifier(name)] ?? .leaf(.symbol(MathEngine.canonicalIdentifier(name)))
            if let value = captured.expression { symbols.formUnion(value.symbols) }
            return captured
        case .unary(let operation, let child):
            let captured = try scan(child, scope: scope, when: when, depth: depth + 1)
            return try unary(operation, captured)
        case .binary(let operation, let left, let right):
            if operation == "~" {
                return opaque("A regression model's parameter scope and domain require its actual regression evaluator.")
            }
            let a = try scan(left, scope: scope, when: when, depth: depth + 1)
            let rightGuard: CapturedDomainValue?
            if operation == "and" || operation == "or" {
                guard a.expression != nil else {
                    return opaque("An opaque Boolean operand prevents safely expanding the short-circuited operand's domain.")
                }
                let condition = operation == "and" ? a : try unary("not", a)
                rightGuard = try joined(when, condition)
            } else { rightGuard = when }
            let b = try scan(right, scope: scope, when: rightGuard, depth: depth + 1)
            if operation == "/" {
                try record(try binary("!=", b, .leaf(.number(0))), when: when, reason: "division")
                try boundary(b, when: when, reason: "division")
            } else if operation == "^" {
                if let exponent = try literalRational(b.expression) {
                    if exponent <= 0 {
                        try record(try binary("!=", a, .leaf(.number(0))), when: when, reason: "nonpositive power")
                        try boundary(a, when: when, reason: "nonpositive power")
                    }
                    if !exponent.isInteger {
                        try record(try binary(">=", a, .leaf(.number(0))), when: when, reason: "real noninteger power convention")
                        try boundary(a, when: when, reason: "real noninteger power convention")
                    }
                } else { diagnostics.append("The exponent is not a bounded exact constant; its complete real domain is not inferred.") }
            } else if ["<", "<=", ">", ">=", "=", "!=", "=="].contains(operation) {
                try boundary(try binary("-", a, b), when: when, reason: "comparison")
            }
            return try binary(operation, a, b)
        case .list(let values):
            let captured = try capture(values, scope: scope, when: when, depth: depth)
            guard captured.allSatisfy({ $0.expression != nil }) else { return .unknown }
            return try compose(.list(captured.compactMap(\.expression)), children: captured)
        case .piecewise(let branches, let otherwise):
            return try piecewise(branches, otherwise: otherwise, scope: scope, when: when, depth: depth)
        case .call(let originalName, let arguments):
            return try call(originalName, arguments: arguments, scope: scope, when: when, depth: depth)
        }
    }

    private mutating func piecewise(_ branches: [(condition: MathExpression, value: MathExpression)], otherwise: MathExpression?,
                                   scope: DomainSymbolicScope, when: CapturedDomainValue?, depth: Int) throws -> CapturedDomainValue {
        var previous: CapturedDomainValue?
        var resolved: [(condition: MathExpression, value: MathExpression)] = []
        var children: [CapturedDomainValue] = []
        var unknownValue = false
        for branch in branches {
            let available: CapturedDomainValue?
            if let previous { available = try joined(when, unary("not", previous)) }
            else { available = when }
            let condition = try scan(branch.condition, scope: scope, when: available, depth: depth + 1)
            guard let predicate = condition.expression else {
                return opaque("An opaque branch condition prevents safely expanding this and subsequent lazy branches; their domains remain unknown.")
            }
            let guardValue = try joined(available, condition)
            let value = try scan(branch.value, scope: scope, when: guardValue, depth: depth + 1)
            if let expression = value.expression { resolved.append((predicate, expression)) }
            else { unknownValue = true }
            children.append(contentsOf: [condition, value])
            if let earlier = previous { previous = try binary("or", earlier, condition) }
            else { previous = condition }
        }
        var resolvedOtherwise: MathExpression?
        if let otherwise {
            let available: CapturedDomainValue?
            if let previous { available = try joined(when, unary("not", previous)) }
            else { available = when }
            let value = try scan(otherwise, scope: scope, when: available, depth: depth + 1)
            resolvedOtherwise = value.expression
            unknownValue = unknownValue || value.expression == nil
            children.append(value)
        } else if let previous {
            try record(previous, when: when, reason: "at least one piecewise branch must apply")
        }
        guard !unknownValue else { return .unknown }
        return try compose(.piecewise(resolved, otherwise: resolvedOtherwise), children: children)
    }

    private mutating func call(_ originalName: String, arguments: [MathExpression], scope: DomainSymbolicScope,
                               when: CapturedDomainValue?, depth: Int) throws -> CapturedDomainValue {
        let name = MathEngine.canonicalIdentifier(originalName)
        // Exact, case-sensitive special forms precede custom functions in the
        // evaluator. builtin's name descriptor is never evaluated as a variable.
        if name == "builtin" {
            guard let first = arguments.first, case .symbol(let builtin) = first else { throw MathError.domain("builtin requires the name of a standard mathematical function") }
            let values = try capture(Array(arguments.dropFirst()), scope: scope, when: when, depth: depth)
            if values.isEmpty, ["pi", "tau", "e", "i"].contains(MathEngine.canonicalIdentifier(builtin)) {
                return .leaf(.call("builtin", [.symbol(MathEngine.canonicalIdentifier(builtin))]))
            }
            return try elementary(builtin, values: values, when: when, explicitlyBuiltin: true)
        }
        if name == "onDomain" {
            guard arguments.count == 2 else { throw MathError.functionArity(name, expected: "source, value", actual: arguments.count) }
            _ = try scan(arguments[0], scope: scope, when: when, depth: depth + 1)
            return try scan(arguments[1], scope: scope, when: when, depth: depth + 1)
        }
        if name == "if" {
            guard arguments.count == 2 || arguments.count == 3 else { throw MathError.functionArity(name, expected: "2 or 3", actual: arguments.count) }
            return try piecewise([(arguments[0], arguments[1])], otherwise: arguments.count == 3 ? arguments[2] : nil,
                                 scope: scope, when: when, depth: depth)
        }
        if name == "with" {
            guard arguments.count >= 3, arguments.count % 2 == 1 else { throw MathError.functionArity(name, expected: "expression, variable, value, ...", actual: arguments.count) }
            var nested = scope
            for index in stride(from: 1, to: arguments.count, by: 2) {
                guard case .symbol(let binder) = arguments[index] else { throw MathError.domain("with requires variable binders") }
                // Simultaneous bindings: every RHS captures the original scope.
                let value = try scan(arguments[index + 1], scope: scope, when: when, depth: depth + 1)
                let key = MathEngine.canonicalIdentifier(binder)
                nested.locals[key] = value
                nested.globals[key] = value
            }
            return try scan(arguments[0], scope: nested, when: when, depth: depth + 1)
        }
        if name == "for" {
            guard arguments.count >= 3, arguments.count % 2 == 1 else { throw MathError.functionArity(name, expected: "expression, variable, list, ...", actual: arguments.count) }
            for index in stride(from: 1, to: arguments.count, by: 2) {
                guard case .symbol = arguments[index] else { throw MathError.domain("A comprehension binder must be a variable") }
                _ = try scan(arguments[index + 1], scope: scope, when: when, depth: depth + 1)
            }
            return opaqueBinder(name)
        }
        if ["sum", "product", "sequence"].contains(name), arguments.count == 4 || arguments.count == 5 {
            guard case .symbol = arguments[1] else { throw MathError.domain("The second argument must name the sequence index") }
            _ = try capture(Array(arguments.dropFirst(2)), scope: scope, when: when, depth: depth)
            return opaqueBinder(name)
        }
        if name == "integral" || name == "derivative" {
            let validCount = name == "integral" ? arguments.count == 4 : (arguments.count == 2 || arguments.count == 3)
            guard validCount, case .symbol = arguments[1] else { throw MathError.domain("\(name) requires its expression and variable binder") }
            _ = try capture(Array(arguments.dropFirst(2)), scope: scope, when: when, depth: depth)
            return opaqueBinder(name)
        }
        if name == "member" {
            guard arguments.count >= 2, case .symbol = arguments[1] else { throw MathError.domain("A member call requires a receiver and property name") }
            _ = try scan(arguments[0], scope: scope, when: when, depth: depth + 1)
            _ = try capture(Array(arguments.dropFirst(2)), scope: scope, when: when, depth: depth)
            return opaque("A member result retains its actual evaluator's domain; its scalar value is not structurally inferred.")
        }
        let values = try capture(arguments, scope: scope, when: when, depth: depth)
        if name == "point" {
            guard arguments.count == 2 || arguments.count == 3 else { throw MathError.functionArity(name, expected: "two or three coordinates", actual: arguments.count) }
            return try capturedCall(name, values: values)
        }
        if engine.nativeFunctions[name] != nil {
            return opaque("The domain and result of native function \(name) require its actual evaluator; no body or builtin is substituted.")
        }
        if let function = engine.userFunctions[name] {
            guard values.count == function.parameters.count else { throw MathError.functionArity(name, expected: String(function.parameters.count), actual: values.count) }
            guard !stack.contains(name) else { return opaque("Recursive function \(name) has no complete structural domain expansion.") }
            var local = scope.globals
            for (parameter, value) in zip(function.parameters, values) { local[parameter] = value }
            let functionScope = DomainSymbolicScope(locals: local, globals: scope.globals)
            stack.append(name)
            defer { stack.removeLast() }
            return try scan(function.expression, scope: functionScope, when: when, depth: depth + 1)
        }
        return try elementary(name, values: values, when: when, explicitlyBuiltin: false)
    }

    private mutating func elementary(_ name: String, values: [CapturedDomainValue], when: CapturedDomainValue?,
                                     explicitlyBuiltin: Bool) throws -> CapturedDomainValue {
        let lower = name.lowercased()
        let ordinary = BuiltinFunctions.scalarUnaryNames.union(["root", "nthroot", "log", "atan2", "hypot", "mod", "remainder", "min", "max", "sum", "product", "total", "gcd", "lcm", "ncr", "npr", "round"])
        guard ordinary.contains(lower) else {
            return opaque("Function \(name) retains its actual evaluator's domain; no complete structural value or domain is inferred.")
        }
        guard let first = values.first else { return try capturedCall(name, values: values, explicitlyBuiltin: explicitlyBuiltin) }
        switch lower {
        case "ln", "log", "log10", "log2":
            try record(try binary(">", first, .leaf(.number(0))), when: when, reason: "real logarithm")
            try boundary(first, when: when, reason: "real logarithm")
            if lower == "log", values.count == 2 {
                let positive = try binary(">", values[1], .leaf(.number(0)))
                let nonunit = try binary("!=", values[1], .leaf(.number(1)))
                try record(try binary("and", positive, nonunit), when: when, reason: "logarithm base")
                try boundary(values[1], when: when, reason: "logarithm base")
                try boundary(try binary("-", values[1], .leaf(.number(1))), when: when, reason: "logarithm base")
            }
        case "sqrt":
            try record(try binary(">=", first, .leaf(.number(0))), when: when, reason: "real square root")
            try boundary(first, when: when, reason: "real square root")
        case "asin", "acos", "arcsin", "arccos":
            let lowerBound = try binary(">=", first, .leaf(.number(-1)))
            let upperBound = try binary("<=", first, .leaf(.number(1)))
            try record(try binary("and", lowerBound, upperBound), when: when, reason: "real inverse trigonometric function")
            try boundary(try binary("-", first, .leaf(.number(1))), when: when, reason: "real inverse trigonometric function")
            try boundary(try binary("+", first, .leaf(.number(1))), when: when, reason: "real inverse trigonometric function")
        case "acosh", "arccosh":
            try record(try binary(">=", first, .leaf(.number(1))), when: when, reason: "real inverse hyperbolic cosine")
            try boundary(try binary("-", first, .leaf(.number(1))), when: when, reason: "real inverse hyperbolic cosine")
        case "atanh", "arctanh":
            let lowerBound = try binary(">", first, .leaf(.number(-1)))
            let upperBound = try binary("<", first, .leaf(.number(1)))
            try record(try binary("and", lowerBound, upperBound), when: when, reason: "real inverse hyperbolic tangent")
            try boundary(try binary("-", first, .leaf(.number(1))), when: when, reason: "real inverse hyperbolic tangent")
            try boundary(try binary("+", first, .leaf(.number(1))), when: when, reason: "real inverse hyperbolic tangent")
        case "asec", "arcsec", "acsc", "arccsc", "acoth":
            let inclusive = lower != "acoth"
            let below = try binary(inclusive ? "<=" : "<", first, .leaf(.number(-1)))
            let above = try binary(inclusive ? ">=" : ">", first, .leaf(.number(1)))
            let reason = inclusive ? "real inverse reciprocal trigonometric function" : "real inverse hyperbolic cotangent"
            try record(try binary("or", below, above), when: when, reason: reason)
            try boundary(try binary("-", first, .leaf(.number(1))), when: when, reason: reason)
            try boundary(try binary("+", first, .leaf(.number(1))), when: when, reason: reason)
        case "asech":
            let positive = try binary(">", first, .leaf(.number(0)))
            let atMostOne = try binary("<=", first, .leaf(.number(1)))
            try record(try binary("and", positive, atMostOne), when: when, reason: "real inverse hyperbolic secant")
            try boundary(first, when: when, reason: "real inverse hyperbolic secant")
            try boundary(try binary("-", first, .leaf(.number(1))), when: when, reason: "real inverse hyperbolic secant")
        case "csch", "coth", "acsch":
            try record(try binary("!=", first, .leaf(.number(0))), when: when, reason: "hyperbolic reciprocal at zero")
            try boundary(first, when: when, reason: "hyperbolic reciprocal at zero")
        case "tan", "sec", "csc", "cot":
            let function = lower == "tan" || lower == "sec" ? "cos" : "sin"
            let divisor = try capturedCall(function, values: [first], explicitlyBuiltin: true)
            try record(try binary("!=", divisor, .leaf(.number(0))), when: when, reason: "trigonometric denominator")
            try boundary(divisor, when: when, reason: "trigonometric denominator")
        case "mod", "remainder":
            if values.count == 2 {
                try record(try binary("!=", values[1], .leaf(.number(0))), when: when, reason: "remainder divisor")
                try boundary(values[1], when: when, reason: "remainder divisor")
            }
        case "abs", "sign", "sgn": try boundary(first, when: when, reason: "nonsmooth operation")
        case "floor", "ceil", "round", "trunc":
            diagnostics.append("The integer/half-integer breakpoints of \(name) are not fully enumerated by this structural report.")
        case "root", "nthroot":
            if values.count == 2 {
                try record(try binary("!=", values[1], .leaf(.number(0))), when: when, reason: "nonzero root index")
                try boundary(values[1], when: when, reason: "nonzero root index")
            }
            if values.count == 2, let index = try literalRational(values[1].expression), index.isInteger, !index.isZero {
                let even = try index.numerator.quotientAndRemainder(dividingBy: 2).remainder.isZero
                if even || index < 0 {
                    let op = even ? (index < 0 ? ">" : ">=") : "!="
                    let reason = index < 0 ? "negative integer root index" : "real even root"
                    try record(try binary(op, first, .leaf(.number(0))), when: when, reason: reason)
                    try boundary(first, when: when, reason: reason)
                }
            } else {
                diagnostics.append("The real and complex branches of \(name) require its actual evaluator; only the nonzero index is structurally recorded.")
            }
        default: break
        }
        return try capturedCall(name, values: values, explicitlyBuiltin: explicitlyBuiltin)
    }

    private mutating func opaque(_ note: String) -> CapturedDomainValue {
        hasOpaqueScope = true
        diagnostics.append(note)
        return .unknown
    }

    private mutating func opaqueBinder(_ name: String) -> CapturedDomainValue {
        opaque("Bound-variable operation \(name) retains its evaluator's domain; only eagerly evaluated bounds or collections are inspected, never an unqualified global body condition.")
    }

    private mutating func capture(_ expressions: [MathExpression], scope: DomainSymbolicScope,
                                  when: CapturedDomainValue?, depth: Int) throws -> [CapturedDomainValue] {
        var values: [CapturedDomainValue] = []
        for expression in expressions { values.append(try scan(expression, scope: scope, when: when, depth: depth + 1)) }
        return values
    }

    private func compose(_ expression: MathExpression, children: [CapturedDomainValue]) throws -> CapturedDomainValue {
        let count = 1 + children.reduce(0) { $0 + $1.count }
        let nesting = 1 + (children.map(\.nesting).max() ?? 0)
        guard count <= 20_000, nesting < 128 else { throw MathError.resourceLimit("Captured domain expressions exceed the structural expansion budget") }
        return .init(expression: expression, count: count, nesting: nesting)
    }

    private func unary(_ operation: String, _ value: CapturedDomainValue) throws -> CapturedDomainValue {
        guard let expression = value.expression else { return .unknown }
        return try compose(.unary(operation, expression), children: [value])
    }

    private func binary(_ operation: String, _ left: CapturedDomainValue, _ right: CapturedDomainValue) throws -> CapturedDomainValue {
        guard let a = left.expression, let b = right.expression else { return .unknown }
        return try compose(.binary(operation, a, b), children: [left, right])
    }

    private func joined(_ first: CapturedDomainValue?, _ second: CapturedDomainValue) throws -> CapturedDomainValue {
        if let first { return try binary("and", first, second) }
        return second
    }

    private func capturedCall(_ name: String, values: [CapturedDomainValue], explicitlyBuiltin: Bool = false) throws -> CapturedDomainValue {
        guard values.allSatisfy({ $0.expression != nil }) else { return .unknown }
        var arguments = values.compactMap(\.expression)
        if explicitlyBuiltin { arguments.insert(.symbol(MathEngine.canonicalIdentifier(name)), at: 0) }
        return try compose(.call(explicitlyBuiltin ? "builtin" : name, arguments), children: values)
    }

    private mutating func record(_ value: CapturedDomainValue, when: CapturedDomainValue?, reason: String) throws {
        guard let expression = value.expression else {
            diagnostics.append("An opaque captured value prevents a safe structural condition for \(reason).")
            return
        }
        let condition = expression.description, guardText = when?.expression?.description
        try chargeText(condition.utf8.count + (guardText?.utf8.count ?? 0))
        conditions.append(.init(condition: condition, when: guardText, reason: reason))
    }

    private mutating func boundary(_ value: CapturedDomainValue, when: CapturedDomainValue?, reason: String) throws {
        guard let expression = value.expression else { return }
        let text = expression.description, guardText = when?.expression?.description
        try chargeText(text.utf8.count + (guardText?.utf8.count ?? 0))
        boundaries.append(.init(expression: text, when: guardText, reason: reason))
    }

    private mutating func chargeText(_ count: Int) throws {
        remainingText -= count
        guard remainingText >= 0 else { throw MathError.resourceLimit("Domain condition text exceeds its output budget") }
    }

    /// Use the shared exact grammar with no ambient constants. Captured free
    /// symbols belong to the original caller, not a subsequently rebound scope.
    /// Original operand restrictions were already scanned before this query.
    private func literalRational(_ expression: MathExpression?) throws -> Rational? {
        guard let expression else { return nil }
        return try MathEngine().exactConstantRational(expression)
    }
}
