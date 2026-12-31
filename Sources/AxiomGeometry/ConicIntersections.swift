import Foundation
import AxiomMath
import AxiomNumerics

public struct ConicIntersectionResult: Codable, Sendable {
    public let points: [GeometryPoint]
    public let maximumNormalizedResidual: Double
    public let tolerance: Double
    public let method: String
    public let notes: [String]
}

public extension GeometryOperations {
    /// Intersects real conics using both coordinate resultants, back-substitution, and
    /// validation against the original equations. An infinite common component is an error.
    static func conicIntersections(_ first: GeometryConic, _ second: GeometryConic, tolerance: Double = 1e-10) throws -> ConicIntersectionResult {
        try first.validate(); try second.validate()
        guard tolerance > 0, tolerance < 1, tolerance.isFinite else { throw GeometryError.invalid("Intersection tolerance must lie strictly between zero and one.") }
        let a = try ConicPolynomial(first.coefficients), b = try ConicPolynomial(second.coefficients)
        if let points = try ElementaryIntersections.evaluate(.conic(first), .conic(second)) {
            let residual = points.map { max(a.residual($0),b.residual($0)) }.max() ?? 0
            return ConicIntersectionResult(points: points, maximumNormalizedResidual: residual, tolerance: tolerance,
                method: "Exact rational conic reductions and incidence, with native factor and Sturm predicates where needed, and certified MPFR coordinate projection",
                notes: ["The shared exact reduction determines cardinality and path membership before coordinate projection; tolerance does not merge its distinct points."])
        }
        if let finite = try a.exact.finiteLocus() { return try exactFiniteConicResult(finite, first: a, second: b, tolerance: tolerance) }
        if let finite = try b.exact.finiteLocus() { return try exactFiniteConicResult(finite, first: a, second: b, tolerance: tolerance) }
        if a.isProportional(to: b) { throw GeometryError.nonUniqueIntersection }
        let swappedA = try a.swappingAxes(), swappedB = try b.swappingAxes()
        let resultants = try [RationalConicPolynomial.resultant(a.exact,b.exact), RationalConicPolynomial.resultant(swappedA.exact,swappedB.exact)]
        // For non-proportional real quadratics a common polynomial factor is
        // a real line. Empty/singleton loci were handled above. Only an exact
        // zero resultant may establish an infinite common component.
        if resultants.contains(where: { $0.allSatisfy(\.isZero) }) { throw GeometryError.nonUniqueIntersection }
        for firstLine in try a.degenerateLineFactors() { for secondLine in try b.degenerateLineFactors() {
            let exact = firstLine == secondLine
            let close = abs(firstLine.a - secondLine.a) <= 32 * Double.ulpOfOne && abs(firstLine.b - secondLine.b) <= 32 * Double.ulpOfOne && abs(firstLine.c - secondLine.c) <= 32 * Double.ulpOfOne * max(1, max(abs(firstLine.c), abs(secondLine.c)))
            if exact || close { throw GeometryError.invalid("The conics nearly share a line component; their finite intersections cannot be separated reliably at binary64 precision.") }
        } }
        var candidates: [GeometryPoint] = []
        for swap in [false, true] {
            let p = swap ? swappedA : a, q = swap ? swappedB : b
            let resultant = try ConicPolynomial.projectResultant(resultants[swap ? 1 : 0])
            let roots = try LowDegreePolynomial.realRoots(resultant, tolerance: min(tolerance * 0.01, 1e-13))
            for x in roots {
                let pY = p.yCoefficients(at: x), qY = q.yCoefficients(at: x)
                let pScale = pY.map(abs).max() ?? 0, qScale = qY.map(abs).max() ?? 0
                if pScale == 0 && qScale == 0 { throw GeometryError.invalid("Back-substitution cancelled at numerical precision; the exact conics have no certified common component.") }
                let selected = pScale >= qScale ? pY : qY
                let ys = try LowDegreePolynomial.realRoots(selected, tolerance: min(tolerance * 0.01, 1e-13))
                for y in ys {
                    let candidate = swap ? GeometryPoint(x: y, y: x) : GeometryPoint(x: x, y: y)
                    if let refined = ConicPolynomial.refine(candidate, first: a, second: b), a.residual(refined) <= tolerance * 8, b.residual(refined) <= tolerance * 8 { candidates.append(refined) }
                }
            }
        }
        return try validatedConicResult(candidates, first: a, second: b, tolerance: tolerance)
    }

    private static func exactFiniteConicResult(_ candidates: [(x: Rational, y: Rational)], first: ConicPolynomial, second: ConicPolynomial, tolerance: Double) throws -> ConicIntersectionResult {
        let common = candidates.filter { first.exact.value(x: $0.x,y: $0.y).isZero && second.exact.value(x: $0.x,y: $0.y).isZero }
        let points = try common.map { point in
            let x = try point.x.roundedBinary64(), y = try point.y.roundedBinary64()
            guard x.isFinite, y.isFinite, x != 0 || point.x.isZero, y != 0 || point.y.isZero else {
                throw GeometryError.invalid("An exact singleton conic intersection is outside binary64 coordinate range.")
            }
            return GeometryPoint(x: x,y: y)
        }
        let residual = points.map { max(first.residual($0),second.residual($0)) }.max() ?? 0
        return ConicIntersectionResult(points: points, maximumNormalizedResidual: residual, tolerance: tolerance,
            method: "Exact rational finite-locus classification and incidence; certified MPFR coordinate projection",
            notes: ["Tolerance does not change the empty or singleton intersection classification."])
    }

    private static func validatedConicResult(_ candidates: [GeometryPoint], first: ConicPolynomial, second: ConicPolynomial, tolerance: Double) throws -> ConicIntersectionResult {
        var points: [GeometryPoint] = []
        for p in candidates where p.isFinite && first.residual(p) <= tolerance * 8 && second.residual(p) <= tolerance * 8 {
            let nearby = points.firstIndex { q in p.distance(to: q) <= tolerance * 16 * max(1, max(p.length, q.length)) }
            if let nearby {
                if max(first.residual(p), second.residual(p)) < max(first.residual(points[nearby]), second.residual(points[nearby])) { points[nearby] = p }
            } else { points.append(p) }
        }
        points.sort { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard points.count <= 4 else { throw GeometryError.invalid("Numerical conic intersections did not resolve to at most four distinct points. Use a tighter tolerance or rescale the geometry.") }
        let residual = points.map { max(first.residual($0), second.residual($0)) }.max() ?? 0
        return ConicIntersectionResult(points: points, maximumNormalizedResidual: residual, tolerance: tolerance, method: "Two coordinate resultants, derivative-isolated real roots, back-substitution and Newton refinement", notes: ["Float64 numerical candidates validated against both conics; points closer than the requested tolerance may be unresolved. No symbolic completeness certificate is claimed."])
    }
}

private struct ConicPolynomial {
    /// A*x² + B*x*y + C*y² + D*x + E*y + F.
    let coefficients: [Double]
    let exact: RationalConicPolynomial
    init(_ coefficients: [Double]) throws {
        guard coefficients.count == 6, coefficients.allSatisfy(\.isFinite), let scale = coefficients.map(abs).max(), scale > 0 else { throw GeometryError.invalid("Finite conic coefficients are required for intersection.") }
        // Power-of-two scaling preserves binary coefficients exactly, including
        // algebraic cancellations identifying shared degenerate line factors.
        self.coefficients = coefficients.map { $0 / scale.binade }
        guard zip(coefficients, self.coefficients).allSatisfy({ $0.0 == 0 || $0.1 != 0 }) else { throw GeometryError.invalid("Conic coefficient normalization underflowed. Rescale the geometry.") }
        let factor = try Rational(exactBinary64: scale.binade)
        let normalized = try self.coefficients.map { try Rational(exactBinary64: $0) }
        guard try zip(coefficients, normalized).allSatisfy({ try Rational(exactBinary64: $0.0) == $0.1 * factor }) else {
            throw GeometryError.invalid("Conic coefficient normalization lost a nonzero coefficient component.")
        }
        exact = try RationalConicPolynomial(normalized)
    }
    func swappingAxes() throws -> Self { let c = coefficients; return try Self([c[2],c[1],c[0],c[4],c[3],c[5]]) }
    func value(_ p: GeometryPoint) -> Double {
        let c = coefficients
        return (c[0] * p.x + c[1] * p.y + c[3]) * p.x + (c[2] * p.y + c[4]) * p.y + c[5]
    }
    func residual(_ p: GeometryPoint) -> Double {
        let c = coefficients, scale = max(1, max(abs(p.x), abs(p.y))), x = p.x / scale, y = p.y / scale, inverse = 1 / scale
        let terms = [c[0] * x * x, c[1] * x * y, c[2] * y * y, c[3] * x * inverse, c[4] * y * inverse, c[5] * inverse * inverse]
        let magnitude = terms.map(abs).reduce(0,+)
        return magnitude == 0 ? (value(p) == 0 ? 0 : .infinity) : abs(terms.reduce(0,+)) / magnitude
    }
    func yCoefficients(at x: Double) -> [Double] {
        let c = coefficients
        return [(c[0] * x + c[3]) * x + c[5], c[1] * x + c[4], c[2]]
    }
    func gradient(_ p: GeometryPoint) -> GeometryPoint {
        let c = coefficients
        return GeometryPoint(x: 2 * c[0] * p.x + c[1] * p.y + c[3], y: c[1] * p.x + 2 * c[2] * p.y + c[4])
    }
    func isProportional(to other: Self) -> Bool {
        exact.isProportional(to: other.exact)
    }
    func degenerateLineFactors() throws -> [GeometryLine] {
        let c = coefficients
        let terms = [4*c[0]*c[2]*c[5], c[1]*c[3]*c[4], -c[0]*c[4]*c[4], -c[2]*c[3]*c[3], -c[5]*c[1]*c[1]]
        guard abs(terms.reduce(0,+)) <= 64 * Double.ulpOfOne * terms.map(abs).reduce(0,+) else { return [] }
        let determinant = 4*c[0]*c[2] - c[1]*c[1]
        func quadratic(_ a: Double, _ b: Double, _ d: Double) throws -> [Double] {
            if a == 0 { return b == 0 ? [] : [-d / b] }
            let discriminant = b*b - 4*a*d
            if discriminant < 0 { return [] }
            if discriminant == 0 { return [-b / (2*a)] }
            let q = -0.5 * (b + (b >= 0 ? 1 : -1) * sqrt(discriminant))
            let roots = [q/a, d/q]
            guard roots.allSatisfy(\.isFinite) else { throw GeometryError.invalid("Degenerate conic factorization overflowed.") }
            return roots
        }
        if determinant < 0 {
            let center = GeometryPoint(x: (c[1]*c[4] - 2*c[2]*c[3]) / determinant, y: (c[1]*c[3] - 2*c[0]*c[4]) / determinant)
            if c[2] != 0 {
                return try quadratic(c[2],c[1],c[0]).map { slope in try GeometryLine(a: -slope, b: 1, c: slope*center.x - center.y) }
            }
            return [try GeometryLine(a: 1,b: 0,c: -center.x), try GeometryLine(a: c[0],b: c[1],c: -c[0]*center.x-c[1]*center.y)]
        }
        if determinant == 0, c[0] != 0 {
            return try quadratic(c[0],c[3],c[5]).map { root in try GeometryLine(a: 1,b: c[1]/(2*c[0]),c: -root) }
        }
        if determinant == 0, c[2] != 0 {
            return try quadratic(c[2],c[4],c[5]).map { root in try GeometryLine(a: 0,b: 1,c: -root) }
        }
        return []
    }
    static func projectResultant(_ coefficients: [Rational]) throws -> [Double] {
        let scale = coefficients.map { $0 < 0 ? -$0 : $0 }.max() ?? 0
        guard !scale.isZero else { throw GeometryError.nonUniqueIntersection }
        return try coefficients.map { coefficient in
            let normalized = try coefficient.divided(by: scale)
            let value = try normalized.roundedBinary64()
            guard value.isFinite, value != 0 || normalized.isZero else {
                throw GeometryError.invalid("A nonzero exact conic resultant coefficient is outside binary64 range.")
            }
            return value
        }
    }
    static func refine(_ initial: GeometryPoint, first: Self, second: Self) -> GeometryPoint? {
        var point = initial
        guard point.isFinite else { return nil }
        for _ in 0..<12 {
            let a = first.gradient(point), b = second.gradient(point), determinant = a.cross(b)
            if !determinant.isFinite || abs(determinant) <= 1e-14 * max(1, a.length * b.length) { break }
            let f = first.value(point), g = second.value(point)
            let step = GeometryPoint(x: (b.y * f - a.y * g) / determinant, y: (a.x * g - b.x * f) / determinant)
            let candidate = point - step
            guard candidate.isFinite else { break }
            if max(first.residual(candidate), second.residual(candidate)) > max(first.residual(point), second.residual(point)) { break }
            point = candidate
            if step.length <= 1e-14 * max(1, point.length) { break }
        }
        return point
    }
}
