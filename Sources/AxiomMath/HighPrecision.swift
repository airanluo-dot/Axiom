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
    /// Exact rational provenance plus outward-rounded decimal enclosures. A
    /// rounded zero is never used as proof of equality, integrality or a pole.
    public func highPrecision(_ source: String, digits: Int = 50, bindings: [String: String] = [:], definitions: [String: String] = [:]) throws -> HighPrecisionResult {
        try Task.checkCancellation()
        guard (1...256).contains(digits) else { throw MathError.domain("High-precision decimal places must be in 1...256") }
        let expression = try parse(source)
        let exactBindings = try Self.canonicalBindings(bindings).mapValues { try Rational(decimal: $0) }
        let definitionSources = Self.canonicalBindings(definitions)
        var workingDigits = digits + 32
        var unresolved = "The propagated enclosure does not determine all requested decimal places"
        for _ in 0..<16 {
            try Task.checkCancellation()
            let evaluator = try DecimalEvaluator(engine: self, digits: digits, workingDigits: workingDigits)
            do {
                var local: [String: DecimalInterval] = [:]
                for (name, value) in exactBindings { local[name] = try evaluator.arithmetic.from(value) }
                evaluator.globalBindings = local
                evaluator.definitionSources = definitionSources
                let value = try evaluator.arithmetic.observe(evaluator.evaluate(expression, variables: local, depth: 0))
                if evaluator.arithmetic.requiredWorkingDigits <= workingDigits {
                    let decimal: String?
                    if let exact = value.exact { decimal = try exact.decimalString(places: digits) }
                    else {
                        let lower = try Rational(value.lower, evaluator.arithmetic.scale).decimalString(places: digits)
                        let upper = try Rational(value.upper, evaluator.arithmetic.scale).decimalString(places: digits)
                        decimal = lower == upper ? lower : nil
                    }
                    if let decimal {
                        return HighPrecisionResult(decimal: decimal, digits: digits, workingDigits: workingDigits,
                            method: "adaptive GMP rational intervals with MPFR outward-rounded elementary functions",
                            notes: ["The propagated real enclosure has one rounded value at every requested decimal place. Comparisons and domain decisions must be resolved before a result is returned. This certifies rounding for the represented inputs; it does not add precision to the supplied data."] + evaluator.notes.sorted())
                    }
                }
            } catch let uncertainty as DecimalPrecisionAmbiguity {
                unresolved = uncertainty.message
            } catch {
                if error is CancellationError { throw error }
                throw error
            }
            guard workingDigits < 12_000 else { break }
            workingDigits = min(12_000, max(workingDigits * 2, evaluator.arithmetic.requiredWorkingDigits + 8))
        }
        throw MathError.nonConvergence("High-precision evaluation remains indeterminate within 12000 working places: \(unresolved). A rounded approximation is not an exact comparison or a domain proof.")
    }
    public func evaluateHighPrecision(_ source: String, digits: Int = 50, bindings: [String: String] = [:], definitions: [String: String] = [:]) throws -> HighPrecisionResult {
        try highPrecision(source, digits: digits, bindings: bindings, definitions: definitions)
    }

    /// Correctly rounded binary64 projection of the same exact/interval real
    /// evaluator. Geometric normalization needs significant information even
    /// below 256 fractional places; a rounded decimal display is not a value
    /// conversion. Original argument domains and user-function scope remain
    /// those of highPrecision. Nonzero underflow and overflow are explicit.
    public func highPrecisionBinary64(_ source: String, bindings: [String: String] = [:], definitions: [String: String] = [:]) throws -> Double {
        try Task.checkCancellation()
        let expression = try parse(source)
        let exactBindings = try Self.canonicalBindings(bindings).mapValues { try Rational(decimal: $0) }
        let definitionSources = Self.canonicalBindings(definitions)
        var workingDigits = 64
        var unresolved = "The propagated enclosure does not determine one binary64 value"
        for _ in 0..<16 {
            try Task.checkCancellation()
            let evaluator = try DecimalEvaluator(engine: self, digits: 24, workingDigits: workingDigits)
            do {
                var local: [String: DecimalInterval] = [:]
                for (name, value) in exactBindings { local[name] = try evaluator.arithmetic.from(value) }
                evaluator.globalBindings = local
                evaluator.definitionSources = definitionSources
                let value = try evaluator.arithmetic.observe(evaluator.evaluate(expression, variables: local, depth: 0))
                if let exact = value.exact {
                    let result = try exact.roundedBinary64()
                    guard result.isFinite, result != 0 || exact.isZero else {
                        throw MathError.resourceLimit("The nonzero real result is outside the finite nonzero binary64 range")
                    }
                    return result
                }
                let lower = try Rational(value.lower, evaluator.arithmetic.scale).roundedBinary64()
                let upper = try Rational(value.upper, evaluator.arithmetic.scale).roundedBinary64()
                if lower == upper {
                    guard lower.isFinite else { throw MathError.resourceLimit("The real result overflows binary64") }
                    if lower != 0 { return lower }
                    if value.lower > .zero || value.upper < .zero {
                        throw MathError.resourceLimit("The nonzero real result underflows binary64")
                    }
                    // A tiny interval around zero cannot establish exact zero.
                    // In particular, do not erase a small normal component.
                    throw DecimalPrecisionAmbiguity(message: "The input is not proven zero; the enclosing endpoints merely round to zero")
                }
            } catch let uncertainty as DecimalPrecisionAmbiguity {
                unresolved = uncertainty.message
            }
            guard workingDigits < 12_000 else { break }
            workingDigits = min(12_000, max(workingDigits * 2, evaluator.arithmetic.requiredWorkingDigits + 8))
        }
        throw MathError.nonConvergence("Binary64 projection remains indeterminate within 12000 working places: \(unresolved)")
    }
}

private final class DecimalEvaluator {
    let engine: MathEngine
    let constants: [String: MathValue]
    let arithmetic: DecimalArithmetic
    var notes = Set<String>()
    var steps = 0
    var cachedPi: DecimalInterval?
    var globalBindings: [String: DecimalInterval] = [:]
    var definitionSources: [String: String] = [:]
    var definitions: [String: MathExpression] = [:]
    var resolvedDefinitions: [String: DecimalInterval] = [:]
    var resolvingDefinitions = Set<String>()
    init(engine: MathEngine, digits: Int, workingDigits: Int) throws {
        self.engine = engine; constants = MathEngine.canonicalBindings(engine.constants)
        arithmetic = try DecimalArithmetic(digits: workingDigits, requestedDigits: digits)
    }
    func pi() throws -> DecimalInterval {
        if let cachedPi { return cachedPi }
        let result = try arithmetic.pi(); cachedPi = result; return result
    }
    func value(_ binding: MathValue, name: String) throws -> DecimalInterval {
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
    func condition(_ expression: MathExpression, variables: [String: DecimalInterval], depth: Int) throws -> Bool {
        if case .symbol("true") = expression { return true }; if case .symbol("false") = expression { return false }
        if case .unary("not", let child) = expression { return try !condition(child, variables: variables, depth: depth + 1) }
        guard case .binary(let op, let lhs, let rhs) = expression else { throw MathError.domain("A Boolean condition is required") }
        if op == "and" { return try condition(lhs, variables: variables, depth: depth + 1) && condition(rhs, variables: variables, depth: depth + 1) }
        if op == "or" { return try condition(lhs, variables: variables, depth: depth + 1) || condition(rhs, variables: variables, depth: depth + 1) }
        let a = try evaluate(lhs, variables: variables, depth: depth + 1)
        // Evaluation above must still establish the common expression's domain.
        if lhs == rhs {
            switch op { case "=", "<=", ">=": return true; case "!=", "<", ">": return false; default: break }
        }
        let b = try evaluate(rhs, variables: variables, depth: depth + 1)
        return try arithmetic.compare(op, a, b)
    }
    func validateDomain(_ expression: MathExpression, variables: [String: DecimalInterval], depth: Int) throws {
        try Task.checkCancellation()
        guard depth <= 128 else { throw MathError.resourceLimit("High-precision domain checks exceed the nesting budget") }
        if case .list(let expressions) = expression {
            for value in expressions { try validateDomain(value, variables: variables, depth: depth + 1) }
        } else { _ = try evaluate(expression, variables: variables, depth: depth + 1) }
    }
    func evaluate(_ expression: MathExpression, variables: [String: DecimalInterval], depth: Int) throws -> DecimalInterval {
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
            if name == "pi" { return try pi() }
            if name == "tau" { return try arithmetic.multiplyInteger(pi(), 2) }
            if name == "e" { return try arithmetic.elementary("exp", arithmetic.one) }
            throw MathError.undefinedSymbol(name)
        case .unary(let op, let child):
            let x = try evaluate(child, variables: variables, depth: depth + 1)
            switch op {
            case "+": return x
            case "-": return try arithmetic.negate(x)
            case "%": return try arithmetic.divideInteger(x, 100)
            case "!":
                let n = try arithmetic.requireInteger(x)
                guard n >= 0, n <= 10_000 else { throw MathError.domain("Decimal factorial needs an integer in 0...10000") }
                var result = BigInteger.one
                if n >= 2 { for i in 2...n { if i & 255 == 0 { try Task.checkCancellation() }; result = result * BigInteger(i) } }
                return try arithmetic.exactIntegerValue(result)
            default: throw MathError.unsupported("Unsupported high-precision unary operation")
            }
        case .binary(let op, let lhs, let rhs):
            let a = try evaluate(lhs, variables: variables, depth: depth + 1)
            if op == "-", lhs == rhs { return arithmetic.zero }
            let b = try evaluate(rhs, variables: variables, depth: depth + 1)
            switch op {
            case "+": return try arithmetic.add(a, b)
            case "-": return try arithmetic.subtract(a, b)
            case "*": return try arithmetic.multiply(a, b)
            case "/":
                if lhs == rhs {
                    if try arithmetic.compare("=", a, arithmetic.zero) { throw MathError.divisionByZero }
                    return arithmetic.one
                }
                return try arithmetic.divide(a, b)
            case "^":
                if let n = arithmetic.exactInteger(b), (-100_000...100_000).contains(n) { return try arithmetic.power(a, Int(n)) }
                if a.exact?.isZero == true {
                    guard try arithmetic.compare(">", b, arithmetic.zero) else { throw MathError.domain("Zero to a nonpositive power is undefined") }
                    return arithmetic.zero
                }
                if let exact = a.exact, exact < 0 {
                    _ = try arithmetic.requireInteger(b)
                    throw MathError.resourceLimit("High-precision integer exponent is too large")
                }
                guard try arithmetic.compare(">", a, arithmetic.zero) else { throw MathError.domain("A positive base is required for a noninteger real decimal power") }
                return try arithmetic.elementary("exp", arithmetic.multiply(b, arithmetic.elementary("log", a)))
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
                case "tau": return try arithmetic.multiplyInteger(pi(), 2)
                case "e": return try arithmetic.elementary("exp", arithmetic.one)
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
            func logarithm(_ value: DecimalInterval, base: DecimalInterval) throws -> DecimalInterval {
                guard try arithmetic.compare(">", base, arithmetic.zero), try !arithmetic.compare("=", base, arithmetic.one) else { throw MathError.domain("Logarithm base must be positive and unequal to 1") }
                return try arithmetic.divide(arithmetic.elementary("log", value), arithmetic.elementary("log", base))
            }
            if name.hasPrefix("log_"), values.count == 1 {
                return try logarithm(values[0], base: arithmetic.from(Rational(decimal: String(name.dropFirst(4)))))
            }
            if name == "log", values.count == 2 { return try logarithm(values[0], base: values[1]) }
            if ["root", "nthroot"].contains(name) {
                guard values.count == 2 else { throw MathError.functionArity(originalName, expected: "2", actual: values.count) }
                let radicand = values[0], degree = values[1]
                if let n = arithmetic.exactInteger(degree) { return try arithmetic.root(radicand, degree: n) }
                if degree.exact?.isInteger == true { throw MathError.resourceLimit("High-precision integer root degree exceeds the supported range") }
                guard try !arithmetic.compare("=", degree, arithmetic.zero) else { throw MathError.domain("Zeroth root is undefined") }
                let exponent = try arithmetic.divide(arithmetic.one, degree)
                if let integer = arithmetic.exactInteger(exponent), (-100_000...100_000).contains(integer) {
                    return try arithmetic.power(radicand, Int(integer))
                }
                if try arithmetic.compare("<", radicand, arithmetic.zero) {
                    // A negative base requires proof of an odd integral degree;
                    // an enclosure merely touching an integer cannot supply it.
                    return try arithmetic.root(radicand, degree: arithmetic.requireInteger(degree))
                }
                if radicand.exact?.isZero == true {
                    guard try arithmetic.compare(">", degree, arithmetic.zero) else { throw MathError.domain("Zero to a negative root degree is undefined") }
                    return arithmetic.zero
                }
                return try arithmetic.elementary("exp", arithmetic.multiply(exponent, arithmetic.elementary("log", radicand)))
            }
            guard values.count == 1 else { throw MathError.functionArity(originalName, expected: "1 (or log(value, base))", actual: values.count) }
            let x = values[0]
            switch name {
            case "abs": return try arithmetic.absolute(x)
            case "sqrt": return try arithmetic.elementary("sqrt", x)
            case "cbrt": return try arithmetic.root(x, degree: 3)
            case "exp":
                guard try !arithmetic.compare(">", arithmetic.absolute(x), arithmetic.integer(10_000)) else { throw MathError.resourceLimit("High-precision exponential requires |x| <= 10000") }
                return try arithmetic.elementary("exp", x)
            case "ln": return try arithmetic.elementary("log", x)
            case "log", "log10": return try logarithm(x, base: arithmetic.integer(10))
            case "log2": return try logarithm(x, base: arithmetic.integer(2))
            case "sin", "cos", "tan", "sec", "csc", "cot":
                let angle = engine.angleMode == .degrees ? try arithmetic.divideInteger(arithmetic.multiply(x, pi()), 180) : x
                guard try !arithmetic.compare(">", arithmetic.absolute(angle), arithmetic.integer(1_000_000)) else { throw MathError.resourceLimit("High-precision trigonometry requires |radians| <= 1000000") }
                let sine = try arithmetic.elementary("sin", angle), cosine = try arithmetic.elementary("cos", angle)
                if ["tan", "sec"].contains(name), cosine.exact?.isZero == true { throw MathError.domain("Trigonometric pole") }
                if ["csc", "cot"].contains(name), sine.exact?.isZero == true { throw MathError.domain("Trigonometric pole") }
                switch name {
                case "sin": return sine
                case "cos": return cosine
                case "tan": return try arithmetic.divide(sine, cosine)
                case "sec": return try arithmetic.divide(arithmetic.one, cosine)
                case "csc": return try arithmetic.divide(arithmetic.one, sine)
                default: return try arithmetic.divide(cosine, sine)
                }
            case "atan", "arctan", "asin", "arcsin", "acos", "arccos":
                let operation = ["atan", "arctan"].contains(name) ? "atan" : ["asin", "arcsin"].contains(name) ? "asin" : "acos"
                let result = try arithmetic.elementary(operation, x)
                return engine.angleMode == .degrees ? try arithmetic.divide(arithmetic.multiplyInteger(result, 180), pi()) : result
            case "sinh", "cosh", "tanh", "sech", "csch", "coth": return try arithmetic.elementary(name, x)
            case "asinh", "arcsinh": return try arithmetic.elementary("asinh", x)
            case "acosh", "arccosh": return try arithmetic.elementary("acosh", x)
            case "atanh", "arctanh": return try arithmetic.elementary("atanh", x)
            case "asech":
                guard try arithmetic.compare(">", x, arithmetic.zero), try arithmetic.compare("<=", x, arithmetic.one) else { throw MathError.domain("Inverse hyperbolic secant requires 0 < x <= 1") }
                return try arithmetic.elementary("acosh", arithmetic.divide(arithmetic.one, x))
            case "acsch": return try arithmetic.elementary("asinh", arithmetic.divide(arithmetic.one, x))
            case "acoth": return try arithmetic.elementary("atanh", arithmetic.divide(arithmetic.one, x))
            case "degrees": return try arithmetic.divide(arithmetic.multiplyInteger(x, 180), pi())
            case "radians": return try arithmetic.divideInteger(arithmetic.multiply(x, pi()), 180)
            case "floor", "ceil", "trunc", "round": return try arithmetic.rounded(x, operation: name)
            default: throw MathError.unsupported("\(originalName) has no arbitrary-decimal implementation; binary64 fallback is deliberately not used")
            }
        case .list: throw MathError.unsupported("High-precision evaluation returns one real scalar; evaluate list items individually")
        }
    }
}
