import Foundation

/// One-sided limits always follow increasing graph coordinates. A missing
/// side has no real branch in this model. Only proved limits are emitted.
public struct GraphVerticalAsymptote: Codable, Equatable, Sendable {
    public let x: Double
    public let exactX: String
    public let locationIsApproximate: Bool
    public let leftLimit: LimitClassification?
    public let rightLimit: LimitClassification?
    public let poleOrder: Int?
    public let method: String
}

/// Coordinate in Q or in one real quadratic extension. The sign belongs to
/// the square root, never to a rounded display coordinate. Distinct quadratic
/// conjugates, rational roots, and poles can all project onto the same Double.
private struct GraphCoordinate {
    let center: Rational
    let square: Rational
    let positive: Bool

    init(_ center: Rational, square: Rational = 0, positive: Bool = true) {
        self.center = center
        self.square = square
        self.positive = positive
    }

    var exact: String {
        if square.isZero { return center.description }
        let term = "builtin(sqrt,\(square))"
        if center.isZero { return positive ? term : "-" + term }
        return "(\(center) \(positive ? "+" : "-") \(term))"
    }

    func projection(in interval: ClosedRange<Rational>? = nil) throws -> Double? {
        if square.isZero {
            if let interval, !interval.contains(center) { return nil }
            return try representableRoot(center)
        }
        // The shared projector compares endpoints algebraically and handles
        // cancellation in h ± sqrt(q). Restrict to the chosen conjugate.
        let lower = interval?.lowerBound ?? center - (1 + square)
        let upper = interval?.upperBound ?? center + (1 + square)
        let lo = positive ? max(center, lower) : lower
        let hi = positive ? upper : min(center, upper)
        guard lo <= hi else { return nil }
        return try projectedIrrationalQuadraticRoots(a: 1, b: -2 * center,
            discriminant: 4 * square, lower: lo, upper: hi).first?.root
    }

    func differs(from value: Double) throws -> Bool {
        if !square.isZero { return true }
        return try Rational(exactBinary64: value) != center
    }
}

private struct GraphRoot {
    let coordinate: GraphCoordinate
    let x: Double
    let factor: Polynomial
    let multiplicity: Int

    /// Exact remainder in the basis (1, sqrt(q)), at the selected conjugate.
    private func value(_ polynomial: Polynomial) throws -> (a: Rational, b: Rational) {
        try Task.checkCancellation()
        if factor.degree == 1 { return (polynomial.value(at: coordinate.center), 0) }
        let c = try polynomial.divided(by: factor).remainder.coefficients
        let slope: Rational = c.count == 2 ? c[1] : 0
        return (c[0] + slope * coordinate.center, coordinate.positive ? slope : -slope)
    }

    func sign(_ polynomial: Polynomial) throws -> Int {
        let (a, b) = try value(polynomial)
        if b.isZero { return a.isZero ? 0 : (a > 0 ? 1 : -1) }
        if a.isZero || (a > 0) == (b > 0) { return b > 0 ? 1 : -1 }
        // Only square after the two signs have been distinguished.
        let difference = a * a - b * b * coordinate.square
        return difference.isZero ? 0 : ((difference > 0) == (a > 0) ? 1 : -1)
    }

    /// Sign of P immediately to the right of this root of P. A monic linear
    /// factor grows through zero. A monic quadratic falls at its left root.
    func rightSign(_ polynomial: Polynomial) throws -> Int {
        var quotient = polynomial
        for _ in 0..<multiplicity {
            let division = try quotient.divided(by: factor)
            guard division.remainder.isZero else { throw MathError.nonConvergence("Graph root factor failed exact division") }
            quotient = division.quotient
        }
        let leading = try sign(quotient)
        guard leading != 0 else { throw MathError.nonConvergence("Graph root multiplicity failed exact verification") }
        return factor.degree == 2 && !coordinate.positive && !multiplicity.isMultiple(of: 2) ? -leading : leading
    }

    func quotient(_ numerator: Polynomial, _ denominator: Polynomial) throws -> GraphCoordinate {
        let (a, b) = try value(numerator)
        let (c, d) = try value(denominator)
        let q = coordinate.square, norm = c * c - d * d * q
        let center = try (a * c - b * d * q).divided(by: norm)
        let coefficient = try (b * c - a * d).divided(by: norm)
        return .init(center, square: coefficient * coefficient * q, positive: coefficient >= 0)
    }
}

/// Exact real cardinality is global. Only the linear and quadratic locations
/// in the closed search interval are projected. Higher irreducible factors
/// may provide a count without any claim about individual locations.
struct GraphRootSet {
    fileprivate var roots: [GraphRoot] = []
    private(set) var realCount: Int? = 0
    private(set) var allFactorsLocated = true

    init(_ polynomial: Polynomial, interval: ClosedRange<Double>) throws {
        try Task.checkCancellation()
        guard polynomial.degree > 0 else { return }
        let bounds = try Rational(exactBinary64: interval.lowerBound)...Rational(exactBinary64: interval.upperBound)
        func add(_ coordinate: GraphCoordinate, factor: Polynomial, multiplicity: Int) throws {
            realCount? += 1
            if let x = try coordinate.projection(in: bounds) {
                roots.append(.init(coordinate: coordinate, x: x, factor: factor, multiplicity: multiplicity))
            }
        }
        func linear(_ x: Rational, _ multiplicity: Int) throws {
            try add(.init(x), factor: Polynomial([-x, 1]), multiplicity: multiplicity)
        }
        func lowDegree(_ c: [Rational], _ multiplicity: Int) throws {
            if c.count == 2 {
                try linear((-c[0]).divided(by: c[1]), multiplicity)
                return
            }
            let center = try (-c[1]).divided(by: 2 * c[2])
            let square = try center * center - c[0].divided(by: c[2])
            guard square >= 0 else { return }
            if square.isZero {
                try linear(center, 2 * multiplicity)
                return
            }
            let n = try square.numerator.squareRoot(), d = try square.denominator.squareRoot()
            if n.remainder.isZero, d.remainder.isZero {
                let offset = try Rational(n.root, d.root)
                try linear(center - offset, multiplicity)
                try linear(center + offset, multiplicity)
                return
            }
            let factor = Polynomial([center * center - square, -2 * center, 1])
            for sign in [false, true] {
                try add(.init(center, square: square, positive: sign), factor: factor, multiplicity: multiplicity)
            }
        }
        if polynomial.degree <= 2 {
            try lowDegree(polynomial.coefficients, 1)
        } else {
            let decomposition = try RationalPolynomialFactorization.factor(polynomial.coefficients)
            for factor in decomposition.factors {
                try Task.checkCancellation()
                if factor.coefficients.count <= 3 {
                    try lowDegree(factor.coefficients, factor.multiplicity)
                } else if factor.coefficients.count <= 5 {
                    let count = try factor.realRootCount()
                    realCount? += count
                    if count > 0 { allFactorsLocated = false }
                } else {
                    realCount = nil
                    allFactorsLocated = false
                }
            }
        }
        roots.sort { $0.x < $1.x }
    }

    func verticalAsymptotes(numerator: Polynomial, denominator: Polynomial) throws -> [GraphVerticalAsymptote] {
        try roots.map { root in
            let right = try root.sign(numerator) * root.rightSign(denominator)
            guard right != 0 else { throw MathError.nonConvergence("A reduced pole has a vanishing numerator") }
            let left = root.multiplicity.isMultiple(of: 2) ? right : -right
            return GraphVerticalAsymptote(x: root.x, exactX: root.coordinate.exact,
                locationIsApproximate: try root.coordinate.differs(from: root.x),
                leftLimit: left > 0 ? .positiveInfinity : .negativeInfinity,
                rightLimit: right > 0 ? .positiveInfinity : .negativeInfinity,
                poleOrder: root.multiplicity,
                method: "Exact GCD reduction and the sign of the remaining factors determine each one-sided pole limit.")
        }
    }
}

package struct RationalGraphContact {
    package let x: Double
    package let y: Double
    package let exactX: String
    package let exactY: String
    package let locationIsApproximate: Bool
    package let order: Int
    package let increasingOnRight: Bool
}

extension MathEngine {
    /// The derivative is (N'D - ND') / D² wherever the original formula
    /// is defined. An m-fold zero of its numerator gives contact order m+1.
    /// Every original eager restriction is tested before deciding the sign.
    package func rationalGraphContacts(_ expression: MathExpression, variable: String,
        interval: ClosedRange<Double>) throws -> (contacts: [RationalGraphContact], allFactorsLocated: Bool) {
        guard let form = try rationalPolynomial(expression, variable: variable), !form.denominator.isZero
            else { return ([], false) }
        let common = try Polynomial.gcd(form.numerator, form.denominator)
        let n = try form.numerator.divided(by: common).quotient
        let d = try form.denominator.divided(by: common).quotient
        guard n.degree + d.degree <= 65 else { return ([], false) }
        let derivative = n.derivative * d - n * d.derivative
        let exclusions = try denominatorPolynomials(expression, variable: variable)
        let candidates = try GraphRootSet(derivative, interval: interval)
        var result: [RationalGraphContact] = []
        for root in candidates.roots {
            try Task.checkCancellation()
            guard try root.sign(d) != 0, try !exclusions.contains(where: { try root.sign($0) == 0 }) else { continue }
            let value = try root.quotient(n, d)
            if root.coordinate.square.isZero {
                let verified = try evaluate(expression, bindings: [variable: .exact(root.coordinate.center)])
                guard case .exact(let exactValue) = verified, exactValue == value.center else {
                    throw MathError.nonConvergence("Rational contact failed exact substitution into the original expression")
                }
            }
            guard let y = try value.projection() else { continue }
            result.append(.init(x: root.x, y: y, exactX: root.coordinate.exact, exactY: value.exact,
                locationIsApproximate: try root.coordinate.differs(from: root.x) || value.differs(from: y),
                order: root.multiplicity + 1, increasingOnRight: try root.rightSign(derivative) > 0))
        }
        return (result, candidates.allFactorsLocated)
    }
}
