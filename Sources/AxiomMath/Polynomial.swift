import Foundation

struct Polynomial: Sendable {
    var coefficients: [Rational]
    init(_ coefficients: [Rational]) {
        var values = coefficients
        while values.count > 1 && values.last!.isZero { values.removeLast() }
        self.coefficients = values.isEmpty ? [0] : values
    }
    var degree: Int { coefficients.count - 1 }
    var isZero: Bool { degree == 0 && coefficients[0].isZero }
    static let zero = Polynomial([0])
    static let one = Polynomial([1])
    static let variable = Polynomial([0, 1])
    static prefix func - (value: Polynomial) -> Polynomial { Polynomial(value.coefficients.map { -$0 }) }
    static func + (a: Polynomial, b: Polynomial) -> Polynomial {
        let count = max(a.coefficients.count, b.coefficients.count)
        var result: [Rational] = []
        result.reserveCapacity(count)
        for index in 0..<count {
            let left: Rational = index < a.coefficients.count ? a.coefficients[index] : Rational(0)
            let right: Rational = index < b.coefficients.count ? b.coefficients[index] : Rational(0)
            result.append(left + right)
        }
        return Polynomial(result)
    }
    static func - (a: Polynomial, b: Polynomial) -> Polynomial { a + (-b) }
    static func * (a: Polynomial, b: Polynomial) -> Polynomial {
        var result = Array(repeating: Rational(0), count: a.degree + b.degree + 1)
        for i in a.coefficients.indices { for j in b.coefficients.indices { result[i + j] = result[i + j] + a.coefficients[i] * b.coefficients[j] } }
        return Polynomial(result)
    }
    func power(_ n: Int) throws -> Polynomial {
        try Task.checkCancellation()
        guard n >= 0, degree * n <= 64 else { throw MathError.resourceLimit("Polynomial degree exceeds 64") }
        // Only already-typed scalar rational coefficients enter SymEngine.
        // Original-expression restrictions stay in rationalPolynomial/solver;
        // no user functions or domain guards are reinterpreted by its parser.
        return Polynomial(try NativePolynomial.power(coefficients, exponent: n))
    }
    func value(at x: Double) throws -> Double { try coefficients.reversed().reduce(0) { try $0 * x + $1.binary64() } }
    func value(at x: Rational) -> Rational { coefficients.reversed().reduce(0) { $0 * x + $1 } }
    var derivative: Polynomial {
        if degree == 0 { return .zero }
        return Polynomial((1...degree).map { coefficients[$0] * Rational(Int64($0)) })
    }
    func expression(variable: String) -> MathExpression {
        var terms: [MathExpression] = []
        for power in coefficients.indices.reversed() where !coefficients[power].isZero {
            let coefficient = MathExpression.number(coefficients[power])
            if power == 0 { terms.append(coefficient) }
            else {
                let term: MathExpression = power == 1 ? .symbol(variable) : .binary("^", .symbol(variable), .number(Rational(Int64(power))))
                terms.append(coefficients[power] == 1 ? term : .binary("*", coefficient, term))
            }
        }
        guard let first = terms.first else { return .number(0) }
        return terms.dropFirst().reduce(first) { .binary("+", $0, $1) }
    }
    func dividedByLinearRoot(_ root: Rational) -> Polynomial {
        guard degree > 0 else { return self }
        var result = Array(repeating: Rational(0), count: degree)
        result[degree - 1] = coefficients[degree]
        if degree > 1 { for index in stride(from: degree - 2, through: 0, by: -1) { result[index] = coefficients[index + 1] + root * result[index + 1] } }
        return Polynomial(result)
    }
    func divided(by divisor: Polynomial) throws -> (quotient: Polynomial, remainder: Polynomial) {
        guard !divisor.isZero else { throw MathError.divisionByZero }
        if degree < divisor.degree { return (.zero, self) }
        var remainder = self, quotient = Array(repeating: Rational(0), count: degree - divisor.degree + 1)
        while !remainder.isZero && remainder.degree >= divisor.degree {
            try Task.checkCancellation()
            let shift = remainder.degree - divisor.degree
            let factor = try remainder.coefficients.last!.divided(by: divisor.coefficients.last!)
            quotient[shift] = factor
            let subtract = Polynomial(Array(repeating: Rational(0), count: shift) + divisor.coefficients.map { $0 * factor })
            remainder = remainder - subtract
        }
        return (Polynomial(quotient), remainder)
    }
    static func gcd(_ a: Polynomial, _ b: Polynomial) throws -> Polynomial {
        var x = a, y = b
        while !y.isZero { try Task.checkCancellation(); let remainder = try x.divided(by: y).remainder; x = y; y = remainder }
        guard !x.isZero else { return .zero }
        let leading = x.coefficients.last!
        return Polynomial(try x.coefficients.map { try $0.divided(by: leading) })
    }
}

extension MathEngine {
    /// A bounded exact constant recognizer. It does not simplify variable
    /// expressions such as x/x into constants, or evaluate a user function to
    /// guess an exponent. Undefined constant arithmetic remains unrecognized.
    func exactConstantRational(_ expression: MathExpression, variable: String? = nil, depth: Int = 0) throws -> Rational? {
        try Task.checkCancellation()
        guard depth <= 128 else { throw MathError.resourceLimit("Constant arithmetic nesting exceeds 128 levels") }
        switch expression {
        case .number(let value): return value
        case .symbol(let rawName):
            let name = Self.canonicalIdentifier(rawName)
            guard name != variable, case .exact(let value)? = Self.canonicalBindings(constants)[name] else { return nil }
            return value
        case .unary(let operation, let child) where operation == "+" || operation == "-":
            guard let value = try exactConstantRational(child, variable: variable, depth: depth + 1) else { return nil }
            return operation == "-" ? -value : value
        case .binary(let operation, let a, let b) where ["+", "-", "*", "/", "^"].contains(operation):
            guard let left = try exactConstantRational(a, variable: variable, depth: depth + 1),
                  let right = try exactConstantRational(b, variable: variable, depth: depth + 1) else { return nil }
            switch operation {
            case "+": return left + right
            case "-": return left - right
            case "*": return left * right
            case "/":
                guard !right.isZero else { return nil }
                return try left.divided(by: right)
            case "^":
                guard right.isInteger, let exponent = right.numerator.int64Value, (-64...64).contains(exponent),
                      !left.isZero || exponent > 0 else { return nil }
                return try left.power(Int(exponent))
            default: return nil
            }
        default: return nil
        }
    }

    func polynomial(_ expression: MathExpression, variable: String) throws -> Polynomial? {
        guard let rational = try rationalPolynomial(expression, variable: variable), rational.denominator.degree == 0, !rational.denominator.isZero else { return nil }
        return Polynomial(try rational.numerator.coefficients.map { try $0.divided(by: rational.denominator.coefficients[0]) })
    }
    func rationalPolynomial(_ expression: MathExpression, variable: String, depth: Int = 0) throws -> (numerator: Polynomial, denominator: Polynomial)? {
        guard depth <= 128 else { throw MathError.resourceLimit("Polynomial nesting exceeds 128 levels") }
        switch expression {
        case .number(let value): return (Polynomial([value]), .one)
        case .symbol(let rawName):
            let name = Self.canonicalIdentifier(rawName)
            if name == variable { return (.variable, .one) }
            if let binding = Self.canonicalBindings(constants)[name], case .exact(let value) = binding { return (Polynomial([value]), .one) }
            return nil
        case .unary("-", let child):
            guard let value = try rationalPolynomial(child, variable: variable, depth: depth + 1) else { return nil }
            return (-value.numerator, value.denominator)
        case .unary("+", let child): return try rationalPolynomial(child, variable: variable, depth: depth + 1)
        case .binary(let op, let a, let b):
            guard let left = try rationalPolynomial(a, variable: variable, depth: depth + 1) else { return nil }
            if op == "^", let value = try exactConstantRational(b, variable: variable), value.isInteger,
               let exponent = value.numerator.int64Value, (-100_000...100_000).contains(exponent) {
                if abs(exponent) > 64 {
                    // The degree budget concerns powers of the variable.
                    // A pure constant coefficient follows ordinary exact
                    // arithmetic, including the existing 100000-digit limit.
                    guard let constant = try exactConstantRational(a, variable: variable) else { return nil }
                    if constant.isZero && exponent < 0 { return (.one, .zero) }
                    let coefficient = try constant.power(Int(exponent))
                    _ = try checked(.exact(coefficient))
                    return (Polynomial([coefficient]), .one)
                }
                if exponent == 0 {
                    // The solver separately retains all original zero-base and
                    // denominator exclusions. An everywhere-zero/undefined base
                    // makes this whole expression undefined, including 0^0.
                    return left.numerator.isZero || left.denominator.isZero ? (.one, .zero) : (.one, .one)
                }
                let power = Int(abs(exponent))
                return exponent > 0 ? (try left.numerator.power(power), try left.denominator.power(power)) : (try left.denominator.power(power), try left.numerator.power(power))
            }
            guard let right = try rationalPolynomial(b, variable: variable, depth: depth + 1) else { return nil }
            guard left.numerator.degree + right.denominator.degree <= 64, right.numerator.degree + left.denominator.degree <= 64, left.denominator.degree + right.denominator.degree <= 64 else { throw MathError.resourceLimit("Polynomial degree exceeds 64") }
            switch op {
            case "+": return (left.numerator * right.denominator + right.numerator * left.denominator, left.denominator * right.denominator)
            case "-": return (left.numerator * right.denominator - right.numerator * left.denominator, left.denominator * right.denominator)
            case "*": return (left.numerator * right.numerator, left.denominator * right.denominator)
            case "/": return (left.numerator * right.denominator, left.denominator * right.numerator)
            default: return nil
            }
        default: return nil
        }
    }

    /// Factors a univariate rational polynomial using the native FLINT backend.
    /// The original variable bindings and domain restrictions remain Axiom's.
    public func factor(_ source: String, variable rawVariable: String = "x") throws -> MathExpression {
        let variable = Self.canonicalIdentifier(rawVariable)
        let expression = try parse(source)
        guard let polynomial = try polynomial(expression, variable: variable) else { throw MathError.unsupported("Rational polynomial factorization requires a polynomial in \(variable)") }
        if polynomial.degree == 0 { return expression }
        let factorization = try NativePolynomial.factor(polynomial.coefficients)
        var factors: [MathExpression] = []
        if factorization.content != 1 { factors.append(.number(factorization.content)) }
        for factor in factorization.factors {
            let expression = Polynomial(factor.coefficients).expression(variable: variable)
            factors.append(factor.multiplicity == 1 ? expression
                           : .binary("^", expression, .number(Rational(Int64(factor.multiplicity)))))
        }
        guard let first = factors.first else { throw MathError.nonConvergence("Native factorization returned no nonconstant factors") }
        let result = try simplify(factors.dropFirst().reduce(first) { .binary("*", $0, $1) })
        let restrictions = try algebraicDomainRestrictions(expression)
        if let first = restrictions.first {
            let condition = restrictions.dropFirst().reduce(first) { MathExpression.binary("and", $0, $1) }
            return .piecewise([(condition, result)], otherwise: nil)
        }
        return result
    }
    func algebraicDomainRestrictions(_ expression: MathExpression) throws -> [MathExpression] {
        try Task.checkCancellation()
        switch expression {
        case .binary(let operation, let left, let right):
            var conditions = try algebraicDomainRestrictions(left) + algebraicDomainRestrictions(right)
            if operation == "/" { conditions.append(.binary("!=", right, .number(0))) }
            if operation == "^", let exponent = try exactConstantRational(right), exponent <= 0 { conditions.append(.binary("!=", left, .number(0))) }
            return conditions
        case .unary(_, let value): return try algebraicDomainRestrictions(value)
        case .call(_, let arguments), .list(let arguments): return try arguments.flatMap { try algebraicDomainRestrictions($0) }
        default: return []
        }
    }
    func rationalRoot(_ polynomial: Polynomial) throws -> Rational? {
        if polynomial.coefficients[0].isZero { return 0 }
        if polynomial.degree == 1 { return try (-polynomial.coefficients[0]).divided(by: polynomial.coefficients[1]) }
        var commonDenominator = BigInteger.one
        for coefficient in polynomial.coefficients { commonDenominator = try (commonDenominator * coefficient.denominator).quotientAndRemainder(dividingBy: BigInteger.gcd(commonDenominator, coefficient.denominator)).quotient }
        let first = try (polynomial.coefficients[0].numerator * commonDenominator).quotientAndRemainder(dividingBy: polynomial.coefficients[0].denominator).quotient
        let lastCoefficient = polynomial.coefficients.last!
        let last = try (lastCoefficient.numerator * commonDenominator).quotientAndRemainder(dividingBy: lastCoefficient.denominator).quotient
        guard let constant = first.magnitude.int64Value, let leading = last.magnitude.int64Value, constant <= 1_000_000, leading <= 1_000_000 else { return nil }
        func divisors(_ n: Int64) -> [Int64] {
            var result: [Int64] = []; var divisor: Int64 = 1
            while divisor <= n / divisor { if n % divisor == 0 { result.append(divisor); if divisor != n / divisor { result.append(n / divisor) } }; divisor += 1 }
            return result.sorted()
        }
        for numerator in divisors(constant) {
            for denominator in divisors(leading) {
                try Task.checkCancellation()
                let candidate = try Rational(BigInteger(numerator), BigInteger(denominator))
                if polynomial.value(at: candidate).isZero { return candidate }
                if polynomial.value(at: -candidate).isZero { return -candidate }
            }
        }
        return nil
    }
}
