import Foundation

extension MathEngine {
    /// Finite QQ(x) fallback after the established elementary rules. Native
    /// factorization verifies the denominator product; exact matrix elimination
    /// determines the coefficients, then their identity is verified again.
    func partialFractionAntiderivative(_ expression: MathExpression, variable: String,
                                      remaining: inout Int) throws -> MathExpression? {
        try Task.checkCancellation()
        guard let form = try rationalPolynomial(expression, variable: variable) else { return nil }
        guard !form.denominator.isZero else { throw MathError.divisionByZero }
        var numerator = form.numerator, denominator = form.denominator
        let common = try Polynomial.gcd(numerator, denominator)
        if common.degree > 0 {
            let n = try numerator.divided(by: common), d = try denominator.divided(by: common)
            guard n.remainder.isZero, d.remainder.isZero else {
                throw MathError.nonConvergence("Exact rational integration reduction did not divide its operands")
            }
            numerator = n.quotient; denominator = d.quotient
        }
        let division = try numerator.divided(by: denominator)
        let polynomialPart = try integratedPolynomial(division.quotient, variable: variable)
        if division.remainder.isZero { return polynomialPart }
        guard denominator.degree > 2 else {
            return try rationalAntiderivative(expression, variable: variable)
        }
        let factorization = try NativePolynomial.factor(denominator.coefficients)
        guard factorization.factors.allSatisfy({ (2...3).contains($0.coefficients.count) }) else {
            // No formula for a higher irreducible factor is guessed.
            return nil
        }
        let degree = denominator.degree
        guard (1...64).contains(degree) else {
            throw MathError.resourceLimit("Rational partial fractions exceed degree 64")
        }
        var work = MatrixWorkBudget()
        var basis: [Polynomial] = [], terms: [PartialFractionTerm] = []
        for factor in factorization.factors {
            let q = Polynomial(factor.coefficients)
            for power in 1...factor.multiplicity {
                try Task.checkCancellation()
                remaining -= 1
                guard remaining > 0 else { throw MathError.resourceLimit("Rational integration exceeded its expression budget") }
                let divided = try denominator.divided(by: q.power(power))
                guard divided.remainder.isZero else {
                    throw MathError.nonConvergence("A verified rational factor did not divide the original denominator")
                }
                let offset = basis.count
                for exponent in 0..<q.degree {
                    let value = Polynomial(Array(repeating: Rational(0), count: exponent) + divided.quotient.coefficients)
                    guard value.degree < degree else {
                        throw MathError.nonConvergence("Partial-fraction coefficient basis has an invalid degree")
                    }
                    basis.append(Polynomial(try value.coefficients.map { try work.check($0) }))
                }
                terms.append(PartialFractionTerm(denominator: q, power: power, coefficientOffset: offset))
            }
        }
        guard basis.count == degree else {
            throw MathError.nonConvergence("The verified denominator factors do not span the proper fraction")
        }
        let rows: [[MathValue]] = try (0..<degree).map { row in
            var values: [MathValue] = try basis.map { polynomial in
                let coefficient = row < polynomial.coefficients.count ? polynomial.coefficients[row] : Rational(0)
                return .exact(try work.check(coefficient))
            }
            let rhs = row < division.remainder.coefficients.count ? division.remainder.coefficients[row] : Rational(0)
            values.append(.exact(try work.check(rhs)))
            return values
        }
        let reduction = try MathMatrix(rows).reducedRowEchelonExactly()
        guard reduction.rank == degree, reduction.pivotColumns == Array(0..<degree) else {
            throw MathError.nonConvergence("Exact partial-fraction coefficients are not uniquely determined")
        }
        let coefficients: [Rational] = try (0..<degree).map { row in
            guard case .exact(let coefficient) = reduction.matrix[row, degree] else {
                throw MathError.nonConvergence("Exact partial-fraction elimination returned a nonrational coefficient")
            }
            return try work.check(coefficient)
        }
        var reconstructed = Polynomial.zero
        for (index, polynomial) in basis.enumerated() {
            try Task.checkCancellation()
            let scaled = Polynomial(try polynomial.coefficients.map { try work.check($0 * coefficients[index]) })
            reconstructed = reconstructed + scaled
            reconstructed = Polynomial(try reconstructed.coefficients.map { try work.check($0) })
        }
        guard reconstructed.coefficients == division.remainder.coefficients else {
            throw MathError.nonConvergence("The partial-fraction identity failed exact coefficient verification")
        }

        var primitives = [polynomialPart]
        for term in terms {
            try Task.checkCancellation()
            let count = term.denominator.degree
            let values = Array(coefficients[term.coefficientOffset..<(term.coefficientOffset + count)])
            if values.allSatisfy(\.isZero) { continue }
            primitives.append(try partialFractionPrimitive(term, coefficients: values, variable: variable,
                                                           remaining: &remaining, work: &work))
        }
        return primitives.dropFirst().reduce(primitives[0]) { .binary("+", $0, $1) }
    }

    private func partialFractionPrimitive(_ term: PartialFractionTerm, coefficients: [Rational],
                                          variable: String, remaining: inout Int,
                                          work: inout MatrixWorkBudget) throws -> MathExpression {
        let polynomial = term.denominator
        let q = polynomial.expression(variable: variable)
        let exponent = Rational(Int64(1 - term.power))
        let logarithm = MathExpression.call("ln", [.call("abs", [q])])
        if polynomial.degree == 1 {
            let a = polynomial.coefficients[1]
            if term.power == 1 {
                return .binary("*", .number(try work.check(coefficients[0].divided(by: a))), logarithm)
            }
            let divisor = try work.check(a * exponent)
            let coefficient = try work.check(coefficients[0].divided(by: divisor))
            return .binary("*", .number(coefficient), .binary("^", q, .number(exponent)))
        }

        let a = polynomial.coefficients[2], b = polynomial.coefficients[1], c = polynomial.coefficients[0]
        let derivativeScale = try work.check(coefficients[1].divided(by: Rational(2) * a))
        let remainderScale = try work.check(coefficients[0] - derivativeScale * b)
        var primitives: [MathExpression] = []
        if !derivativeScale.isZero {
            if term.power == 1 {
                primitives.append(.binary("*", .number(derivativeScale), logarithm))
            } else {
                let scale = try work.check(derivativeScale.divided(by: exponent))
                primitives.append(.binary("*", .number(scale), .binary("^", q, .number(exponent))))
            }
        }
        if !remainderScale.isZero {
            let discriminant = try work.check(Rational(4) * a * c - b * b)
            guard !discriminant.isZero else {
                throw MathError.nonConvergence("A verified irreducible quadratic unexpectedly has a repeated root")
            }
            let shifted = Polynomial([b, Rational(2) * a])
            // This exact identity proves the repeated-quadratic reduction:
            // 4*a*q - (q')^2 = 4*a*c-b^2. Both signs are supported.
            let identity = polynomial * Polynomial([Rational(4) * a]) - shifted * shifted
            guard identity.coefficients == [discriminant] else {
                throw MathError.nonConvergence("The quadratic primitive reduction failed its exact identity")
            }
            guard var primitive = try rationalAntiderivative(.binary("/", .number(1), q), variable: variable) else {
                throw MathError.nonConvergence("The existing quadratic primitive rule rejected a verified factor")
            }
            if term.power > 1 {
                for power in 2...term.power {
                    try Task.checkCancellation()
                    remaining -= 1
                    guard remaining > 0 else { throw MathError.resourceLimit("Rational integration exceeded its expression budget") }
                    let divisor = try work.check(Rational(Int64(power - 1)) * discriminant)
                    let coefficient = try work.check((Rational(2) * a * Rational(Int64(2 * power - 3))).divided(by: divisor))
                    let denominator = MathExpression.binary("*", .number(divisor),
                        .binary("^", q, .number(Rational(Int64(power - 1)))))
                    let rationalPart = MathExpression.binary("/", shifted.expression(variable: variable), denominator)
                    primitive = .binary("+", rationalPart, .binary("*", .number(coefficient), primitive))
                }
            }
            primitives.append(.binary("*", .number(remainderScale), primitive))
        }
        return primitives.dropFirst().reduce(primitives.first ?? .number(0)) { .binary("+", $0, $1) }
    }
}

private struct PartialFractionTerm {
    let denominator: Polynomial
    let power: Int
    let coefficientOffset: Int
}
