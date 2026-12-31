import Foundation

/// A closed arc keeps its construction, rather than inferring an endpoint
/// from the rounded angle used to draw it. Images retain the actual native
/// similarity matrix so source/JSON round trips preserve the same circle.
public indirect enum MathArcSource: Codable, Equatable, Sendable {
    case centered(center: MathPoint, start: MathPoint, end: MathPoint, counterclockwise: Bool)
    case through(start: MathPoint, middle: MathPoint, end: MathPoint)
    case image(base: MathGeometryObject, matrix: MathMatrix, translation: MathPoint, inputExact: Bool = true)

    public var isExact: Bool {
        switch self {
        case .centered(let center, let start, let end, _): return center.isExact && start.isExact && end.isExact
        case .through(let start, let middle, let end): return start.isExact && middle.isExact && end.isExact
        case .image(let base, let matrix, let translation, let inputExact): return inputExact && base.isExact && matrix.isExact && translation.isExact
        }
    }

    public var constructor: (name: String, arguments: [MathValue]) {
        switch self {
        case .centered(let center, let start, let end, let ccw):
            return ("arcCenter", [.point(center), .point(start), .point(end), .boolean(ccw)])
        case .through(let start, let middle, let end): return ("arc", [.point(start), .point(middle), .point(end)])
        case .image(let base, let matrix, let translation, let inputExact):
            return ("arcAffine", [.geometry(base), .matrix(matrix), .point(translation), .boolean(inputExact)])
        }
    }

    public func object() throws -> MathGeometryObject {
        let display = try descriptor().presentation()
        return try MathGeometryObject(kind: .arc, points: [display.center],
            parameters: [display.radius, .real(display.start), .real(display.sweep)], arcSource: self)
    }

    public func descriptor(depth: Int = 0) throws -> MathArcDescriptor {
        try Task.checkCancellation()
        guard depth < 32 else { throw MathError.resourceLimit("An arc permits at most 32 construction levels") }
        func coordinates(_ point: MathPoint) throws -> [Rational] {
            guard point.dimension == 2 else { throw MathError.dimensionMismatch("An arc requires two-dimensional points") }
            return try point.coordinates.map(MathArcDescriptor.rational)
        }
        switch self {
        case .centered(let center, let start, let end, let ccw):
            let c = try coordinates(center), p = try coordinates(start), q = try coordinates(end)
            let u = zip(p, c).map { $0.0 - $0.1 }, v = zip(q, c).map { $0.0 - $0.1 }
            let radiusSquared = u[0] * u[0] + u[1] * u[1]
            guard radiusSquared == v[0] * v[0] + v[1] * v[1] else {
                throw MathError.domain("Arc endpoints must have the same exact squared distance from the center; approximate closeness does not define a common circle")
            }
            return MathArcDescriptor(center: c, radiusSquared: radiusSquared,
                boundary: .endpoints(start: u, end: v, counterclockwise: ccw), exact: isExact)
        case .through(let start, let middle, let end):
            let p = try coordinates(start), r = try coordinates(end)
            _ = try coordinates(middle)
            let data = try GeometryMath.circumcircleComponents(start, middle, end)
            return MathArcDescriptor(center: data.center, radiusSquared: data.radiusSquared,
                boundary: .endpoints(start: zip(p, data.center).map { $0.0 - $0.1 }, end: zip(r, data.center).map { $0.0 - $0.1 },
                    counterclockwise: data.orientation > 0), exact: isExact)
        case .image(let base, let matrix, let translation, _):
            guard base.kind == .arc, matrix.rowCount == 2, matrix.columnCount == 2 else {
                throw MathError.dimensionMismatch("An arc image requires an arc and a 2 by 2 similarity matrix")
            }
            let original = try MathArcDescriptor(arc: base, depth: depth + 1)
            let a = try MathArcDescriptor.rational(matrix[0, 0]), b = try MathArcDescriptor.rational(matrix[0, 1])
            let c = try MathArcDescriptor.rational(matrix[1, 0]), d = try MathArcDescriptor.rational(matrix[1, 1])
            let offset = try coordinates(translation), scaleSquared = a * a + c * c
            guard !scaleSquared.isZero, scaleSquared == b * b + d * d, (a * b + c * d).isZero else {
                throw MathError.domain("An arc image needs a nonsingular exact similarity, not a shear or unequal axis scaling")
            }
            func map(_ v: [Rational]) -> [Rational] { [a * v[0] + b * v[1], c * v[0] + d * v[1]] }
            let mappedCenter = map(original.center), determinant = a * d - b * c
            let boundary: MathArcDescriptor.Boundary
            switch original.boundary {
            case .endpoints(let start, let end, let ccw):
                boundary = .endpoints(start: map(start), end: map(end), counterclockwise: determinant > 0 ? ccw : !ccw)
            case .radians(let start, let sweep, let radius, let linear):
                boundary = .radians(start: start, sweep: sweep, radius: radius,
                    linear: [[a * linear[0][0] + b * linear[1][0], a * linear[0][1] + b * linear[1][1]],
                             [c * linear[0][0] + d * linear[1][0], c * linear[0][1] + d * linear[1][1]]])
            }
            return MathArcDescriptor(center: zip(mappedCenter, offset).map { $0.0 + $0.1 },
                radiusSquared: original.radiusSquared * scaleSquared, boundary: boundary, exact: isExact)
        }
    }
}

/// Exact support data consumed by both the typed adapter and native geometry.
/// Endpoint vectors and the raw-radian linear map are measured from center.
public struct MathArcDescriptor: Sendable {
    public enum Boundary: Sendable {
        case endpoints(start: [Rational], end: [Rational], counterclockwise: Bool)
        case radians(start: Rational, sweep: Rational, radius: Rational, linear: [[Rational]])
    }
    public let center: [Rational]
    public let radiusSquared: Rational
    public let boundary: Boundary
    public let exact: Bool

    public init(arc: MathGeometryObject, depth: Int = 0) throws {
        guard arc.kind == .arc else { throw MathError.domain("An arc object is required") }
        if let source = arc.arcSource { self = try source.descriptor(depth: depth); return }
        let c = try arc.points[0].coordinates.map(Self.rational), r = try Self.rational(arc.parameters[0])
        self.center = c; radiusSquared = r * r; exact = arc.isExact
        boundary = .radians(start: try Self.rational(arc.parameters[1]), sweep: try Self.rational(arc.parameters[2]),
                            radius: r, linear: [[1, 0], [0, 1]])
    }

    init(center: [Rational], radiusSquared: Rational, boundary: Boundary, exact: Bool) {
        self.center = center; self.radiusSquared = radiusSquared; self.boundary = boundary; self.exact = exact
    }

    public static func rational(_ value: MathValue) throws -> Rational {
        let q = try SpatialMath.rational(value)
        guard q.numerator.description.utf8.count <= 4096, q.denominator.description.utf8.count <= 4096 else {
            throw MathError.resourceLimit("Arc geometry permits at most 4096 decimal bytes per input integer")
        }
        return q
    }

    public struct Presentation: Sendable {
        public let center: MathPoint
        public let radius: MathValue
        public let start: Double
        public let sweep: Double
    }

    public func presentation() throws -> Presentation {
        try Task.checkCancellation()
        let n = try radiusSquared.numerator.squareRoot(), d = try radiusSquared.denominator.squareRoot()
        let radius: MathValue
        if n.remainder.isZero && d.remainder.isZero {
            radius = try SpatialMath.value(Rational(n.root, d.root), exact: exact)
        } else {
            let rounded = try radiusSquared.roundedBinary64(squareRoot: true)
            guard rounded.isFinite, rounded != 0 else { throw MathError.resourceLimit("The nonrational arc radius is outside binary64 presentation range") }
            radius = .real(rounded)
        }
        let startAngle: Double, sweepAngle: Double
        switch boundary {
        case .endpoints(let start, let end, let ccw):
            startAngle = try Self.displayDirection(start)
            let cross = start[0] * end[1] - start[1] * end[0]
            let dot = start[0] * end[0] + start[1] * end[1]
            var angle = try Self.displayDirection([dot, cross])
            if ccw && cross < 0 { angle += 2 * Double.pi }
            if !ccw && (cross > 0 || cross.isZero && dot < 0) { angle -= 2 * Double.pi }
            sweepAngle = angle
        case .radians(let start, let sweep, _, let m):
            let projectedStart = try start.binary64(), cs = cos(projectedStart), sn = sin(projectedStart)
            let scale = m.flatMap { $0 }.map { $0 < 0 ? -$0 : $0 }.max() ?? 1
            let a = try m[0][0].divided(by: scale).binary64(), b = try m[0][1].divided(by: scale).binary64()
            let c = try m[1][0].divided(by: scale).binary64(), d = try m[1][1].divided(by: scale).binary64()
            startAngle = atan2(c * cs + d * sn, a * cs + b * sn)
            sweepAngle = try sweep.binary64() * (m[0][0] * m[1][1] - m[0][1] * m[1][0] < 0 ? -1 : 1)
        }
        guard startAngle.isFinite, sweepAngle.isFinite else { throw MathError.resourceLimit("The arc's display angles exceed binary64 range") }
        return Presentation(center: try SpatialMath.point(center, exact: exact), radius: radius, start: startAngle, sweep: sweepAngle)
    }

    /// Rendering values may round; they are never used for topology.
    private static func displayDirection(_ v: [Rational]) throws -> Double {
        let scale = v.map { $0 < 0 ? -$0 : $0 }.max() ?? 0
        if scale.isZero { return 0 }
        return try atan2(v[1].divided(by: scale).binary64(), v[0].divided(by: scale).binary64())
    }

    /// Original closed endpoints are returned directly. Interior positions
    /// use the same MPFR enclosure evaluator as other real calculations.
    public func point(at fraction: Rational) throws -> MathPoint {
        try Task.checkCancellation()
        guard fraction >= 0, fraction <= 1 else { throw MathError.domain("An arc glider parameter must be in [0,1]") }
        if radiusSquared.isZero { return try SpatialMath.point(center, exact: exact) }
        var engine = MathEngine()
        engine.constants = ["cx": .exact(center[0]), "cy": .exact(center[1]), "t": .exact(fraction)]
        let x: String, y: String
        switch boundary {
        case .endpoints(let start, let end, let ccw):
            if fraction.isZero || fraction == 1 {
                return try SpatialMath.point(zip(center, fraction.isZero ? start : end).map { $0.0 + $0.1 }, exact: exact)
            }
            if fraction * 2 == 1 { return try midpoint(start: start, end: end, counterclockwise: ccw) }
            engine.constants["ux"] = .exact(start[0]); engine.constants["uy"] = .exact(start[1])
            let delta = Self.sweepExpression(start: start, end: end, counterclockwise: ccw, engine: &engine)
            x = "cx+ux*builtin(cos,t*(\(delta)))-uy*builtin(sin,t*(\(delta)))"
            y = "cy+ux*builtin(sin,t*(\(delta)))+uy*builtin(cos,t*(\(delta)))"
        case .radians(let start, let sweep, let radius, let m):
            engine.constants["angle"] = .exact(start + fraction * sweep)
            engine.constants["a"] = .exact(radius * m[0][0]); engine.constants["b"] = .exact(radius * m[0][1])
            engine.constants["c"] = .exact(radius * m[1][0]); engine.constants["d"] = .exact(radius * m[1][1])
            x = "cx+a*builtin(cos,angle)+b*builtin(sin,angle)"
            y = "cy+c*builtin(cos,angle)+d*builtin(sin,angle)"
        }
        return try MathPoint([.real(engine.highPrecisionBinary64(x)), .real(engine.highPrecisionBinary64(y))])
    }

    /// Equal-length endpoint vectors have the angle bisector u+v. Its
    /// algebraic normalization proves coordinate zeros before any trig
    /// evaluation, including a translated midpoint at the origin. A long arc
    /// uses the opposite bisector; antipodal endpoints use a quarter rotation.
    private func midpoint(start: [Rational], end: [Rational], counterclockwise: Bool) throws -> MathPoint {
        if start == end { return try SpatialMath.point(zip(center, start).map { $0.0 + $0.1 }, exact: exact) }
        var direction = zip(start, end).map { $0.0 + $0.1 }
        if direction.allSatisfy(\.isZero) {
            direction = counterclockwise ? [-start[1], start[0]] : [start[1], -start[0]]
            return try SpatialMath.point(zip(center, direction).map { $0.0 + $0.1 }, exact: exact)
        }
        let cross = start[0] * end[1] - start[1] * end[0]
        if counterclockwise && cross < 0 || !counterclockwise && cross > 0 { direction = direction.map { -$0 } }
        let squaredScale = try radiusSquared.divided(by: direction[0] * direction[0] + direction[1] * direction[1])
        let n = try squaredScale.numerator.squareRoot(), d = try squaredScale.denominator.squareRoot()
        if n.remainder.isZero && d.remainder.isZero {
            let scale = try Rational(n.root, d.root)
            return try SpatialMath.point(zip(center, direction).map { $0.0 + $0.1 * scale }, exact: exact)
        }
        var engine = MathEngine()
        engine.constants["arcSquaredScale"] = .exact(squaredScale)
        return try MathPoint(zip(center, direction).map { offset, coefficient in
            if coefficient.isZero { return try SpatialMath.value(offset, exact: exact) }
            if offset.isZero {
                let magnitude = try (coefficient * coefficient * squaredScale).roundedBinary64(squareRoot: true)
                guard magnitude.isFinite, magnitude != 0 else { throw MathError.resourceLimit("An arc midpoint coordinate is outside binary64 range") }
                return .real(coefficient < 0 ? -magnitude : magnitude)
            }
            engine.constants["arcOffset"] = .exact(offset)
            engine.constants["arcCoefficient"] = .exact(coefficient)
            return .real(try engine.highPrecisionBinary64("arcOffset+arcCoefficient*builtin(sqrt,arcSquaredScale)"))
        })
    }

    public func length() throws -> MathValue {
        if radiusSquared.isZero { return .integer(0) }
        var engine = MathEngine()
        engine.constants = ["r2": .exact(radiusSquared)]
        let sweep: String
        switch boundary {
        case .endpoints(let start, let end, let ccw): sweep = Self.sweepExpression(start: start, end: end, counterclockwise: ccw, engine: &engine)
        case .radians(_, let angle, _, _): engine.constants["s"] = .exact(angle); sweep = "s"
        }
        return .real(try engine.highPrecisionBinary64("builtin(sqrt,r2)*builtin(abs,\(sweep))"))
    }

    private static func sweepExpression(start: [Rational], end: [Rational], counterclockwise: Bool, engine: inout MathEngine) -> String {
        let cross = start[0] * end[1] - start[1] * end[0], dot = start[0] * end[0] + start[1] * end[1]
        engine.constants["cross"] = .exact(cross); engine.constants["dot"] = .exact(dot)
        if cross.isZero { return dot < 0 ? (counterclockwise ? "pi" : "-pi") : "0" }
        var angle = dot.isZero ? (cross > 0 ? "pi/2" : "-pi/2") : "builtin(atan,cross/dot)"
        if dot < 0 { angle += cross > 0 ? "+pi" : "-pi" }
        if counterclockwise && cross < 0 { angle += "+2*pi" }
        if !counterclockwise && cross > 0 { angle += "-2*pi" }
        return angle
    }
}
