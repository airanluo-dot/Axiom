import Foundation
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
        if let finite = try a.finiteLocus() { return try validatedConicResult(finite, first: a, second: b, tolerance: tolerance) }
        if let finite = try b.finiteLocus() { return try validatedConicResult(finite, first: a, second: b, tolerance: tolerance) }
        if a.isProportional(to: b) { throw GeometryError.nonUniqueIntersection }
        for firstLine in try a.degenerateLineFactors() { for secondLine in try b.degenerateLineFactors() {
            let exact = firstLine == secondLine
            let close = abs(firstLine.a - secondLine.a) <= 32 * Double.ulpOfOne && abs(firstLine.b - secondLine.b) <= 32 * Double.ulpOfOne && abs(firstLine.c - secondLine.c) <= 32 * Double.ulpOfOne * max(1, max(abs(firstLine.c), abs(secondLine.c)))
            if exact && a.isExactlyDegenerate && b.isExactlyDegenerate { throw GeometryError.nonUniqueIntersection }
            if close { throw GeometryError.invalid("The conics nearly share a line component; their finite intersections cannot be separated reliably at binary64 precision.") }
        } }
        var candidates: [GeometryPoint] = []
        var zeroResultant = false
        for swap in [false, true] {
            let p = swap ? a.swappingAxes() : a, q = swap ? b.swappingAxes() : b
            let resultant = try ConicPolynomial.resultant(p, q)
            guard resultant.allSatisfy(\.isFinite) else { throw GeometryError.invalid("Conic elimination overflowed.") }
            if resultant.allSatisfy({ $0 == 0 }) { zeroResultant = true; continue }
            let roots = try LowDegreePolynomial.realRoots(resultant, tolerance: min(tolerance * 0.01, 1e-13))
            for x in roots {
                let pY = p.yCoefficients(at: x), qY = q.yCoefficients(at: x)
                let pScale = pY.map(abs).max() ?? 0, qScale = qY.map(abs).max() ?? 0
                if pScale == 0 && qScale == 0 { throw GeometryError.nonUniqueIntersection }
                let selected = pScale >= qScale ? pY : qY
                let ys = try LowDegreePolynomial.realRoots(selected, tolerance: min(tolerance * 0.01, 1e-13))
                for y in ys {
                    let candidate = swap ? GeometryPoint(x: y, y: x) : GeometryPoint(x: x, y: y)
                    if let refined = ConicPolynomial.refine(candidate, first: a, second: b), a.residual(refined) <= tolerance * 8, b.residual(refined) <= tolerance * 8 { candidates.append(refined) }
                }
            }
        }
        if zeroResultant {
            // Non-proportional real quadratic polynomials with a zero resultant share
            // a line factor. Empty and singleton real loci were handled above.
            guard a.isExactlyDegenerate && b.isExactlyDegenerate else { throw GeometryError.invalid("The conics are numerically coincident or nearly share a component, but an infinite intersection could not be distinguished at this precision. Rescale the coefficients or use a smaller tolerance.") }
            throw GeometryError.nonUniqueIntersection
        }
        return try validatedConicResult(candidates, first: a, second: b, tolerance: tolerance)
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
    init(_ coefficients: [Double]) throws {
        guard coefficients.count == 6, coefficients.allSatisfy(\.isFinite), let scale = coefficients.map(abs).max(), scale > 0 else { throw GeometryError.invalid("Finite conic coefficients are required for intersection.") }
        // Power-of-two scaling preserves binary coefficients exactly, including
        // algebraic cancellations identifying shared degenerate line factors.
        self.coefficients = coefficients.map { $0 / scale.binade }
        guard zip(coefficients, self.coefficients).allSatisfy({ $0.0 == 0 || $0.1 != 0 }) else { throw GeometryError.invalid("Conic coefficient normalization underflowed. Rescale the geometry.") }
    }
    private init(normalized: [Double]) { coefficients = normalized }
    func swappingAxes() -> Self { let c = coefficients; return Self(normalized: [c[2],c[1],c[0],c[4],c[3],c[5]]) }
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
    var isExactlyDegenerate: Bool {
        let c = coefficients
        return 4*c[0]*c[2]*c[5] + c[1]*c[3]*c[4] - c[0]*c[4]*c[4] - c[2]*c[3]*c[3] - c[5]*c[1]*c[1] == 0
    }
    func isProportional(to other: Self) -> Bool {
        guard let pivot = coefficients.indices.max(by: { abs(coefficients[$0]) < abs(coefficients[$1]) }), other.coefficients[pivot] != 0 else { return false }
        let ratio = other.coefficients[pivot] / coefficients[pivot]
        return zip(coefficients, other.coefficients).allSatisfy { $0.0 * ratio == $0.1 }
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
    /// nil denotes an infinite real locus; [] and [point] are finite degeneracies.
    func finiteLocus() throws -> [GeometryPoint]? {
        let c = coefficients, determinant = 4 * c[0] * c[2] - c[1] * c[1]
        if determinant < 0 { return nil }
        if determinant > 0 {
            let center = GeometryPoint(x: (c[1] * c[4] - 2 * c[2] * c[3]) / determinant, y: (c[1] * c[3] - 2 * c[0] * c[4]) / determinant)
            guard center.isFinite else { throw GeometryError.invalid("A conic center exceeded numerical range.") }
            let shifted = c[5] + (c[3] * center.x + c[4] * center.y) / 2
            guard shifted.isFinite else { throw GeometryError.invalid("Conic degeneracy classification overflowed.") }
            if shifted == 0 { return [center] }
            return (shifted > 0) == (c[0] > 0) ? [] : nil
        }
        if c[0] == 0 { return try swappingAxes().finiteRankOneLocus() }
        return try finiteRankOneLocus()
    }
    private func finiteRankOneLocus() throws -> [GeometryPoint]? {
        let c = coefficients
        guard c[0] != 0 else { throw GeometryError.invalid("The quadratic part vanished at the available precision.") }
        let linear = c[4] - c[1] * c[3] / (2 * c[0])
        if linear != 0 { return nil }
        let shifted = c[5] - c[3] * c[3] / (4 * c[0])
        guard shifted.isFinite else { throw GeometryError.invalid("Degenerate conic classification overflowed.") }
        return shifted == 0 || (shifted > 0) != (c[0] > 0) ? nil : []
    }

    static func resultant(_ first: Self, _ second: Self) throws -> [Double] {
        let p = first.coefficients, q = second.coefficients
        let a = [p[2]], b = [p[4],p[1]], c = [p[5],p[3],p[0]]
        let d = [q[2]], e = [q[4],q[1]], f = [q[5],q[3],q[0]]
        let pDegree = p[2] != 0 ? 2 : (b.contains { $0 != 0 } ? 1 : 0)
        let qDegree = q[2] != 0 ? 2 : (e.contains { $0 != 0 } ? 1 : 0)
        if pDegree == 0 { return c }
        if qDegree == 0 { return f }
        if pDegree == 1 && qDegree == 1 { return try subtract(multiply(b,f), multiply(c,e)) }
        let afcd = try subtract(multiply(a,f), multiply(c,d))
        let aebd = try subtract(multiply(a,e), multiply(b,d))
        let bfce = try subtract(multiply(b,f), multiply(c,e))
        return try subtract(multiply(afcd,afcd), multiply(aebd,bfce))
    }
    private static func multiply(_ a: [Double], _ b: [Double]) throws -> [Double] {
        var result = Array(repeating: 0.0, count: a.count + b.count - 1)
        for i in a.indices { for j in b.indices {
            let product = a[i] * b[j]
            guard product != 0 || a[i] == 0 || b[j] == 0 else { throw GeometryError.invalid("Conic elimination underflowed. Rescale the geometry before intersecting it.") }
            result[i+j] += product
        } }
        return result
    }
    private static func subtract(_ a: [Double], _ b: [Double]) -> [Double] {
        let count: Int = max(a.count, b.count)
        var result: [Double] = Array(repeating: 0.0, count: count)
        for index in 0..<count {
            let left: Double = index < a.count ? a[index] : 0.0
            let right: Double = index < b.count ? b[index] : 0.0
            result[index] = left - right
        }
        return result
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
