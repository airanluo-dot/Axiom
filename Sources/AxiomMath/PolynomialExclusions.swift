import Foundation

/// Restrictions are applied algebraically to candidates before this display
/// report is used. Two distinct exclusions may project to the same Double.
struct PolynomialExclusions {
    var coordinates: [(value: Double, exact: String?)] = []
    var complete: Bool
    var unresolved: [String] = []

    func attaching(to solution: EquationSolution) -> EquationSolution {
        var result = solution
        let ordered = coordinates.sorted {
            if $0.value == $1.value { return ($0.exact ?? "") < ($1.exact ?? "") }
            return $0.value < $1.value
        }
        result.excludedPoints = ordered.map(\.value)
        result.exactExcludedPoints = ordered.compactMap(\.exact)
        result.exclusionsAreComplete = complete
        if !ordered.isEmpty {
            result.notes.append("excludedPoints contains display coordinates. Different exclusions can share a coordinate. exactExcludedPoints is the exact subset.")
        }
        if !complete {
            result.notes.append("The original domain has not been fully enumerated. Unresolved exclusions cannot be inferred from the displayed coordinates.")
        }
        for condition in unresolved {
            result.notes.append("Original domain requires (\(condition)) != 0. Higher-degree exclusions are numerical estimates where bracketed.")
        }
        return result
    }
}

extension MathEngine {
    /// Collect only unconditional arithmetic restrictions. In particular,
    /// neither an unselected branch nor a bound variable's local condition
    /// can exclude an input from the surrounding equation.
    func denominatorPolynomials(_ expression: MathExpression, variable: String) throws -> [Polynomial] {
        try Task.checkCancellation()
        func inspect(_ child: MathExpression) throws -> [Polynomial] {
            try denominatorPolynomials(child, variable: variable)
        }
        func knownTruth(_ condition: MathExpression) -> Bool? {
            guard case .symbol(let raw) = condition else { return nil }
            let name = Self.canonicalIdentifier(raw)
            guard name != variable else { return nil }
            if let value = Self.canonicalBindings(constants)[name] {
                if case .boolean(let result) = value { return result }
                return nil
            }
            return name == "true" ? true : (name == "false" ? false : nil)
        }
        switch expression {
        case .binary(let operation, let a, let b):
            if operation == "~" { return [] }
            var conditions = try inspect(a)
            if operation == "and" || operation == "or" {
                if knownTruth(a) == (operation == "and") { conditions += try inspect(b) }
                return conditions
            }
            conditions += try inspect(b)
            let excluded: MathExpression?
            if operation == "/" { excluded = b }
            else if operation == "^", let power = try exactConstantRational(b, variable: variable), power <= 0 { excluded = a }
            else { excluded = nil }
            if let excluded, let form = try rationalPolynomial(excluded, variable: variable) { conditions.append(form.numerator) }
            return conditions
        case .unary(_, let child): return try inspect(child)
        case .piecewise(let branches, let otherwise):
            var conditions: [Polynomial] = []
            for branch in branches {
                conditions += try inspect(branch.condition)
                guard let chosen = knownTruth(branch.condition) else { return conditions }
                if chosen { return conditions + (try inspect(branch.value)) }
            }
            if let otherwise { conditions += try inspect(otherwise) }
            return conditions
        case .call(let rawName, let arguments):
            let name = Self.canonicalIdentifier(rawName)
            if name == "if", let condition = arguments.first {
                var conditions = try inspect(condition)
                guard let chosen = knownTruth(condition) else { return conditions }
                let index = chosen ? 1 : 2
                if arguments.indices.contains(index) { conditions += try inspect(arguments[index]) }
                return conditions
            }
            if name == "for" || name == "with" {
                return try stride(from: 2, to: arguments.count, by: 2).flatMap { try inspect(arguments[$0]) }
            }
            if name == "integral" || name == "derivative" ||
                (["sum", "product", "sequence"].contains(name) && (4...5).contains(arguments.count)) {
                return try arguments.dropFirst(2).flatMap(inspect)
            }
            return try arguments.flatMap(inspect)
        case .list(let elements): return try elements.flatMap(inspect)
        default: return []
        }
    }

    /// Canonical monic quadratics plus radical sign identify irrational
    /// conjugates. Rational roots use reduced values. Equality never depends
    /// on the requested numerical solver tolerance or on display projection.
    func polynomialExclusions(_ conditions: [Polynomial], variable: String, interval: ClosedRange<Double>,
                              tolerance: Double, originalFormKnown: Bool) throws -> PolynomialExclusions {
        var result = PolynomialExclusions(complete: originalFormKnown)
        let lower = try Rational(exactBinary64: interval.lowerBound)
        let upper = try Rational(exactBinary64: interval.upperBound)
        var seenExact = Set<String>(), seenConditions = Set<[Rational]>(), seenHigher = Set<[Rational]>()
        func rational(_ root: Rational) throws {
            guard lower <= root, root <= upper else { return }
            let name = root.description
            guard seenExact.insert(name).inserted else { return }
            result.coordinates.append((try representableRoot(root), name))
        }
        func lowDegree(_ c: [Rational]) throws {
            if c.count == 2 {
                try rational((-c[0]).divided(by: c[1]))
                return
            }
            let b = try c[1].divided(by: c[2]), constant = try c[0].divided(by: c[2])
            let d = b * b - 4 * constant
            guard d >= 0 else { return }
            let n = try d.numerator.squareRoot(), denominator = try d.denominator.squareRoot()
            if n.remainder.isZero && denominator.remainder.isZero {
                let radical = try Rational(n.root, denominator.root)
                try rational((-b - radical).divided(by: 2))
                if !radical.isZero { try rational((-b + radical).divided(by: 2)) }
                return
            }
            for sign in [-1, 1] {
                let lo = try compareQuadraticRoot(a: 1, b: b, discriminant: d, radicalSign: sign, to: lower)
                let hi = try compareQuadraticRoot(a: 1, b: b, discriminant: d, radicalSign: sign, to: upper)
                guard lo >= 0, hi <= 0 else { continue }
                let op = sign < 0 ? "-" : "+"
                let name = "(-(\(b)) \(op) builtin(sqrt,\(d)))/(2*(1))"
                guard seenExact.insert(name).inserted else { continue }
                // Reuse the outward projection only after membership. The
                // other root of this quadratic may be far outside binary64.
                var projection = MathEngine()
                projection.constants = ["b": .exact(b), "d": .exact(d)]
                let value = try projection.highPrecisionBinary64("(-b \(op) builtin(sqrt,d))/2")
                result.coordinates.append((value, name))
            }
        }
        for condition in conditions where condition.degree > 0 {
            try Task.checkCancellation()
            guard seenConditions.insert(condition.coefficients).inserted else { continue }
            if condition.degree <= 2 {
                try lowDegree(condition.coefficients)
                continue
            }
            // The locked native bridge verifies the product including all
            // multiplicities. Only one copy of each zero excludes an input.
            let factors = try RationalPolynomialFactorization.factor(condition.coefficients)
            for factor in factors.factors {
                try Task.checkCancellation()
                let c = factor.coefficients
                if c.count <= 3 {
                    try lowDegree(c)
                } else if seenHigher.insert(c).inserted {
                    if c.count <= 5, try factor.realRootCount() == 0 { continue }
                    let polynomial = Polynomial(c)
                    result.complete = false
                    result.unresolved.append(polynomial.expression(variable: variable).description)
                    let estimates = try bracketedExclusionCoordinates(polynomial, interval: interval, tolerance: tolerance)
                    result.coordinates += estimates.map { ($0, nil) }
                }
            }
        }
        return result
    }
}
