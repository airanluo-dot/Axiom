import Foundation

extension MathEngine {
    public func simplify(_ source: String) throws -> MathExpression { try simplify(parse(source)) }
    public func simplify(_ expression: MathExpression) throws -> MathExpression {
        try Task.checkCancellation()
        var remaining = 50_000
        return try simplifyNode(expression, remaining: &remaining)
    }
    public func expand(_ source: String) throws -> MathExpression { try expand(parse(source)) }
    public func expand(_ expression: MathExpression) throws -> MathExpression {
        try Task.checkCancellation()
        var remaining = 20_000
        return try simplify(expandNode(expression, remaining: &remaining))
    }
    public func derivative(_ source: String, variable: String = "x") throws -> MathExpression { try derivative(parse(source), variable: variable) }
    public func derivative(_ expression: MathExpression, variable rawVariable: String = "x") throws -> MathExpression {
        try Task.checkCancellation()
        let variable = Self.canonicalIdentifier(rawVariable)
        var remaining = 20_000
        return try simplify(differentiate(expression, variable: variable, remaining: &remaining))
    }
    public func integrateSymbolically(_ source: String, variable: String = "x") throws -> MathExpression {
        try integrateSymbolically(parse(source), variable: variable)
    }
    /// Returns one antiderivative; the arbitrary additive constant is omitted.
    /// Unsupported forms throw, and are never substituted with a guessed formula.
    public func integrateSymbolically(_ expression: MathExpression, variable rawVariable: String = "x") throws -> MathExpression {
        try Task.checkCancellation()
        let variable = Self.canonicalIdentifier(rawVariable)
        var remaining = 10_000
        let result = try simplify(antiderivative(expression, variable: variable, remaining: &remaining))
        let conditions = algebraicDomainRestrictions(expression)
        if let first = conditions.first {
            let condition = conditions.dropFirst().reduce(first) { MathExpression.binary("and", $0, $1) }
            return .piecewise([(condition, result)], otherwise: nil)
        }
        return result
    }
    public func substitute(_ expression: MathExpression, bindings rawBindings: [String: MathExpression]) -> MathExpression {
        let bindings = Self.canonicalBindings(rawBindings)
        switch expression {
        case .number, .real: return expression
        case .symbol(let name): return bindings[Self.canonicalIdentifier(name)] ?? expression
        case .unary(let op, let value): return .unary(op, substitute(value, bindings: bindings))
        case .binary(let op, let a, let b): return .binary(op, substitute(a, bindings: bindings), substitute(b, bindings: bindings))
        case .call(let name, let arguments):
            if name == "member", arguments.count >= 2 {
                let values = [substitute(arguments[0], bindings: bindings), arguments[1]] + arguments.dropFirst(2).map { substitute($0, bindings: bindings) }
                return .call(name, values)
            }
            if ["with", "for"].contains(name), arguments.count >= 3, arguments.count % 2 == 1 {
                var bodyBindings = bindings
                for index in stride(from: 1, to: arguments.count, by: 2) {
                    if case .symbol(let variable) = arguments[index] { bodyBindings.removeValue(forKey: Self.canonicalIdentifier(variable)) }
                }
                var result = [substitute(arguments[0], bindings: bodyBindings)]
                for index in stride(from: 1, to: arguments.count, by: 2) {
                    result.append(arguments[index]); result.append(substitute(arguments[index + 1], bindings: bindings))
                }
                return .call(name, result)
            }
            if ["sum", "product", "sequence", "integral"].contains(name), arguments.count >= 4, case .symbol(let variable) = arguments[1] {
                var bodyBindings = bindings; bodyBindings.removeValue(forKey: Self.canonicalIdentifier(variable))
                let result = [substitute(arguments[0], bindings: bodyBindings), arguments[1]] + arguments.dropFirst(2).map { substitute($0, bindings: bindings) }
                return .call(name, result)
            }
            return .call(name, arguments.map { substitute($0, bindings: bindings) })
        case .list(let values): return .list(values.map { substitute($0, bindings: bindings) })
        case .piecewise(let branches, let otherwise): return .piecewise(branches.map { (substitute($0.condition, bindings: bindings), substitute($0.value, bindings: bindings)) }, otherwise: otherwise.map { substitute($0, bindings: bindings) })
        }
    }

    private func simplifyNode(_ expression: MathExpression, remaining: inout Int) throws -> MathExpression {
        if remaining & 255 == 0 { try Task.checkCancellation() }
        remaining -= 1; guard remaining > 0 else { throw MathError.resourceLimit("Symbolic expression exceeds simplification budget") }
        switch expression {
        case .number, .real, .symbol: return expression
        case .unary(let op, let value):
            let child = try simplifyNode(value, remaining: &remaining)
            if op == "+" { return child }
            if op == "-", case .number(let number) = child { return .number(-number) }
            if op == "-", case .unary("-", let inner) = child { return inner }
            return .unary(op, child)
        case .binary(let op, let left, let right):
            let a = try simplifyNode(left, remaining: &remaining), b = try simplifyNode(right, remaining: &remaining)
            if case .number(let x) = a, case .number(let y) = b, ["+", "-", "*", "/", "^"].contains(op) {
                if case .exact(let value) = try arithmetic(op, .exact(x), .exact(y)) { return .number(value) }
            }
            if op == "+" { if b.isZero { return a }; if a.isZero { return b }; if a == b { return .binary("*", .number(2), a) } }
            if op == "-" {
                if b.isZero { return a }; if a.isZero { return .unary("-", b) }; if a == b && a.isEverywhereDefined { return .number(0) }
                if case .binary(let inner, let first, let second) = b, first == a, a.isEverywhereDefined {
                    if inner == "+" { return .unary("-", second) }; if inner == "-" { return second }
                }
                if case .binary(let inner, let first, let second) = a, first == b, b.isEverywhereDefined {
                    if inner == "+" { return second }; if inner == "-" { return .unary("-", second) }
                }
            }
            if op == "+", case .binary("^", .call(let f, let u), .number(2)) = a, case .binary("^", .call(let g, let v), .number(2)) = b,
               Set([f, g]) == Set(["sin", "cos"]), u == v, u.count == 1, u[0].isEverywhereDefined { return .number(1) }
            if op == "*" {
                if a.isOne { return b }; if b.isOne { return a }
                if a.isZero && b.isEverywhereDefined || b.isZero && a.isEverywhereDefined { return .number(0) }
                if a == .number(-1) { return .unary("-", b) }; if b == .number(-1) { return .unary("-", a) }
            }
            if op == "/", b.isOne { return a }
            if op == "^", b.isOne { return a }
            // Do not cancel x/x, 0*(1/x), or x^0: their original domains matter.
            return .binary(op, a, b)
        case .call(let name, let arguments):
            let values = try arguments.map { try simplifyNode($0, remaining: &remaining) }
            if values == [.number(0)] {
                if ["sin", "tan", "sinh", "tanh", "asin", "arcsin", "atan", "arctan", "asinh", "arcsinh"].contains(name) { return .number(0) }
                if ["cos", "cosh", "exp"].contains(name) { return .number(1) }
            }
            if values == [.number(1)], ["ln", "log", "log10", "log2"].contains(name) { return .number(0) }
            if values.allSatisfy({ if case .number = $0 { return true }; return false }), ["abs", "sign", "floor", "ceil", "factorial", "gcd", "lcm", "nCr", "nPr"].contains(name), case .exact(let value) = try evaluate(.call(name, values)) { return .number(value) }
            return .call(name, values)
        case .list(let values): return .list(try values.map { try simplifyNode($0, remaining: &remaining) })
        case .piecewise(let branches, let otherwise):
            return .piecewise(try branches.map { (try simplifyNode($0.condition, remaining: &remaining), try simplifyNode($0.value, remaining: &remaining)) }, otherwise: try otherwise.map { try simplifyNode($0, remaining: &remaining) })
        }
    }
    private func expandNode(_ expression: MathExpression, remaining: inout Int) throws -> MathExpression {
        if remaining & 255 == 0 { try Task.checkCancellation() }
        remaining -= 1; guard remaining > 0 else { throw MathError.resourceLimit("Expansion exceeds 20000 nodes") }
        guard case .binary(let op, let a, let b) = expression else {
            if case .unary(let op, let inner) = expression { return .unary(op, try expandNode(inner, remaining: &remaining)) }
            return expression
        }
        if op == "*" {
            let left = try expandNode(a, remaining: &remaining), right = try expandNode(b, remaining: &remaining)
            if case .binary(let sum, let x, let y) = left, sum == "+" || sum == "-" {
                return try expandNode(.binary(sum, .binary("*", x, right), .binary("*", y, right)), remaining: &remaining)
            }
            if case .binary(let sum, let x, let y) = right, sum == "+" || sum == "-" {
                return try expandNode(.binary(sum, .binary("*", left, x), .binary("*", left, y)), remaining: &remaining)
            }
            return .binary(op, left, right)
        }
        if op == "^", case .number(let power) = b, power.isInteger, let n = power.numerator.int64Value, n >= 1 && n <= 32 {
            var result = a
            if n > 1 { for _ in 1..<n { result = try expandNode(.binary("*", result, a), remaining: &remaining) } }
            return result
        }
        return .binary(op, try expandNode(a, remaining: &remaining), try expandNode(b, remaining: &remaining))
    }
    private func differentiate(_ expression: MathExpression, variable: String, remaining: inout Int) throws -> MathExpression {
        if remaining & 255 == 0 { try Task.checkCancellation() }
        remaining -= 1; guard remaining > 0 else { throw MathError.resourceLimit("Differentiation exceeds 20000 nodes") }
        let zero = MathExpression.number(0), one = MathExpression.number(1), two = MathExpression.number(2)
        func d(_ value: MathExpression, _ budget: inout Int) throws -> MathExpression { try differentiate(value, variable: variable, remaining: &budget) }
        switch expression {
        case .number, .real: return zero
        case .symbol(let name): return Self.canonicalIdentifier(name) == variable ? one : zero
        case .unary("-", let inner): return .unary("-", try d(inner, &remaining))
        case .unary("+", let inner): return try d(inner, &remaining)
        case .unary("%", let inner): return .binary("/", try d(inner, &remaining), .number(100))
        case .binary(let op, let a, let b):
            let da = try d(a, &remaining), db = try d(b, &remaining)
            switch op {
            case "+", "-": return .binary(op, da, db)
            case "*": return .binary("+", .binary("*", da, b), .binary("*", a, db))
            case "/": return .binary("/", .binary("-", .binary("*", da, b), .binary("*", a, db)), .binary("^", b, two))
            case "^":
                if b == one { return da }
                if b == zero { return .piecewise([(.binary("!=", a, zero), zero)], otherwise: nil) }
                if !b.symbols.contains(variable) { return .binary("*", .binary("*", b, .binary("^", a, .binary("-", b, one))), da) }
                return .binary("*", expression, .binary("+", .binary("*", db, .call("ln", [a])), .binary("/", .binary("*", b, da), a)))
            default: throw MathError.unsupported("Cannot differentiate relation \(op)")
            }
        case .call(let originalName, let arguments):
            if let function = userFunctions[originalName] {
                guard arguments.count == function.parameters.count else { throw MathError.functionArity(originalName, expected: String(function.parameters.count), actual: arguments.count) }
                let bindings = Dictionary(uniqueKeysWithValues: zip(function.parameters, arguments))
                return try d(substitute(function.expression, bindings: bindings), &remaining)
            }
            let name = originalName.lowercased()
            if name.hasPrefix("log_"), arguments.count == 1 {
                let base = try Rational(decimal: String(name.dropFirst(4)))
                guard base > 0, base != 1 else { throw MathError.domain("Logarithm base must be positive and unequal to 1") }
                return try d(.binary("/", .call("ln", [arguments[0]]), .call("ln", [.number(base)])), &remaining)
            }
            if name == "log", arguments.count == 2 {
                return try d(.binary("/", .call("ln", [arguments[0]]), .call("ln", [arguments[1]])), &remaining)
            }
            if ["root", "nthroot"].contains(name), arguments.count == 2,
               case .number(let order) = try simplify(arguments[1]), order.isInteger,
               let degree = order.numerator.int64Value, degree != 0, (-100_000...100_000).contains(degree) {
                let u = arguments[0], du = try d(u, &remaining)
                if degree == 1 { return du }
                let denominator = MathExpression.binary("*", .number(order), .binary("^", .call(name, arguments), .number(order - 1)))
                let interior = MathExpression.binary(degree % 2 == 0 ? ">" : "!=", u, zero)
                return .piecewise([(interior, .binary("/", du, denominator))], otherwise: nil)
            }
            guard arguments.count == 1 else { throw MathError.unsupported("No symbolic derivative rule for \(originalName) with \(arguments.count) arguments") }
            let u = arguments[0], du = try d(u, &remaining)
            let angular: MathExpression = angleMode == .degrees ? .binary("/", .symbol("pi"), .number(180)) : one
            let inverseAngular: MathExpression = angleMode == .degrees ? .binary("/", .number(180), .symbol("pi")) : one
            let outside: MathExpression
            var interior: MathExpression?
            let square = MathExpression.binary("^", u, two)
            let magnitude = MathExpression.call("abs", [u])
            switch name {
            case "sin": outside = .binary("*", angular, .call("cos", [u]))
            case "cos": outside = .unary("-", .binary("*", angular, .call("sin", [u])))
            case "tan": outside = .binary("*", angular, .binary("^", .call("sec", [u]), two))
            case "sec": outside = .binary("*", angular, .binary("*", .call("sec", [u]), .call("tan", [u])))
            case "csc": outside = .unary("-", .binary("*", angular, .binary("*", .call("csc", [u]), .call("cot", [u]))))
            case "cot": outside = .unary("-", .binary("*", angular, .binary("^", .call("csc", [u]), two)))
            case "asin", "arcsin":
                outside = .binary("/", inverseAngular, .call("sqrt", [.binary("-", one, square)]))
                interior = .binary("<", magnitude, one)
            case "acos", "arccos":
                outside = .unary("-", .binary("/", inverseAngular, .call("sqrt", [.binary("-", one, square)])))
                interior = .binary("<", magnitude, one)
            case "atan", "arctan": outside = .binary("/", inverseAngular, .binary("+", one, .binary("^", u, two)))
            // These real principal branches match the evaluator. In particular
            // acot uses atan2(1,x), which is continuous through x=0.
            // Inverse-function reference: https://dlmf.nist.gov/4.23
            case "asec", "arcsec", "acsc", "arccsc":
                let positive = MathExpression.binary("/", inverseAngular, .binary("*", magnitude, .call("sqrt", [.binary("-", square, one)])))
                outside = name == "asec" || name == "arcsec" ? positive : .unary("-", positive)
                interior = .binary(">", magnitude, one)
            case "acot", "arccot": outside = .unary("-", .binary("/", inverseAngular, .binary("+", one, square)))
            case "sinh": outside = .call("cosh", [u])
            case "cosh": outside = .call("sinh", [u])
            case "tanh": outside = .binary("^", .call("sech", [u]), two)
            case "sech": outside = .unary("-", .binary("*", .call("sech", [u]), .call("tanh", [u])))
            case "csch": outside = .unary("-", .binary("*", .call("csch", [u]), .call("coth", [u])))
            case "coth": outside = .unary("-", .binary("^", .call("csch", [u]), two))
            // Domain guards keep real inverse-hyperbolic derivatives from
            // extending into points where their source function is undefined.
            // Reference: https://dlmf.nist.gov/4.37
            case "asinh", "arcsinh": outside = .binary("/", one, .call("sqrt", [.binary("+", one, square)]))
            case "acosh", "arccosh":
                outside = .binary("/", one, .binary("*", .call("sqrt", [.binary("-", u, one)]), .call("sqrt", [.binary("+", u, one)])))
                interior = .binary(">", u, one)
            case "atanh", "arctanh":
                outside = .binary("/", one, .binary("-", one, square))
                interior = .binary("<", magnitude, one)
            case "asech":
                outside = .unary("-", .binary("/", one, .binary("*", u, .call("sqrt", [.binary("-", one, square)]))))
                interior = .binary("and", .binary(">", u, zero), .binary("<", u, one))
            case "acsch":
                outside = .unary("-", .binary("/", one, .binary("*", magnitude, .call("sqrt", [.binary("+", one, square)]))))
                interior = .binary("!=", u, zero)
            case "acoth":
                outside = .binary("/", one, .binary("-", one, square))
                interior = .binary(">", magnitude, one)
            case "exp": outside = .call("exp", [u])
            case "erf": outside = .binary("*", .binary("/", two, .call("sqrt", [.symbol("pi")])), .call("exp", [.unary("-", square)]))
            case "ln": outside = .binary("/", one, u)
            case "log", "log10": outside = .binary("/", one, .binary("*", u, .call("ln", [.number(10)])))
            case "log2": outside = .binary("/", one, .binary("*", u, .call("ln", [.number(2)])))
            case "sqrt": outside = .binary("/", one, .binary("*", two, .call("sqrt", [u])))
            case "cbrt": outside = .binary("/", one, .binary("*", .number(3), .binary("^", .call("cbrt", [u]), two)))
            case "abs": return .piecewise([(.binary(">", u, zero), du), (.binary("<", u, zero), .unary("-", du))], otherwise: nil)
            default: throw MathError.unsupported("No verified symbolic derivative rule for \(originalName)")
            }
            let result = MathExpression.binary("*", outside, du)
            return interior.map { .piecewise([($0, result)], otherwise: nil) } ?? result
        case .piecewise(let branches, let otherwise):
            var result: [(condition: MathExpression, value: MathExpression)] = []
            var prior: MathExpression?
            for branch in branches {
                let interior = branch.condition.strictInterior
                let condition = prior.map { MathExpression.binary("and", interior, .unary("not", $0)) } ?? interior
                result.append((condition, try d(branch.value, &remaining)))
                prior = prior.map { .binary("or", $0, branch.condition.closedBoundary) } ?? branch.condition.closedBoundary
            }
            if let otherwise { result.append((prior.map { .unary("not", $0) } ?? .symbol("true"), try d(otherwise, &remaining))) }
            return .piecewise(result, otherwise: nil)
        case .list(let values): return .list(try values.map { try d($0, &remaining) })
        default: throw MathError.unsupported("Symbolic differentiation is unavailable for this expression")
        }
    }
    private func antiderivative(_ expression: MathExpression, variable: String, remaining: inout Int) throws -> MathExpression {
        if remaining & 255 == 0 { try Task.checkCancellation() }
        remaining -= 1; guard remaining > 0 else { throw MathError.resourceLimit("Symbolic integration exceeds its expression budget") }
        let x = MathExpression.symbol(variable), one = MathExpression.number(1)
        if !expression.symbols.contains(variable) { return .binary("*", expression, x) }
        if let polynomial = try polynomial(expression, variable: variable) {
            let coefficients = [Rational(0)] + (try polynomial.coefficients.enumerated().map { try $0.element.divided(by: Rational(Int64($0.offset + 1))) })
            return Polynomial(coefficients).expression(variable: variable)
        }
        if let result = try rationalAntiderivative(expression, variable: variable) { return result }
        if let result = try elementaryAntiderivative(expression, variable: variable, remaining: &remaining) { return result }
        switch expression {
        case .symbol(let name) where Self.canonicalIdentifier(name) == variable: return .binary("/", .binary("^", x, .number(2)), .number(2))
        case .unary("-", let value): return .unary("-", try antiderivative(value, variable: variable, remaining: &remaining))
        case .binary(let operation, let a, let b):
            if operation == "+" || operation == "-" { return .binary(operation, try antiderivative(a, variable: variable, remaining: &remaining), try antiderivative(b, variable: variable, remaining: &remaining)) }
            if operation == "*" {
                if !a.symbols.contains(variable) { return .binary("*", a, try antiderivative(b, variable: variable, remaining: &remaining)) }
                if !b.symbols.contains(variable) { return .binary("*", b, try antiderivative(a, variable: variable, remaining: &remaining)) }
                let expanded = try expand(expression)
                if expanded != expression { return try antiderivative(expanded, variable: variable, remaining: &remaining) }
            }
            if operation == "/", !b.symbols.contains(variable) { return .binary("/", try antiderivative(a, variable: variable, remaining: &remaining), b) }
            if operation == "^", a == x, case .number(let power) = b {
                if power == -1 { return .call("ln", [.call("abs", [x])]) }
                let next = MathExpression.number(power + 1)
                return .binary("/", .binary("^", x, next), next)
            }
            if operation == "/", !a.symbols.contains(variable), let slope = try linearSlope(b, variable: variable), slope != .number(0) {
                return .binary("*", .binary("/", a, slope), .call("ln", [.call("abs", [b])]))
            }
        case .call(let name, let arguments) where arguments.count == 1:
            let argument = arguments[0]
            if let slope = try linearSlope(argument, variable: variable), slope != .number(0) {
                let angle = angleMode == .degrees ? MathExpression.binary("/", .symbol("pi"), .number(180)) : one
                switch name {
                case "sin": return .binary("/", .unary("-", .call("cos", [argument])), .binary("*", slope, angle))
                case "cos": return .binary("/", .call("sin", [argument]), .binary("*", slope, angle))
                case "exp": return .binary("/", .call("exp", [argument]), slope)
                case "ln" where argument == x: return .binary("-", .binary("*", x, .call("ln", [x])), x)
                default: break
                }
            }
        default: break
        }
        throw MathError.unsupported("No verified symbolic antiderivative rule for \(expression). Use a definite numerical integral when applicable.")
    }
    private func linearSlope(_ expression: MathExpression, variable: String) throws -> MathExpression? {
        let derived = try derivative(expression, variable: variable)
        return derived.symbols.contains(variable) ? nil : derived
    }
}

extension MathExpression {
    var isZero: Bool { if case .number(let value) = self { return value.isZero }; return false }
    var isOne: Bool { self == .number(1) }
    /// Conservative totality test over real variables. Used only to avoid domain-erasing simplifications.
    var isEverywhereDefined: Bool {
        switch self {
        case .number, .real, .symbol: return true
        case .unary(let op, let inner): return ["+", "-", "%"].contains(op) && inner.isEverywhereDefined
        case .binary(let op, let a, let b):
            if ["+", "-", "*"].contains(op) { return a.isEverywhereDefined && b.isEverywhereDefined }
            if op == "^", case .number(let power) = b, power.isInteger, power > 0 { return a.isEverywhereDefined }
            return false
        case .call(let name, let arguments): return ["sin", "cos", "exp", "abs", "sinh", "cosh"].contains(name) && arguments.allSatisfy(\.isEverywhereDefined)
        default: return false
        }
    }
    var strictInterior: MathExpression {
        if case .binary(let op, let a, let b) = self {
            if op == "<=" { return .binary("<", a, b) }; if op == ">=" { return .binary(">", a, b) }
            if op == "=" { return .symbol("false") }
            if op == "and" || op == "or" { return .binary(op, a.strictInterior, b.strictInterior) }
        }
        return self
    }
    var closedBoundary: MathExpression {
        if case .binary(let op, let a, let b) = self {
            if op == "<" { return .binary("<=", a, b) }; if op == ">" { return .binary(">=", a, b) }
            if op == "and" || op == "or" { return .binary(op, a.closedBoundary, b.closedBoundary) }
        }
        return self
    }
}
