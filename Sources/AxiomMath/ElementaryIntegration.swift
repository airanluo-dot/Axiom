import Foundation

extension MathEngine {
    /// Polynomial division followed by the elementary real primitive for a
    /// linear or quadratic denominator. Original exclusions are attached by
    /// integrateSymbolically, including exclusions lost by exact cancellation.
    func rationalAntiderivative(_ expression: MathExpression, variable: String) throws -> MathExpression? {
        guard let form = try rationalPolynomial(expression, variable: variable) else { return nil }
        guard !form.denominator.isZero else { throw MathError.divisionByZero }
        var numerator = form.numerator, denominator = form.denominator
        if denominator.degree > 2 {
            let common = try Polynomial.gcd(numerator, denominator)
            if common.degree > 0 {
                numerator = try numerator.divided(by: common).quotient
                denominator = try denominator.divided(by: common).quotient
            }
        }
        guard denominator.degree <= 2 else { return nil }
        let division = try numerator.divided(by: denominator)
        let polynomialPart = try integratedPolynomial(division.quotient, variable: variable)
        if division.remainder.isZero { return polynomialPart }
        let q = denominator.expression(variable: variable)
        let logarithm = MathExpression.call("ln", [.call("abs", [q])])
        if denominator.degree == 1 {
            let scale = try division.remainder.coefficients[0].divided(by: denominator.coefficients[1])
            return .binary("+", polynomialPart, .binary("*", .number(scale), logarithm))
        }
        let a = denominator.coefficients[2], b = denominator.coefficients[1], c = denominator.coefficients[0]
        let linear = division.remainder.degree == 1 ? division.remainder.coefficients[1] : Rational(0)
        let logarithmScale = try linear.divided(by: Rational(2) * a)
        let remainderScale = division.remainder.coefficients[0] - logarithmScale * b
        var terms = [polynomialPart]
        if !logarithmScale.isZero { terms.append(.binary("*", .number(logarithmScale), logarithm)) }
        if !remainderScale.isZero {
            let discriminant = Rational(4) * a * c - b * b
            let shifted = MathExpression.binary("+", .binary("*", .number(Rational(2) * a), .symbol(variable)), .number(b))
            let primitive: MathExpression
            if discriminant > 0 {
                let root = MathExpression.call("sqrt", [.number(discriminant)])
                let argument = MathExpression.binary("/", shifted, root)
                let radians = MathExpression.binary("*", integrationAngleFactor, .call("atan", [argument]))
                primitive = .binary("*", .binary("/", .number(2), root), radians)
            } else if discriminant.isZero {
                primitive = .binary("/", .number(-2), shifted)
            } else {
                let root = MathExpression.call("sqrt", [.number(-discriminant)])
                let ratio = MathExpression.binary("/", .binary("-", shifted, root), .binary("+", shifted, root))
                primitive = .binary("/", .call("ln", [.call("abs", [ratio])]), root)
            }
            terms.append(.binary("*", .number(remainderScale), primitive))
        }
        return terms.dropFirst().reduce(terms[0]) { .binary("+", $0, $1) }
    }

    /// Matches f(u)u' using exact polynomial proportionality or an identical
    /// derivative tree. No sample-based equality or guessed substitution is used.
    func elementaryAntiderivative(_ expression: MathExpression, variable: String, remaining: inout Int) throws -> MathExpression? {
        let factors = try integrationFactors(expression, remaining: &remaining)
        guard factors.count <= 128 else { throw MathError.resourceLimit("Elementary integration has more than 128 product factors") }
        for index in factors.indices {
            remaining -= 1
            guard remaining > 0 else { throw MathError.resourceLimit("Elementary integration exceeded its expression budget") }
            let otherFactors = factors.enumerated().filter { $0.offset != index }.map(\.element)
            let multiplier = productExpression(otherFactors)
            var kernels: [IntegrationKernel] = []
            if let kernel = try integrationKernel(factors[index]) { kernels.append(kernel) }
            if case .binary("/", .number(1), .call("sqrt", let arguments)) = factors[index], arguments.count == 1 {
                kernels.append(IntegrationKernel(inner: arguments[0], primitive: .binary("*", .number(2), .call("sqrt", arguments))))
            }
            for kernel in kernels {
                let innerDerivative: MathExpression
                do { innerDerivative = try derivative(kernel.inner, variable: variable) }
                catch MathError.unsupported { continue }
                if let ratio = try integrationConstantRatio(multiplier, innerDerivative, variable: variable) {
                    return .binary("*", ratio, kernel.primitive)
                }
            }
        }
        // Repeated integration by parts terminates for a polynomial times an
        // exponential with a nonzero rational linear slope: Q' + aQ = P.
        for index in factors.indices {
            guard case .call("exp", let arguments) = factors[index], arguments.count == 1,
                  let inner = try polynomial(arguments[0], variable: variable), inner.degree == 1 else { continue }
            let multiplier = productExpression(factors.enumerated().filter { $0.offset != index }.map(\.element))
            guard let p = try polynomial(multiplier, variable: variable), p.degree <= 16 else { continue }
            let slope = inner.coefficients[1]
            var coefficients = Array(repeating: Rational(0), count: p.degree + 1)
            for degree in stride(from: p.degree, through: 0, by: -1) {
                let next = degree < p.degree ? coefficients[degree + 1] * Rational(Int64(degree + 1)) : Rational(0)
                coefficients[degree] = try (p.coefficients[degree] - next).divided(by: slope)
            }
            return .binary("*", factors[index], Polynomial(coefficients).expression(variable: variable))
        }
        return nil
    }

    private var integrationAngleFactor: MathExpression {
        angleMode == .degrees ? .binary("/", .call("builtin", [.symbol("pi")]), .number(180)) : .number(1)
    }

    private func integrationConstantRatio(_ a: MathExpression, _ b: MathExpression, variable: String) throws -> MathExpression? {
        let left = try simplify(a), right = try simplify(b)
        if right.isZero { return nil }
        if left == right { return .number(1) }
        if let a = try rationalPolynomial(left, variable: variable), let b = try rationalPolynomial(right, variable: variable),
           !a.denominator.isZero, !b.denominator.isZero, !b.numerator.isZero,
           a.numerator.degree + b.denominator.degree <= 64, a.denominator.degree + b.numerator.degree <= 64 {
            let p = a.numerator * b.denominator, q = a.denominator * b.numerator
            if p.isZero { return .number(0) }
            if p.degree == q.degree {
                let ratio = try p.coefficients.last!.divided(by: q.coefficients.last!)
                if zip(p.coefficients, q.coefficients).allSatisfy({ $0 == ratio * $1 }) { return .number(ratio) }
            }
        }
        var budget = 1000
        let aFactors = try integrationFactors(left, remaining: &budget), bFactors = try integrationFactors(right, remaining: &budget)
        let aDependent = aFactors.filter { $0.symbols.contains(variable) }, bDependent = bFactors.filter { $0.symbols.contains(variable) }
        if aDependent == bDependent {
            let numerator = productExpression(aFactors.filter { !$0.symbols.contains(variable) })
            let denominator = productExpression(bFactors.filter { !$0.symbols.contains(variable) })
            if let nonzero = try? evaluate(denominator).requireReal(), nonzero != 0 {
                return .binary("/", numerator, denominator)
            }
        }
        return nil
    }

    private func integrationKernel(_ expression: MathExpression) throws -> IntegrationKernel? {
        let two = MathExpression.number(2), angle = integrationAngleFactor
        if case .call(let rawName, let arguments) = expression, arguments.count == 1 {
            let name = rawName.lowercased(), u = arguments[0]
            let primitive: MathExpression
            switch name {
            case "sin": primitive = .binary("/", .unary("-", .call("cos", [u])), angle)
            case "cos": primitive = .binary("/", .call("sin", [u]), angle)
            case "tan": primitive = .binary("/", .unary("-", .call("ln", [.call("abs", [.call("cos", [u])])])), angle)
            case "cot": primitive = .binary("/", .call("ln", [.call("abs", [.call("sin", [u])])]), angle)
            case "sec":
                let sum = MathExpression.binary("+", .call("sec", [u]), .call("tan", [u]))
                primitive = .binary("/", .call("ln", [.call("abs", [sum])]), angle)
            case "csc":
                let sum = MathExpression.binary("+", .call("csc", [u]), .call("cot", [u]))
                primitive = .binary("/", .unary("-", .call("ln", [.call("abs", [sum])])), angle)
            case "exp": primitive = .call("exp", [u])
            case "sinh": primitive = .call("cosh", [u])
            case "cosh": primitive = .call("sinh", [u])
            case "tanh": primitive = .call("ln", [.call("cosh", [u])])
            case "coth": primitive = .call("ln", [.call("abs", [.call("sinh", [u])])])
            case "ln": primitive = .binary("-", .binary("*", u, expression), u)
            default: return nil
            }
            return IntegrationKernel(inner: u, primitive: primitive)
        }
        if case .binary("^", let base, let exponent) = expression, case .number(let power) = try simplify(exponent) {
            if case .call(let name, let arguments) = base, arguments.count == 1, power == 2 || power == -2 {
                let u = arguments[0], primitive: MathExpression?
                switch (name, power) {
                case ("sec", 2), ("cos", -2): primitive = .binary("/", .call("tan", [u]), angle)
                case ("csc", 2), ("sin", -2): primitive = .binary("/", .unary("-", .call("cot", [u])), angle)
                case ("sech", 2), ("cosh", -2): primitive = .call("tanh", [u])
                case ("csch", 2), ("sinh", -2): primitive = .unary("-", .call("coth", [u]))
                default: primitive = nil
                }
                if let primitive { return IntegrationKernel(inner: u, primitive: primitive) }
            }
            let primitive: MathExpression
            if power == -1 { primitive = .call("ln", [.call("abs", [base])]) }
            else { let next = MathExpression.number(power + 1); primitive = .binary("/", .binary("^", base, next), next) }
            return IntegrationKernel(inner: base, primitive: primitive)
        }
        if case .binary("/", .number(1), let denominator) = expression {
            if case .call("sqrt", let arguments) = denominator, arguments.count == 1,
               case .binary(let operation, .number(1), .binary("^", let u, .number(2))) = arguments[0] {
                if operation == "-" { return IntegrationKernel(inner: u, primitive: .binary("*", angle, .call("asin", [u]))) }
                if operation == "+" { return IntegrationKernel(inner: u, primitive: .call("asinh", [u])) }
            }
            if case .binary("+", .number(1), .binary("^", let u, .number(2))) = denominator {
                return IntegrationKernel(inner: u, primitive: .binary("*", angle, .call("atan", [u])))
            }
            if case .binary("^", let base, .number(2)) = denominator, case .call(let name, let arguments) = base,
               ["cos", "sin", "cosh", "sinh"].contains(name), arguments.count == 1 {
                return try integrationKernel(.binary("^", base, .number(-2)))
            }
            if case .call("sqrt", let arguments) = denominator, arguments.count == 1 {
                let u = arguments[0]
                return IntegrationKernel(inner: u, primitive: .binary("*", two, .call("sqrt", [u])))
            }
            return IntegrationKernel(inner: denominator, primitive: .call("ln", [.call("abs", [denominator])]))
        }
        return nil
    }
}

private struct IntegrationKernel {
    let inner: MathExpression
    let primitive: MathExpression
}

// Shared by the elementary rules and the finite partial-fraction fallback.
func integratedPolynomial(_ polynomial: Polynomial, variable: String) throws -> MathExpression {
    var coefficients = [Rational(0)]
    for (degree, coefficient) in polynomial.coefficients.enumerated() {
        coefficients.append(try coefficient.divided(by: Rational(Int64(degree + 1))))
    }
    return Polynomial(coefficients).expression(variable: variable)
}

private func integrationFactors(_ expression: MathExpression, remaining: inout Int) throws -> [MathExpression] {
    remaining -= 1
    guard remaining > 0 else { throw MathError.resourceLimit("Elementary integration exceeded its expression budget") }
    if case .binary("*", let left, let right) = expression {
        return try integrationFactors(left, remaining: &remaining) + integrationFactors(right, remaining: &remaining)
    }
    if case .binary("/", let numerator, let denominator) = expression {
        return try integrationFactors(numerator, remaining: &remaining) + [.binary("/", .number(1), denominator)]
    }
    return [expression]
}

private func productExpression(_ factors: [MathExpression]) -> MathExpression {
    factors.reduce(MathExpression.number(1)) { .binary("*", $0, $1) }
}
