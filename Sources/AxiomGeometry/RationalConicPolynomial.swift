import Foundation
import AxiomMath

/// Exact coefficients for degree-two incidence predicates. Numerical root
/// refinement is a separate operation and cannot certify a common component.
struct RationalConicPolynomial {
    /// A*x² + B*x*y + C*y² + D*x + E*y + F.
    let coefficients: [Rational]

    init(_ coefficients: [Rational]) throws {
        guard coefficients.count == 6, coefficients.prefix(3).contains(where: { !$0.isZero }) else {
            throw GeometryError.invalid("A conic needs six coefficients and a nonzero quadratic part.")
        }
        guard coefficients.allSatisfy({ $0.numerator.description.utf8.count <= 4096 && $0.denominator.description.utf8.count <= 4096 }) else {
            throw MathError.resourceLimit("Exact conic predicates permit at most 4096 decimal bytes per input integer.")
        }
        self.coefficients = coefficients
    }

    init?(_ conic: GeometryConic) throws {
        try conic.validate()
        func q(_ value: Double) throws -> Rational { try Rational(exactBinary64: value) }
        switch conic {
        case .quadratic(let a, let b, let c, let d, let e, let f):
            try self.init([a,b,c,d,e,f].map(q))
        case .ellipse(let center, let a, let b, let rotation):
            guard rotation == 0 else { return nil }
            try self.init(centerX: q(center.x), centerY: q(center.y),
                          xSquared: Rational(1).divided(by: q(a) * q(a)),
                          ySquared: Rational(1).divided(by: q(b) * q(b)), constant: -1)
        case .hyperbola(let center, let a, let b, let rotation):
            guard rotation == 0 else { return nil }
            try self.init(centerX: q(center.x), centerY: q(center.y),
                          xSquared: Rational(1).divided(by: q(a) * q(a)),
                          ySquared: Rational(-1).divided(by: q(b) * q(b)), constant: -1)
        case .parabola(let vertex, let p, let rotation):
            guard rotation == 0 else { return nil }
            let x = try q(vertex.x), y = try q(vertex.y), focal = try q(p)
            try self.init([0, 0, 1, -4 * focal, -2 * y, y * y + 4 * focal * x])
        }
    }

    init?(_ object: MathGeometryObject) throws {
        func q(_ value: MathValue) throws -> Rational {
            if case .exact(let result) = value { return result }
            return try Rational(exactBinary64: value.requireReal())
        }
        switch object.kind {
        case .conic: try self.init(object.parameters.map(q))
        case .ellipse, .hyperbola:
            guard try q(object.parameters[2]).isZero else { return nil }
            let x = try q(object.points[0].x), y = try q(object.points[0].y)
            let a = try q(object.parameters[0]), b = try q(object.parameters[1])
            try self.init(centerX: x, centerY: y, xSquared: Rational(1).divided(by: a * a),
                          ySquared: Rational(Int64(object.kind == .ellipse ? 1 : -1)).divided(by: b * b), constant: -1)
        case .parabola:
            guard try q(object.parameters[1]).isZero else { return nil }
            let x = try q(object.points[0].x), y = try q(object.points[0].y), p = try q(object.parameters[0])
            try self.init([0, 0, 1, -4 * p, -2 * y, y * y + 4 * p * x])
        default: return nil
        }
    }

    init(centerX x: Rational, centerY y: Rational, xSquared a: Rational, ySquared c: Rational, constant: Rational) throws {
        try self.init([a, 0, c, -2 * a * x, -2 * c * y, a * x * x + c * y * y + constant])
    }

    func value(x: Rational, y: Rational) -> Rational {
        let c = coefficients
        return (c[0] * x + c[1] * y + c[3]) * x + (c[2] * y + c[4]) * y + c[5]
    }
    func yCoefficients(at x: Rational) -> [Rational] {
        let c = coefficients
        return [(c[0] * x + c[3]) * x + c[5], c[1] * x + c[4], c[2]]
    }
    func swappingAxes() throws -> Self {
        let c = coefficients
        return try Self([c[2],c[1],c[0],c[4],c[3],c[5]])
    }
    func isProportional(to other: Self) -> Bool {
        guard let index = coefficients.firstIndex(where: { !$0.isZero }), !other.coefficients[index].isZero else { return false }
        return coefficients.indices.allSatisfy { coefficients[$0] * other.coefficients[index] == other.coefficients[$0] * coefficients[index] }
    }
    var isDegenerate: Bool {
        let c = coefficients
        return (4*c[0]*c[2]*c[5] + c[1]*c[3]*c[4] - c[0]*c[4]*c[4] - c[2]*c[3]*c[3] - c[5]*c[1]*c[1]).isZero
    }

    /// nil denotes a positive-dimensional real locus; [] and a singleton are
    /// finite. Signs and equalities use the original rational coefficients.
    func finiteLocus() throws -> [(x: Rational, y: Rational)]? {
        let c = coefficients, determinant = 4*c[0]*c[2] - c[1]*c[1]
        if determinant < 0 { return nil }
        if determinant > 0 {
            let x = try (c[1]*c[4] - 2*c[2]*c[3]).divided(by: determinant)
            let y = try (c[1]*c[3] - 2*c[0]*c[4]).divided(by: determinant)
            let shifted = try c[5] + (c[3]*x + c[4]*y).divided(by: 2)
            if shifted.isZero { return [(x, y)] }
            return (shifted > 0) == (c[0] > 0) ? [] : nil
        }
        if c[0].isZero { return try swappingAxes().finiteRankOneLocus() }
        return try finiteRankOneLocus()
    }
    private func finiteRankOneLocus() throws -> [(x: Rational, y: Rational)]? {
        let c = coefficients
        guard !c[0].isZero else { throw GeometryError.invalid("A rank-one quadratic needs a nonzero diagonal coefficient.") }
        let linear = try c[4] - (c[1]*c[3]).divided(by: 2*c[0])
        if !linear.isZero { return nil }
        let shifted = try c[5] - (c[3]*c[3]).divided(by: 4*c[0])
        return shifted.isZero || (shifted > 0) != (c[0] > 0) ? nil : []
    }

    static func resultant(_ first: Self, _ second: Self) throws -> [Rational] {
        try Task.checkCancellation()
        let p = first.coefficients, q = second.coefficients
        let a = [p[2]], b = [p[4],p[1]], c = [p[5],p[3],p[0]]
        let d = [q[2]], e = [q[4],q[1]], f = [q[5],q[3],q[0]]
        let pDegree = !p[2].isZero ? 2 : (b.contains { !$0.isZero } ? 1 : 0)
        let qDegree = !q[2].isZero ? 2 : (e.contains { !$0.isZero } ? 1 : 0)
        if pDegree == 0 { return c }
        if qDegree == 0 { return f }
        if pDegree == 1 && qDegree == 1 { return subtract(multiply(b,f), multiply(c,e)) }
        let afcd = subtract(multiply(a,f), multiply(c,d))
        let aebd = subtract(multiply(a,e), multiply(b,d))
        let bfce = subtract(multiply(b,f), multiply(c,e))
        return subtract(multiply(afcd,afcd), multiply(aebd,bfce))
    }
    private static func multiply(_ a: [Rational], _ b: [Rational]) -> [Rational] {
        var result = Array(repeating: Rational(0), count: a.count + b.count - 1)
        for i in a.indices { for j in b.indices { result[i+j] = result[i+j] + a[i]*b[j] } }
        return result
    }
    private static func subtract(_ a: [Rational], _ b: [Rational]) -> [Rational] {
        (0..<max(a.count,b.count)).map { (a.indices.contains($0) ? a[$0] : 0) - (b.indices.contains($0) ? b[$0] : 0) }
    }

    /// Clear rational denominators and common content before power-of-two
    /// scaling. For example 1/3, 2/3, 1 becomes 1, 2, 3 without rounded ratios.
    /// A general numerical fallback may proceed only if it represents the
    /// original quadratic exactly up to one nonzero common factor.
    func binary64CoefficientsPreservingRatios() throws -> [Double] {
        var denominator = BigInteger.one
        for q in coefficients {
            try Task.checkCancellation()
            let factor = BigInteger.gcd(denominator, q.denominator)
            denominator = try denominator.quotientAndRemainder(dividingBy: factor).quotient * q.denominator
        }
        var integers = try coefficients.map { q in
            try q.numerator * denominator.quotientAndRemainder(dividingBy: q.denominator).quotient
        }
        let content = integers.reduce(BigInteger.zero, BigInteger.gcd)
        integers = try integers.map { try $0.quotientAndRemainder(dividingBy: content).quotient }
        let digits = integers.map(\.decimalDigitCount).max() ?? 1
        guard digits <= 4096 else { throw MathError.resourceLimit("Canonical conic coefficients exceed the exact projection work limit.") }
        // Decimal digits only provide a bounded initial estimate. Decide the
        // final shift with exact GMP integers: an extra shift can erase a
        // smallest coefficient even when the full binary64 span represents it.
        var shift = max(0, Int(ceil(Double(digits) * log2(10.0))) - 1022)
        let largest = integers.map(\.magnitude).max() ?? .zero
        let greatestInteger = try BigInteger(2).power(1024) - BigInteger(2).power(971)
        var limit = try greatestInteger * BigInteger(2).power(shift)
        while shift > 0 {
            try Task.checkCancellation()
            let half = try limit.quotientAndRemainder(dividingBy: 2).quotient
            guard largest <= half else { break }
            limit = half
            shift -= 1
        }
        while largest > limit {
            try Task.checkCancellation()
            limit = limit * 2
            shift += 1
        }
        let scale = try BigInteger(2).power(shift)
        return try integers.map { integer in
            let original = try Rational(integer, scale), projected = try original.roundedBinary64()
            guard projected.isFinite, try Rational(exactBinary64: projected) == original else {
                throw MathError.nonConvergence("The general conic's exact coefficient ratios cannot be represented by the numerical intersection backend; no coincident, empty, or finite result was inferred from rounded coefficients.")
            }
            return projected
        }
    }
}

public extension GeometryOperations {
    /// A projection for numerical intersection, distinct from approximate
    /// display/render conversion. Unsupported rotated parameterizations keep
    /// their existing numerical path; exact quadratics retain every ratio.
    static func certifiedQuadraticProjection(of object: MathGeometryObject) throws -> GeometryConic? {
        guard let polynomial = try RationalConicPolynomial(object) else { return nil }
        let c = try polynomial.binary64CoefficientsPreservingRatios()
        return .quadratic(a: c[0], b: c[1], c: c[2], d: c[3], e: c[4], f: c[5])
    }
}
