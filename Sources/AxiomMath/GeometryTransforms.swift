import Foundation

enum GeometryTransforms {
    /// Preserve polygon vertex order under 2×2 maps. A line or ray
    /// whose entire direction maps to zero is a single image point.
    static func linearImage(_ geometry: MathGeometryObject, by matrix: MathMatrix) throws -> MathValue {
        guard matrix.rowCount == 2, matrix.columnCount == 2 else {
            throw MathError.dimensionMismatch("A planar object requires a 2 by 2 linear map")
        }
        let rows = try matrix.values.map { try $0.map(SpatialMath.rational) }
        let exact = geometry.isExact && matrix.isExact
        func image(_ coordinates: [Rational]) throws -> [Rational] {
            try rows.map { try SpatialMath.dotRationals($0, coordinates) }
        }
        if geometry.kind == .polygon {
            return .geometry(try MathGeometryObject(kind: .polygon, points: geometry.points.map { point in
                try SpatialMath.point(image(point.coordinates.map(SpatialMath.rational)), exact: exact)
            }))
        }
        let origin: [Rational], direction: [Rational]
        switch geometry.kind {
        case .line:
            let c = try geometry.parameters.map(SpatialMath.rational)
            if c[0].isZero { origin = try image([0, (-c[2]).divided(by: c[1])]) }
            else { origin = try image([(-c[2]).divided(by: c[0]), 0]) }
            direction = try image([-c[1], c[0]])
        case .ray:
            origin = try image(geometry.points[0].coordinates.map(SpatialMath.rational))
            direction = try image(geometry.points[1].coordinates.map(SpatialMath.rational))
        default: throw MathError.unsupported("Planar matrix images support polygons, lines and rays. Use an explicit similarity for circles or arcs.")
        }
        if direction.allSatisfy(\.isZero) { return .point(try SpatialMath.point(origin, exact: exact)) }
        if geometry.kind == .ray {
            return .geometry(try MathGeometryObject(kind: .ray, points: [
                SpatialMath.point(origin, exact: exact), SpatialMath.point(direction, exact: exact)]))
        }
        let coefficients = [-direction[1], direction[0], direction[1]*origin[0] - direction[0]*origin[1]]
        return .geometry(try MathGeometryObject(kind: .line,
            parameters: coefficients.map { try SpatialMath.value($0, exact: exact) }))
    }

    static func apply(_ name: String, _ arguments: [MathValue], options: EvaluationOptions,
                      backend: GeometryBackend?) throws -> MathValue {
        let original = arguments[0]
        var m: [[Rational]] = [[1, 0], [0, 1]], t: [Rational] = [0, 0]
        var exact = true
        switch name {
        case "translate":
            let delta: [Rational]
            if arguments.count == 3 {
                let start = try GeometryMath.point(arguments[1]), end = try GeometryMath.point(arguments[2])
                delta = try SpatialMath.differences(end, start); exact = start.isExact && end.isExact
            } else if let vector = arguments[1].vectorValue {
                guard vector.dimension == 2 else { throw MathError.dimensionMismatch("A planar translation requires a two-dimensional vector") }
                delta = try SpatialMath.differences(vector.end, vector.start); exact = vector.isExact
            } else {
                let point = try GeometryMath.point(arguments[1]); delta = try point.coordinates.map(SpatialMath.rational); exact = point.isExact
            }
            t = delta
        case "dilate":
            let center = try GeometryMath.point(arguments[1]), factor = try SpatialMath.rational(arguments[2])
            exact = center.isExact && arguments[2].isExact
            if factor.isZero { return .point(center) }
            m = [[factor, 0], [0, factor]]
            t = try center.coordinates.map { try SpatialMath.rational($0) * (1 - factor) }
        case "rotate":
            let center = try GeometryMath.point(arguments[1])
            let cosine: Rational, sine: Rational
            if let angle = arguments[2].geometryValue, angle.isAngle {
                // An angle carries its rays and its own unit. Reconstruct
                // cos and sin directly, never via a rounded atan2 reading.
                let products = try GeometryMath.angleProducts(angle)
                let cross = angle.kind == .angle && products.cross < 0 ? -products.cross : products.cross
                let pair = try SpatialMath.normalizedCoordinates([products.dot, cross],
                    exact: angle.points.allSatisfy(\.isExact))
                cosine = try SpatialMath.rational(pair.x)
                sine = try SpatialMath.rational(pair.y)
                exact = pair.isExact && center.isExact
            } else {
                let angle = arguments[2]
                let q = try SpatialMath.rational(angle)
                let quarterTurn = try options.angleUnit == .degrees && q.divided(by: 90).isInteger
                if q.isZero || quarterTurn {
                    let pair = try SpatialMath.sineCosine(angle, options: options)
                    cosine = try SpatialMath.rational(pair.cosine)
                    sine = try SpatialMath.rational(pair.sine)
                    exact = angle.isExact && center.isExact
                } else {
                    cosine = try SpatialMath.rational(BuiltinFunctions.apply("cos", [angle], options: options))
                    sine = try SpatialMath.rational(BuiltinFunctions.apply("sin", [angle], options: options))
                    exact = false
                }
            }
            m = [[cosine, -sine], [sine, cosine]]
            let xy = try center.coordinates.map(SpatialMath.rational)
            t = [xy[0] - cosine * xy[0] + sine * xy[1], xy[1] - sine * xy[0] - cosine * xy[1]]
        case "reflect":
            let line = try GeometryMath.supportingLine(arguments[1]), c = try line.parameters.map(SpatialMath.rational)
            let norm = c[0] * c[0] + c[1] * c[1]
            let aa = try (2 * c[0] * c[0]).divided(by: norm), bb = try (2 * c[1] * c[1]).divided(by: norm)
            let ab = try (2 * c[0] * c[1]).divided(by: norm)
            m = [[1 - aa, -ab], [-ab, 1 - bb]]
            t = [try (-2 * c[0] * c[2]).divided(by: norm), try (-2 * c[1] * c[2]).divided(by: norm)]
            exact = line.isExact
        default: throw MathError.unsupported("Unknown planar transformation")
        }
        // A similarity offset is an intermediate quantity. For example,
        // dilation at c uses (1-k)c, which may be out of binary64 range
        // even when m*p + t is representable. Keep both terms rational.
        func matrix(exact: Bool) throws -> MathMatrix {
            try MathMatrix(m.map { row in try row.map { try SpatialMath.value($0, exact: exact) } })
        }
        guard let geometry = original.geometryValue else {
            return try SpatialMath.translate(SpatialMath.transform(original, matrix: matrix(exact: exact)),
                                             by: SpatialMath.point(t, exact: exact))
        }
        let resultExact = exact && geometry.isExact
        func point(_ source: MathPoint, translate: Bool = true) throws -> MathPoint {
            let coordinates = try source.coordinates.map(SpatialMath.rational)
            return try SpatialMath.point((0..<2).map { row in
                try SpatialMath.dotRationals(m[row], coordinates) + (translate ? t[row] : 0)
            }, exact: exact && source.isExact)
        }
        switch geometry.kind {
        case .line:
            let determinant = m[0][0] * m[1][1] - m[0][1] * m[1][0]
            guard !determinant.isZero else { throw MathError.domain("A singular transformation has no unique line image") }
            let old = try geometry.parameters.map(SpatialMath.rational)
            let a = try (m[1][1] * old[0] - m[1][0] * old[1]).divided(by: determinant)
            let b = try (-m[0][1] * old[0] + m[0][0] * old[1]).divided(by: determinant)
            let c = old[2] - a * t[0] - b * t[1]
            return .geometry(try MathGeometryObject(kind: .line, parameters: [a, b, c].map { try SpatialMath.value($0, exact: resultExact) }))
        case .ray:
            return .geometry(try MathGeometryObject(kind: .ray, points: [point(geometry.points[0]), point(geometry.points[1], translate: false)]))
        case .circle:
            // An isometry preserves the original radius including its
            // rational provenance. A dilation changes it by |factor|.
            let radius = geometry.parameters[0]
            let transformed: MathValue
            if name == "dilate" {
                let scale = m[0][0] < 0 ? -m[0][0] : m[0][0]
                transformed = try SpatialMath.value(SpatialMath.rational(radius) * scale,
                                                    exact: radius.isExact && arguments[2].isExact)
            } else { transformed = radius }
            return .geometry(try MathGeometryObject(kind: .circle, points: [point(geometry.points[0])],
                                                    parameters: [transformed]))
        case .polygon:
            return .geometry(try MathGeometryObject(kind: .polygon, points: geometry.points.map { try point($0) }))
        case .angle, .directedAngle:
            let determinant = m[0][0] * m[1][1] - m[0][1] * m[1][0]
            var turns = geometry.turns
            if geometry.kind == .directedAngle && determinant < 0 {
                let orientation = try GeometryMath.angleProducts(geometry)
                // A straight angle has principal value +π on either side
                // of a reflection. Negating it requires a full turn offset.
                turns = -turns - (orientation.cross.isZero && orientation.dot < 0 ? 1 : 0)
            }
            return .geometry(try MathGeometryObject(kind: geometry.kind, points: geometry.points.map { try point($0) }, angleUnit: geometry.angleUnit, turns: turns))
        case .arc:
            // Arc similarities preserve exact Gram predicates and the
            // independent approximate-input provenance cap.
            return .geometry(try MathArcSource.image(base: geometry, matrix: matrix(exact: true),
                translation: SpatialMath.point(t, exact: true), inputExact: exact).object())
        case .ellipse where name == "rotate" && (m[0][0] != 1 || !m[1][0].isZero):
            // This is a rotation, not an arbitrary matrix. Preserve the two
            // semiaxes, even when squaring them for a quadratic would overflow.
            let direction = try MathGeometryObject.rotatedEllipseDirection(
                geometry.parameters[2].requireReal(), cosine: m[0][0], sine: m[1][0])
            return .geometry(try MathGeometryObject(kind: .ellipse, points: [point(geometry.points[0])],
                parameters: [geometry.parameters[0], geometry.parameters[1], .real(direction)]))
        case .ellipse, .hyperbola, .parabola, .conic:
            guard let backend else { throw MathError.unsupported("A conic/arc transformation requires the numerical geometry backend") }
            return try checked(backend(.transform, [original, .matrix(matrix(exact: exact)),
                                                     .point(SpatialMath.point(t, exact: true))]))
        }
    }
}

extension MathGeometryObject {
    /// The axis turns by the directed angle of (cosine, sine). Measure
    /// from the reflected original axis to add the two directions modulo
    /// a turn. This avoids adding a small turn to a huge radian coordinate.
    package static func rotatedEllipseDirection(_ original: Double, cosine: Rational,
                                                sine: Rational) throws -> Double {
        guard original.isFinite else { throw MathError.domain("Ellipse orientation must be finite") }
        let prior = try MathPoint([.real(cos(original)), .real(-sin(original))])
        let origin = try MathPoint([.integer(0), .integer(0)])
        let rotation = try MathPoint([.exact(cosine), .exact(sine)])
        return try GeometryMath.angleRadians(MathGeometryObject(kind: .directedAngle,
            points: [prior, origin, rotation], angleUnit: .radians))
    }
}
