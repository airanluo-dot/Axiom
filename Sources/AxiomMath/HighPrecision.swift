import Foundation

public struct HighPrecisionResult: Codable, Sendable, Equatable {
    /// Decimal rounded half away from zero, with `digits` fractional digits.
    public var decimal: String
    public var digits: Int
    public var workingDigits: Int
    public var method: String
    public var notes: [String]
    public var text: String { decimal }
    public init(decimal: String, digits: Int, workingDigits: Int, method: String, notes: [String]) {
        self.decimal = decimal; self.digits = digits; self.workingDigits = workingDigits; self.method = method; self.notes = notes
    }
}

extension MathEngine {
    /// Adaptive decimal fixed-point arithmetic. Intermediate magnitudes and
    /// small exact inputs increase the working precision; a second computation
    /// must agree at every requested decimal place. This is a numerical
    /// stability check, not a certified interval error bound.
    public func highPrecision(_ source: String, digits: Int = 50, bindings: [String: String] = [:], definitions: [String: String] = [:]) throws -> HighPrecisionResult {
        try Task.checkCancellation()
        guard (1...256).contains(digits) else { throw MathError.domain("High-precision decimal places must be in 1...256") }
        let expression = try parse(source)
        let exactBindings = try Self.canonicalBindings(bindings).mapValues { try Rational(decimal: $0) }
        let definitionSources = Self.canonicalBindings(definitions)
        var workingDigits = digits + 32, previousDecimal: String?
        for _ in 0..<12 {
            try Task.checkCancellation()
            guard workingDigits <= 12_000 else { throw MathError.resourceLimit("The requested absolute decimal accuracy requires more than 12000 working places") }
            let evaluator = try DecimalEvaluator(engine: self, digits: digits, workingDigits: workingDigits)
            let raw: BigInteger
            do {
                var local: [String: BigInteger] = [:]
                for (name, value) in exactBindings { local[name] = try evaluator.arithmetic.from(value) }
                evaluator.globalBindings = local
                evaluator.definitionSources = definitionSources
                raw = try evaluator.arithmetic.observe(evaluator.evaluate(expression, variables: local, depth: 0))
            } catch {
                if error is CancellationError { throw error }
                // A rounded-away intermediate can create a spurious domain
                // error. Retry only when an observed magnitude establishes
                // that the current precision was insufficient.
                if evaluator.arithmetic.requiredWorkingDigits > workingDigits {
                    workingDigits = evaluator.arithmetic.requiredWorkingDigits + 8
                    previousDecimal = nil
                    continue
                }
                throw error
            }
            if evaluator.arithmetic.requiredWorkingDigits > workingDigits {
                workingDigits = evaluator.arithmetic.requiredWorkingDigits + 8
                previousDecimal = nil
                continue
            }
            let decimal = try Rational(raw, evaluator.arithmetic.scale).decimalString(places: digits)
            if previousDecimal == decimal {
                return HighPrecisionResult(decimal: decimal, digits: digits, workingDigits: workingDigits, method: "adaptive arbitrary-integer fixed-point elementary functions", notes: ["All requested decimal places agreed after recomputation at a higher working precision. This numerical stability check is not a certified error bound."] + evaluator.notes.sorted())
            }
            previousDecimal = decimal
            workingDigits += max(32, workingDigits / 4)
        }
        throw MathError.nonConvergence("Requested decimal places did not stabilize after 12 adaptive-precision computations")
    }
    public func evaluateHighPrecision(_ source: String, digits: Int = 50, bindings: [String: String] = [:], definitions: [String: String] = [:]) throws -> HighPrecisionResult {
        try highPrecision(source, digits: digits, bindings: bindings, definitions: definitions)
    }
}

private final class DecimalArithmetic {
    let digits: Int
    let scale: BigInteger
    let requestedDigits: Int
    private(set) var requiredWorkingDigits: Int
    private var operations = 0
    init(digits: Int, requestedDigits: Int) throws {
        self.digits = digits; self.requestedDigits = requestedDigits
        self.scale = try BigInteger(10).power(digits)
        self.requiredWorkingDigits = requestedDigits + 24
    }
    var one: BigInteger { scale }
    func integer(_ n: Int64) -> BigInteger { BigInteger(n) * scale }
    /// Reserve enough relative accuracy for large intermediate values while
    /// retaining the caller's requested absolute fractional accuracy.
    func observe(_ value: BigInteger) throws -> BigInteger {
        if !value.isZero {
            let integerDigits = max(0, value.decimalDigitCount - digits)
            guard integerDigits <= 10_000 else { throw MathError.resourceLimit("High-precision result exceeds 10000 integer digits") }
            requiredWorkingDigits = max(requiredWorkingDigits, requestedDigits + 24 + integerDigits)
        }
        return value
    }
    func quotient(_ a: BigInteger, _ b: BigInteger) throws -> BigInteger {
        operations += 1
        if operations == 1 || operations & 63 == 0 { try Task.checkCancellation() }
        let division = try a.quotientAndRemainder(dividingBy: b)
        if division.remainder.magnitude * BigInteger(2) >= b.magnitude {
            return division.quotient + BigInteger(a.isNegative != b.isNegative ? -1 : 1)
        }
        return division.quotient
    }
    func from(_ value: Rational) throws -> BigInteger {
        if !value.isZero && value.numerator.magnitude < value.denominator {
            let fractionalMagnitude = max(0, value.denominator.decimalDigitCount - value.numerator.decimalDigitCount + 1)
            requiredWorkingDigits = max(requiredWorkingDigits, requestedDigits + 24 + fractionalMagnitude)
        }
        return try observe(quotient(value.numerator * scale, value.denominator))
    }
    func multiply(_ a: BigInteger, _ b: BigInteger) throws -> BigInteger { try observe(quotient(a * b, scale)) }
    func divide(_ a: BigInteger, _ b: BigInteger) throws -> BigInteger { try observe(quotient(a * scale, b)) }
    func divideInteger(_ a: BigInteger, _ b: Int64) throws -> BigInteger { try quotient(a, BigInteger(b)) }
    func squareRoot(_ a: BigInteger) throws -> BigInteger {
        guard !a.isNegative else { throw MathError.domain("High-precision real square root requires a nonnegative argument") }
        let result = try (a * scale).squareRoot()
        return try observe(result.root + (result.remainder * BigInteger(4) >= result.root * BigInteger(4) + .one ? .one : .zero))
    }
    func power(_ base: BigInteger, _ exponent: Int) throws -> BigInteger {
        guard (-100_000...100_000).contains(exponent) else { throw MathError.resourceLimit("High-precision integer exponent is too large") }
        if base.isZero && exponent <= 0 { throw MathError.domain("Zero to a nonpositive power is undefined") }
        var n = abs(exponent), value = base, result = one
        while n > 0 {
            if n % 2 == 1 { result = try multiply(result, value) }
            n /= 2
            if n > 0 { value = try multiply(value, value) }
            guard result.decimalDigitCount <= digits + 10_000, value.decimalDigitCount <= digits + 10_000 else { throw MathError.resourceLimit("High-precision result exceeds 10000 integer digits") }
        }
        return exponent < 0 ? try divide(one, result) : result
    }
    func exponential(_ a: BigInteger) throws -> BigInteger {
        guard a.magnitude <= integer(10_000) else { throw MathError.resourceLimit("High-precision exponential requires |x| <= 10000") }
        if a.isNegative { return try divide(one, exponential(-a)) }
        var reduced = a, squarings = 0
        let threshold = try divideInteger(one, 8)
        while reduced > threshold { reduced = try divideInteger(reduced, 2); squarings += 1 }
        var term = one, sum = one
        for n in 1...(digits * 4 + 128) {
            term = try divideInteger(multiply(term, reduced), Int64(n)); sum = sum + term
            if term.magnitude <= .one {
                for _ in 0..<squarings { sum = try multiply(sum, sum) }
                return sum
            }
        }
        throw MathError.nonConvergence("High-precision exponential series did not converge")
    }
    func logarithm(_ a: BigInteger) throws -> BigInteger {
        guard a > .zero else { throw MathError.domain("High-precision real logarithm requires x > 0") }
        var reduced = a, roots = 0
        let lower = try divideInteger(one * BigInteger(4), 5), upper = try divideInteger(one * BigInteger(5), 4)
        while reduced < lower || reduced > upper {
            reduced = try squareRoot(reduced); roots += 1
            guard roots <= 32 else { throw MathError.nonConvergence("Logarithm argument reduction did not converge") }
        }
        let z = try divide(reduced - one, reduced + one), square = try multiply(z, z)
        var power = z, sum = z
        for n in 1...(digits * 3 + 128) {
            power = try multiply(power, square)
            let term = try divideInteger(power, Int64(2 * n + 1)); sum = sum + term
            if term.magnitude <= .one { return sum * (try BigInteger(2).power(roots + 1)) }
        }
        throw MathError.nonConvergence("High-precision logarithm series did not converge")
    }
    func arctangentSeries(_ a: BigInteger) throws -> BigInteger {
        let square = try multiply(a, a)
        var power = a, sum = a
        for n in 1...(digits * 4 + 128) {
            power = try multiply(power, square)
            let term = try divideInteger(power, Int64(2 * n + 1))
            sum = n % 2 == 1 ? sum - term : sum + term
            if term.magnitude <= .one { return sum }
        }
        throw MathError.nonConvergence("High-precision arctangent series did not converge")
    }
    func pi() throws -> BigInteger {
        let a = try arctangentSeries(divideInteger(one, 5)), b = try arctangentSeries(divideInteger(one, 239))
        return a * BigInteger(16) - b * BigInteger(4)
    }
    func arctangent(_ a: BigInteger, pi: BigInteger) throws -> BigInteger {
        if a.isNegative { return try -arctangent(-a, pi: pi) }
        if a > one { return try divideInteger(pi, 2) - arctangent(divide(one, a), pi: pi) }
        var reduced = a, doublings = 0
        while reduced > (try divideInteger(one, 4)) {
            reduced = try divide(reduced, one + squareRoot(one + multiply(reduced, reduced))); doublings += 1
        }
        return try arctangentSeries(reduced) * BigInteger(2).power(doublings)
    }
    func sineCosine(_ a: BigInteger, pi: BigInteger) throws -> (sin: BigInteger, cos: BigInteger) {
        guard a.magnitude <= integer(1_000_000) else { throw MathError.resourceLimit("High-precision trigonometry requires |radians| <= 1000000") }
        let fullTurn = pi * BigInteger(2)
        var x = try a.quotientAndRemainder(dividingBy: fullTurn).remainder
        if x > pi { x = x - fullTurn }; if x < -pi { x = x + fullTurn }
        let square = try multiply(x, x)
        var sinTerm = x, sinSum = x, cosTerm = one, cosSum = one
        for n in 1...(digits * 4 + 128) {
            sinTerm = try -divideInteger(multiply(sinTerm, square), Int64((2 * n) * (2 * n + 1)))
            cosTerm = try -divideInteger(multiply(cosTerm, square), Int64((2 * n - 1) * (2 * n)))
            sinSum = sinSum + sinTerm; cosSum = cosSum + cosTerm
            if sinTerm.magnitude <= .one && cosTerm.magnitude <= .one { return (sinSum, cosSum) }
        }
        throw MathError.nonConvergence("High-precision trigonometric series did not converge")
    }
}

private final class DecimalEvaluator {
    let engine: MathEngine
    let constants: [String: MathValue]
    let arithmetic: DecimalArithmetic
    let requestedDigits: Int
    var notes = Set<String>()
    var steps = 0
    var cachedPi: BigInteger?
    var globalBindings: [String: BigInteger] = [:]
    var definitionSources: [String: String] = [:]
    var definitions: [String: MathExpression] = [:]
    var resolvedDefinitions: [String: BigInteger] = [:]
    var resolvingDefinitions = Set<String>()
    init(engine: MathEngine, digits: Int, workingDigits: Int) throws {
        self.engine = engine; self.constants = MathEngine.canonicalBindings(engine.constants)
        requestedDigits = digits; arithmetic = try DecimalArithmetic(digits: workingDigits, requestedDigits: digits)
    }
    func pi() throws -> BigInteger {
        if let cachedPi { return cachedPi }
        let result = try arithmetic.pi(); cachedPi = result; return result
    }
    func value(_ binding: MathValue, name: String) throws -> BigInteger {
        switch binding {
        case .exact(let rational): return try arithmetic.from(rational)
        case .real(let real):
            guard real.isFinite else { throw MathError.domain("Nonfinite decimal binding") }
            notes.insert("Binding \(name) originated as binary64; extra displayed digits cannot recover lost input precision.")
            return try arithmetic.from(Rational(decimal: String(real)))
        case .regressionParameter(let parameter):
            notes.insert("Binding \(name) is a binary64 fitted coefficient; extra decimal places do not improve the fit's precision or statistical uncertainty.")
            return try arithmetic.from(Rational(decimal: String(parameter.estimate)))
        case .geometry(let angle) where angle.isAngle:
            notes.insert("Binding \(name) is a binary64 geometric angle measurement; extra decimal places do not improve its precision.")
            return try arithmetic.from(Rational(decimal: String(angle.measure.requireReal())))
        default: throw MathError.unsupported("High-precision evaluation currently requires real scalar bindings")
        }
    }
    func condition(_ expression: MathExpression, variables: [String: BigInteger], depth: Int) throws -> Bool {
        if case .symbol("true") = expression { return true }; if case .symbol("false") = expression { return false }
        if case .unary("not", let child) = expression { return try !condition(child, variables: variables, depth: depth + 1) }
        guard case .binary(let op, let lhs, let rhs) = expression else { throw MathError.domain("A Boolean condition is required") }
        if op == "and" { return try condition(lhs, variables: variables, depth: depth + 1) && condition(rhs, variables: variables, depth: depth + 1) }
        if op == "or" { return try condition(lhs, variables: variables, depth: depth + 1) || condition(rhs, variables: variables, depth: depth + 1) }
        let a = try evaluate(lhs, variables: variables, depth: depth + 1), b = try evaluate(rhs, variables: variables, depth: depth + 1)
        switch op { case "=": return a == b; case "!=": return a != b; case "<": return a < b; case ">": return a > b; case "<=": return a <= b; case ">=": return a >= b; default: throw MathError.domain("Unsupported decimal condition") }
    }
    func validateDomain(_ expression: MathExpression, variables: [String: BigInteger], depth: Int) throws {
        try Task.checkCancellation()
        guard depth <= 128 else { throw MathError.resourceLimit("High-precision domain checks exceed the nesting budget") }
        if case .list(let expressions) = expression {
            for value in expressions { try validateDomain(value, variables: variables, depth: depth + 1) }
        } else { _ = try evaluate(expression, variables: variables, depth: depth + 1) }
    }
    func evaluate(_ expression: MathExpression, variables: [String: BigInteger], depth: Int) throws -> BigInteger {
        steps += 1
        if steps == 1 || steps & 255 == 0 { try Task.checkCancellation() }
        guard steps <= 100_000, depth <= 128 else { throw MathError.resourceLimit("High-precision evaluation exceeded its work budget") }
        switch expression {
        case .number(let rational): return try arithmetic.from(rational)
        case .real(let real): return try value(.real(real), name: "literal")
        case .symbol(let originalName):
            let name = MathEngine.canonicalIdentifier(originalName)
            if let value = variables[name] { return value }
            if let source = definitionSources[name] {
                if let cached = resolvedDefinitions[name] { return cached }
                guard resolvingDefinitions.insert(name).inserted else { throw MathError.domain("Circular high-precision variable dependency at \(name)") }
                defer { resolvingDefinitions.remove(name) }
                let definition: MathExpression
                if let cached = definitions[name] { definition = cached }
                else {
                    do { definition = try engine.parse(source); definitions[name] = definition }
                    catch MathError.syntax(let message, let span) { throw MathError.syntax("Definition \(name): \(message)", span) }
                }
                let result = try evaluate(definition, variables: globalBindings, depth: depth + 1)
                resolvedDefinitions[name] = result
                return result
            }
            if let binding = constants[name] { return try value(binding, name: name) }
            if name == "pi" { return try pi() }; if name == "tau" { return try pi() * BigInteger(2) }; if name == "e" { return try arithmetic.exponential(arithmetic.one) }
            throw MathError.undefinedSymbol(name)
        case .unary(let op, let child):
            let x = try evaluate(child, variables: variables, depth: depth + 1)
            switch op {
            case "+": return x
            case "-": return -x
            case "%": return try arithmetic.divideInteger(x, 100)
            case "!":
                let division = try x.quotientAndRemainder(dividingBy: arithmetic.scale)
                guard division.remainder.isZero, let n = division.quotient.int64Value, n >= 0, n <= 10_000 else { throw MathError.domain("Decimal factorial needs an integer in 0...10000") }
                var result = BigInteger.one
                if n >= 2 { for i in 2...n { if i & 255 == 0 { try Task.checkCancellation() }; result = result * BigInteger(i) } }
                return result * arithmetic.scale
            default: throw MathError.unsupported("Unsupported high-precision unary operation")
            }
        case .binary(let op, let lhs, let rhs):
            let a = try evaluate(lhs, variables: variables, depth: depth + 1), b = try evaluate(rhs, variables: variables, depth: depth + 1)
            switch op {
            case "+": return a + b
            case "-": return a - b
            case "*": return try arithmetic.multiply(a, b)
            case "/": return try arithmetic.divide(a, b)
            case "^":
                let exponent = try b.quotientAndRemainder(dividingBy: arithmetic.scale)
                if exponent.remainder.isZero, let n = exponent.quotient.int64Value, n >= -100_000, n <= 100_000 { return try arithmetic.power(a, Int(n)) }
                if a.isZero && b > .zero { return .zero }
                guard a > .zero else { throw MathError.domain("A positive base is required for a noninteger real decimal power") }
                return try arithmetic.exponential(arithmetic.multiply(b, arithmetic.logarithm(a)))
            default: throw MathError.unsupported("High-precision result must be a real scalar")
            }
        case .piecewise(let branches, let otherwise):
            for branch in branches { if try condition(branch.condition, variables: variables, depth: depth + 1) { return try evaluate(branch.value, variables: variables, depth: depth + 1) } }
            if let otherwise { return try evaluate(otherwise, variables: variables, depth: depth + 1) }
            throw MathError.domain("No piecewise branch applies")
        case .call(let unnormalizedName, let originalArguments):
            var originalName = MathEngine.canonicalIdentifier(unnormalizedName), arguments = originalArguments
            let builtinOnly = originalName == "builtin"
            if builtinOnly {
                guard let first = arguments.first, case .symbol(let name) = first else { throw MathError.domain("builtin requires a function name") }
                originalName = MathEngine.canonicalIdentifier(name); arguments.removeFirst()
            }
            if originalName == "onDomain", !builtinOnly {
                guard arguments.count == 2 else { throw MathError.functionArity(originalName, expected: "source, value", actual: arguments.count) }
                try validateDomain(arguments[0], variables: variables, depth: depth + 1)
                return try evaluate(arguments[1], variables: variables, depth: depth + 1)
            }
            if originalName == "if", !builtinOnly {
                guard arguments.count == 3 else { throw MathError.functionArity(originalName, expected: "3", actual: arguments.count) }
                return try evaluate(condition(arguments[0], variables: variables, depth: depth + 1) ? arguments[1] : arguments[2], variables: variables, depth: depth + 1)
            }
            guard builtinOnly || engine.nativeFunctions[originalName] == nil else { throw MathError.unsupported("Native function \(originalName) has no arbitrary-decimal implementation; a same-named builtin cannot replace it") }
            if !builtinOnly, let function = engine.userFunctions[originalName] {
                guard function.parameters.count == arguments.count else { throw MathError.functionArity(originalName, expected: String(function.parameters.count), actual: arguments.count) }
                var local = globalBindings
                for (name, argument) in zip(function.parameters, arguments) { local[name] = try evaluate(argument, variables: variables, depth: depth + 1) }
                return try evaluate(function.expression, variables: local, depth: depth + 1)
            }
            let values = try arguments.map { try evaluate($0, variables: variables, depth: depth + 1) }
            if builtinOnly, values.isEmpty {
                switch originalName {
                case "pi": return try pi()
                case "tau": return try pi() * BigInteger(2)
                case "e": return try arithmetic.exponential(arithmetic.one)
                default: throw MathError.unsupported("This builtin constant is not a real arbitrary-decimal value")
                }
            }
            if !builtinOnly, let reference = engine.primeReference(originalName) {
                guard values.count == 1 else { throw MathError.functionArity(originalName, expected: "one argument", actual: values.count) }
                let function = try engine.functionDerivative(reference.name, order: reference.order)
                var local = globalBindings; local[function.parameter] = values[0]
                return try evaluate(function.expression, variables: local, depth: depth + 1)
            }
            let name = originalName.lowercased()
            if name.hasPrefix("log_"), values.count == 1 {
                let base = try arithmetic.from(Rational(decimal: String(name.dropFirst(4))))
                guard base > .zero, base != arithmetic.one else { throw MathError.domain("Logarithm base must be positive and unequal to 1") }
                return try arithmetic.divide(arithmetic.logarithm(values[0]), arithmetic.logarithm(base))
            }
            if name == "log", values.count == 2 {
                guard values[1] > .zero, values[1] != arithmetic.one else { throw MathError.domain("Logarithm base must be positive and unequal to 1") }
                return try arithmetic.divide(arithmetic.logarithm(values[0]), arithmetic.logarithm(values[1]))
            }
            guard values.count == 1 else { throw MathError.functionArity(originalName, expected: "1 (or log(value, base))", actual: values.count) }
            let x = values[0], one = arithmetic.one
            switch name {
            case "abs": return x.magnitude
            case "sqrt": return try arithmetic.squareRoot(x)
            case "exp": return try arithmetic.exponential(x)
            case "ln": return try arithmetic.logarithm(x)
            case "log", "log10": return try arithmetic.divide(arithmetic.logarithm(x), arithmetic.logarithm(arithmetic.integer(10)))
            case "log2": return try arithmetic.divide(arithmetic.logarithm(x), arithmetic.logarithm(arithmetic.integer(2)))
            case "sin", "cos", "tan", "sec", "csc", "cot":
                let pi = try pi(), angle = engine.angleMode == .degrees ? try arithmetic.divideInteger(arithmetic.multiply(x, pi), 180) : x
                let result = try arithmetic.sineCosine(angle, pi: pi)
                let threshold = try BigInteger(10).power(12)
                if ["tan", "sec"].contains(name), result.cos.magnitude <= threshold { throw MathError.domain("Trigonometric pole at the requested precision") }
                if ["csc", "cot"].contains(name), result.sin.magnitude <= threshold { throw MathError.domain("Trigonometric pole at the requested precision") }
                switch name { case "sin": return result.sin; case "cos": return result.cos; case "tan": return try arithmetic.divide(result.sin, result.cos); case "sec": return try arithmetic.divide(one, result.cos); case "csc": return try arithmetic.divide(one, result.sin); default: return try arithmetic.divide(result.cos, result.sin) }
            case "atan", "arctan", "asin", "arcsin", "acos", "arccos":
                let pi = try pi(), result: BigInteger
                if name == "atan" || name == "arctan" { result = try arithmetic.arctangent(x, pi: pi) }
                else {
                    guard x.magnitude <= one else { throw MathError.domain("Inverse sine/cosine requires x in [-1,1]") }
                    let sineInverse: BigInteger
                    if x == one { sineInverse = try arithmetic.divideInteger(pi, 2) }
                    else if x == -one { sineInverse = try -arithmetic.divideInteger(pi, 2) }
                    else { sineInverse = try arithmetic.arctangent(arithmetic.divide(x, arithmetic.squareRoot(one - arithmetic.multiply(x, x))), pi: pi) }
                    result = name == "acos" || name == "arccos" ? try arithmetic.divideInteger(pi, 2) - sineInverse : sineInverse
                }
                return engine.angleMode == .degrees ? try arithmetic.divide(result * BigInteger(180), pi) : result
            case "sinh", "cosh", "tanh":
                let positive = try arithmetic.exponential(x), negative = try arithmetic.exponential(-x)
                if name == "sinh" { return try arithmetic.divideInteger(positive - negative, 2) }
                if name == "cosh" { return try arithmetic.divideInteger(positive + negative, 2) }
                return try arithmetic.divide(positive - negative, positive + negative)
            case "degrees": return try arithmetic.divide(x * BigInteger(180), pi())
            case "radians": return try arithmetic.divideInteger(arithmetic.multiply(x, pi()), 180)
            case "floor", "ceil", "trunc", "round":
                let division = try x.quotientAndRemainder(dividingBy: one)
                var result = division.quotient
                if name == "round" { result = try arithmetic.quotient(x, one) }
                else if !division.remainder.isZero {
                    if name == "floor" && x.isNegative { result = result - .one }
                    if name == "ceil" && !x.isNegative { result = result + .one }
                }
                return result * one
            default: throw MathError.unsupported("\(originalName) has no arbitrary-decimal implementation; binary64 fallback is deliberately not used")
            }
        case .list: throw MathError.unsupported("High-precision evaluation returns one real scalar; evaluate list items individually")
        }
    }
}
