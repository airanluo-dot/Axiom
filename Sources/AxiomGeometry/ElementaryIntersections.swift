import Foundation
import AxiomMath

/// Elementary intersections use the exact rational values of the supplied
/// binary64 data for topology and path membership. Only the final coordinates
/// are rounded, by the shared GMP/MPFR evaluator. A tolerance cannot turn a
/// secant into a tangent or distinct supporting lines into coincident lines.
enum ElementaryIntersections {
    static func evaluate(_ first: GeometryValue, _ second: GeometryValue) throws -> [GeometryPoint]? {
        try Task.checkCancellation()
        guard let a = try Primitive(first), let b = try Primitive(second) else { return nil }
        return try projected(candidates(a, b))
    }

    static func evaluate(_ first: MathValue, _ second: MathValue) throws -> [MathPoint]? {
        try Task.checkCancellation()
        guard let a = try Primitive(first), let b = try Primitive(second) else { return nil }
        let inputExact = first.isExact && second.isExact
        var points: [MathPoint] = []
        for candidate in try candidates(a, b) {
            try Task.checkCancellation()
            let point = try MathPoint([candidate.x.mathValue(exact: inputExact), candidate.y.mathValue(exact: inputExact)])
            guard !points.contains(point) else {
                throw GeometryError.invalid("Distinct intersections cannot be separated by the available coordinate representation; no merged or incomplete point list is returned.")
            }
            points.append(point)
        }
        return points
    }

    private static func candidates(_ a: Primitive, _ b: Primitive) throws -> [QuadraticPoint] {
        let candidates: [QuadraticPoint]
        switch (a, b) {
        case (.point(let p), .point(let q)):
            candidates = p == q ? [.rational(p)] : []
        case (.point(let p), .linear(let line)), (.linear(let line), .point(let p)):
            candidates = try line.contains(p) ? [.rational(p)] : []
        case (.point(let p), .circle(let circle)), (.circle(let circle), .point(let p)):
            let difference = p - circle.center
            candidates = difference.dot(difference) == circle.radius * circle.radius ? [.rational(p)] : []
        case (.linear(let a), .linear(let b)):
            candidates = try linearIntersections(a, b)
        case (.linear(let line), .circle(let circle)), (.circle(let circle), .linear(let line)):
            candidates = try lineCircleIntersections(line, circle)
        case (.circle(let a), .circle(let b)):
            candidates = try circleIntersections(a, b)
        }
        return candidates.sorted {
            let x = $0.x.compared(to: $1.x)
            return x == 0 ? $0.y.compared(to: $1.y) < 0 : x < 0
        }
    }

    private static func projected(_ candidates: [QuadraticPoint]) throws -> [GeometryPoint] {
        var points: [GeometryPoint] = []
        for candidate in candidates {
            try Task.checkCancellation()
            let point = try candidate.projected()
            guard !points.contains(point) else {
                throw GeometryError.invalid("Distinct intersections cannot be separated by binary64 coordinates; no merged or incomplete point list is returned.")
            }
            points.append(point)
        }
        return points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
    }

    private struct ExactPoint: Equatable {
        var x: Rational
        var y: Rational
        init(_ x: Rational, _ y: Rational) { self.x = x; self.y = y }
        init(_ point: GeometryPoint) throws {
            guard point.isFinite else { throw GeometryError.invalid("Intersection coordinates must be finite.") }
            x = try Rational(exactBinary64: point.x)
            y = try Rational(exactBinary64: point.y)
        }
        init(_ point: MathPoint) throws {
            guard point.dimension == 2 else { throw GeometryError.invalid("An elementary planar intersection requires two-dimensional points.") }
            x = try ElementaryIntersections.rational(point.coordinates[0]); y = try ElementaryIntersections.rational(point.coordinates[1])
        }
        static func + (a: Self, b: Self) -> Self { Self(a.x + b.x, a.y + b.y) }
        static func - (a: Self, b: Self) -> Self { Self(a.x - b.x, a.y - b.y) }
        static func * (point: Self, scale: Rational) -> Self { Self(point.x * scale, point.y * scale) }
        func dot(_ other: Self) -> Rational { x * other.x + y * other.y }
        func cross(_ other: Self) -> Rational { x * other.y - y * other.x }
        var isZero: Bool { x.isZero && y.isZero }
    }

    private struct ParameterInterval {
        /// nil denotes the corresponding infinite bound.
        var lower: Rational?
        var upper: Rational?
        static let line = Self(lower: nil, upper: nil)
        static let ray = Self(lower: 0, upper: nil)
        static let segment = Self(lower: 0, upper: 1)
        func contains(_ value: QuadraticScalar) -> Bool {
            if let lower, value.compared(to: lower) < 0 { return false }
            if let upper, value.compared(to: upper) > 0 { return false }
            return true
        }
        func mapped(offset: Rational, factor: Rational) -> Self {
            let a = lower.map { offset + factor * $0 }
            let b = upper.map { offset + factor * $0 }
            return factor < 0 ? Self(lower: b, upper: a) : Self(lower: a, upper: b)
        }
    }

    private struct LinearPath {
        var origin: ExactPoint
        var direction: ExactPoint
        var interval: ParameterInterval
        /// This is only used after exact collinearity has been established.
        func parameter(of point: ExactPoint) throws -> Rational {
            let delta = point - origin
            if !direction.x.isZero { return try delta.x.divided(by: direction.x) }
            return try delta.y.divided(by: direction.y)
        }
        func contains(_ point: ExactPoint) throws -> Bool {
            guard (point - origin).cross(direction).isZero else { return false }
            let parameter = try parameter(of: point)
            return interval.contains(.rational(parameter))
        }
    }

    private struct ExactCircle {
        var center: ExactPoint
        var radius: Rational
    }

    private enum Primitive {
        case point(ExactPoint), linear(LinearPath), circle(ExactCircle)
        init?(_ value: GeometryValue) throws {
            switch value {
            case .point(let point): self = .point(try ExactPoint(point))
            case .segment(let segment):
                let origin = try ExactPoint(segment.start), direction = try ExactPoint(segment.end) - origin
                self = direction.isZero ? .point(origin) : .linear(LinearPath(origin: origin, direction: direction, interval: .segment))
            case .ray(let ray):
                let origin = try ExactPoint(ray.origin), direction = try ExactPoint(ray.direction)
                guard !direction.isZero else { throw GeometryError.invalid("An intersection ray needs a nonzero direction.") }
                self = .linear(LinearPath(origin: origin, direction: direction, interval: .ray))
            case .line(let line):
                guard [line.a, line.b, line.c].allSatisfy(\.isFinite) else { throw GeometryError.invalid("Intersection line coefficients must be finite.") }
                let a = try Rational(exactBinary64: line.a), b = try Rational(exactBinary64: line.b), c = try Rational(exactBinary64: line.c)
                guard !a.isZero || !b.isZero else { throw GeometryError.invalid("An intersection line needs a nonzero normal.") }
                let origin: ExactPoint
                if !a.isZero { origin = try ExactPoint((-c).divided(by: a), 0) }
                else { origin = try ExactPoint(0, (-c).divided(by: b)) }
                self = .linear(LinearPath(origin: origin, direction: ExactPoint(-b, a), interval: .line))
            case .circle(let circle):
                guard circle.radius.isFinite, circle.radius >= 0 else { throw GeometryError.invalid("An intersection circle needs a finite nonnegative radius.") }
                let center = try ExactPoint(circle.center), radius = try Rational(exactBinary64: circle.radius)
                self = radius.isZero ? .point(center) : .circle(ExactCircle(center: center, radius: radius))
            default: return nil
            }
        }
        init?(_ value: MathValue) throws {
            if let point = value.pointValue { self = .point(try ExactPoint(point)); return }
            if let segment = value.segmentValue {
                let origin = try ExactPoint(segment.start), direction = try ExactPoint(segment.end) - origin
                self = direction.isZero ? .point(origin) : .linear(LinearPath(origin: origin, direction: direction, interval: .segment))
                return
            }
            guard let geometry = value.geometryValue else { return nil }
            switch geometry.kind {
            case .line:
                let a = try ElementaryIntersections.rational(geometry.parameters[0]), b = try ElementaryIntersections.rational(geometry.parameters[1]), c = try ElementaryIntersections.rational(geometry.parameters[2])
                guard !a.isZero || !b.isZero else { throw GeometryError.invalid("An intersection line needs a nonzero normal.") }
                let origin: ExactPoint
                if !a.isZero { origin = try ExactPoint((-c).divided(by: a), 0) }
                else { origin = try ExactPoint(0, (-c).divided(by: b)) }
                self = .linear(LinearPath(origin: origin, direction: ExactPoint(-b, a), interval: .line))
            case .ray:
                let origin = try ExactPoint(geometry.points[0]), direction = try ExactPoint(geometry.points[1])
                guard !direction.isZero else { throw GeometryError.invalid("An intersection ray needs a nonzero direction.") }
                self = .linear(LinearPath(origin: origin, direction: direction, interval: .ray))
            case .circle:
                let center = try ExactPoint(geometry.points[0]), radius = try ElementaryIntersections.rational(geometry.parameters[0])
                guard radius >= 0 else { throw GeometryError.invalid("An intersection circle needs a nonnegative radius.") }
                self = radius.isZero ? .point(center) : .circle(ExactCircle(center: center, radius: radius))
            default: return nil
            }
        }
    }

    /// A real value a + b sqrt(d), d >= 0. The usual sign comparison squares
    /// only after separating signs; it does not approximate a path endpoint.
    private struct QuadraticScalar {
        var constant: Rational
        var coefficient: Rational
        var radicand: Rational
        static func rational(_ value: Rational) -> Self { Self(constant: value, coefficient: 0, radicand: 0) }
        func compared(to other: Self) -> Int {
            // Every result pair comes from the same quadratic. A zero radical
            // coefficient can carry either the common radicand or zero.
            let d = coefficient.isZero ? other.radicand : radicand
            return Self(constant: constant - other.constant, coefficient: coefficient - other.coefficient, radicand: d).compared(to: 0)
        }
        func compared(to value: Rational) -> Int {
            let a = constant - value
            func sign(_ q: Rational) -> Int { q.isZero ? 0 : (q < 0 ? -1 : 1) }
            if coefficient.isZero || radicand.isZero { return sign(a) }
            if a.isZero { return sign(coefficient) }
            if sign(a) == sign(coefficient) { return sign(a) }
            let difference = a * a - coefficient * coefficient * radicand
            return sign(a) * sign(difference)
        }
        func projected() throws -> Double {
            try Task.checkCancellation()
            if coefficient.isZero || radicand.isZero { return try ElementaryIntersections.finiteProjection(constant) }
            if constant.isZero {
                let squared = coefficient * coefficient * radicand
                let magnitude = try squared.roundedBinary64(squareRoot: true)
                guard magnitude.isFinite, magnitude != 0 else { throw MathError.resourceLimit("A nonzero intersection coordinate is outside binary64 range.") }
                return coefficient < 0 ? -magnitude : magnitude
            }
            var engine = MathEngine()
            engine.constants = ["a": .exact(constant), "b": .exact(coefficient), "d": .exact(radicand)]
            return try engine.highPrecisionBinary64("a + b * builtin(sqrt, d)")
        }
        func mathValue(exact: Bool) throws -> MathValue {
            if exact && (coefficient.isZero || radicand.isZero) { return .exact(constant) }
            return .real(try projected())
        }
    }

    private struct QuadraticPoint {
        var x: QuadraticScalar
        var y: QuadraticScalar
        static func rational(_ point: ExactPoint) -> Self { Self(x: .rational(point.x), y: .rational(point.y)) }
        static func along(_ line: LinearPath, parameter: QuadraticScalar) -> Self {
            Self(x: QuadraticScalar(constant: line.origin.x + line.direction.x * parameter.constant,
                                    coefficient: line.direction.x * parameter.coefficient, radicand: parameter.radicand),
                 y: QuadraticScalar(constant: line.origin.y + line.direction.y * parameter.constant,
                                    coefficient: line.direction.y * parameter.coefficient, radicand: parameter.radicand))
        }
        func projected() throws -> GeometryPoint { try GeometryPoint(x: x.projected(), y: y.projected()) }
    }

    private static func finiteProjection(_ rational: Rational) throws -> Double {
        let value = try rational.roundedBinary64()
        guard value.isFinite, value != 0 || rational.isZero else { throw MathError.resourceLimit("A nonzero intersection coordinate is outside binary64 range.") }
        return value
    }

    private static func rational(_ value: MathValue) throws -> Rational {
        try Task.checkCancellation()
        let result: Rational
        if case .exact(let q) = value { result = q }
        else { result = try Rational(exactBinary64: value.requireReal()) }
        // Match the established native rational conversion's integer input
        // bound before forming a finite number of quadratic products.
        guard result.numerator.description.utf8.count <= 4096, result.denominator.description.utf8.count <= 4096 else {
            throw MathError.resourceLimit("Elementary intersections permit at most 4096 decimal bytes per input integer.")
        }
        return result
    }

    private static func rootPair(constant: Rational, coefficient: Rational, radicand: Rational) throws -> [QuadraticScalar] {
        try Task.checkCancellation()
        if radicand < 0 { return [] }
        if radicand.isZero { return [.rational(constant)] }
        let n = try radicand.numerator.squareRoot(), d = try radicand.denominator.squareRoot()
        try Task.checkCancellation()
        if n.remainder.isZero && d.remainder.isZero {
            let offset = try coefficient * Rational(n.root, d.root)
            return [.rational(constant - offset), .rational(constant + offset)]
        }
        return [QuadraticScalar(constant: constant, coefficient: -coefficient, radicand: radicand),
                QuadraticScalar(constant: constant, coefficient: coefficient, radicand: radicand)]
    }

    private static func linearIntersections(_ first: LinearPath, _ second: LinearPath) throws -> [QuadraticPoint] {
        let delta = second.origin - first.origin, determinant = first.direction.cross(second.direction)
        if !determinant.isZero {
            let t = try delta.cross(second.direction).divided(by: determinant)
            let u = try delta.cross(first.direction).divided(by: determinant)
            guard first.interval.contains(.rational(t)), second.interval.contains(.rational(u)) else { return [] }
            return [.rational(first.origin + first.direction * t)]
        }
        guard delta.cross(first.direction).isZero else { return [] }
        let offset = try first.parameter(of: second.origin)
        let factor: Rational
        if !first.direction.x.isZero { factor = try second.direction.x.divided(by: first.direction.x) }
        else { factor = try second.direction.y.divided(by: first.direction.y) }
        let interval = second.interval.mapped(offset: offset, factor: factor)
        let lower = [first.interval.lower, interval.lower].compactMap { $0 }.max()
        let upper = [first.interval.upper, interval.upper].compactMap { $0 }.min()
        if let lower, let upper {
            if lower > upper { return [] }
            if lower == upper { return [.rational(first.origin + first.direction * lower)] }
        }
        throw GeometryError.nonUniqueIntersection
    }

    private static func lineCircleIntersections(_ line: LinearPath, _ circle: ExactCircle) throws -> [QuadraticPoint] {
        let delta = line.origin - circle.center
        let a = line.direction.dot(line.direction), b = 2 * delta.dot(line.direction)
        let c = delta.dot(delta) - circle.radius * circle.radius
        let discriminant = b * b - 4 * a * c
        let roots = try rootPair(constant: (-b).divided(by: 2 * a), coefficient: Rational(1).divided(by: 2 * a), radicand: discriminant)
        return roots.filter { line.interval.contains($0) }.map { QuadraticPoint.along(line, parameter: $0) }
    }

    private static func circleIntersections(_ first: ExactCircle, _ second: ExactCircle) throws -> [QuadraticPoint] {
        let delta = second.center - first.center, distanceSquared = delta.dot(delta)
        if distanceSquared.isZero {
            if first.radius == second.radius { throw GeometryError.nonUniqueIntersection }
            return []
        }
        let firstSquared = first.radius * first.radius, secondSquared = second.radius * second.radius
        let difference = distanceSquared + firstSquared - secondSquared
        let discriminant = 4 * firstSquared * distanceSquared - difference * difference
        let along = try difference.divided(by: 2 * distanceSquared)
        let center = first.center + delta * along
        let perpendicular = ExactPoint(-delta.y, delta.x)
        let offsets = try rootPair(constant: 0, coefficient: Rational(1).divided(by: 2 * distanceSquared), radicand: discriminant)
        let perpendicularLine = LinearPath(origin: center, direction: perpendicular, interval: .line)
        return offsets.map { QuadraticPoint.along(perpendicularLine, parameter: $0) }
    }
}

public extension GeometryOperations {
    /// Shared exact primitive path used before the automation adapter creates
    /// numerical render values. nil means that a conic or another object must
    /// use its existing backend. Rational outputs retain exact source data;
    /// irrational coordinates use the same certified binary64 projection.
    static func elementaryIntersections(_ first: MathValue, _ second: MathValue) throws -> [MathPoint]? {
        try ElementaryIntersections.evaluate(first, second)
    }
}
