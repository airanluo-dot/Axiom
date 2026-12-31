import Foundation

enum GeometryTransforms {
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
            let angle: Double
            if let geometry = arguments[2].geometryValue, geometry.isAngle { angle = try geometry.radians }
            else {
                let number = try arguments[2].requireReal()
                angle = options.angleUnit == .degrees ? number * (Double.pi / 180) : number
            }
            guard angle.isFinite else { throw MathError.domain("Rotation angle exceeds binary64 range") }
            let cosine = try SpatialMath.rational(.real(cos(angle))), sine = try SpatialMath.rational(.real(sin(angle)))
            m = [[cosine, -sine], [sine, cosine]]; exact = false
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
        // The arc support consumes the exact accumulated similarity. Its
        // inputExact cap separately retains approximate-input provenance;
        // rounding matrix entries first could manufacture a tiny shear.
        let preserveArc = original.geometryValue?.kind == .arc
        let matrix = try MathMatrix(m.map { row in try row.map { try SpatialMath.value($0, exact: preserveArc || exact) } })
        let translation = try SpatialMath.point(t, exact: preserveArc || exact)
        guard let geometry = original.geometryValue else {
            return try SpatialMath.translate(SpatialMath.transform(original, matrix: matrix), by: translation)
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
            let scale = try SpatialMath.norm([m[0][0], m[1][0]], exact: exact)
            return .geometry(try MathGeometryObject(kind: .circle, points: [point(geometry.points[0])],
                parameters: [arithmetic("*", geometry.parameters[0], scale)]))
        case .polygon:
            return .geometry(try MathGeometryObject(kind: .polygon, points: geometry.points.map { try point($0) }))
        case .angle, .directedAngle:
            let determinant = m[0][0] * m[1][1] - m[0][1] * m[1][0]
            let turns = geometry.kind == .directedAngle && determinant.numerator.isNegative ? -geometry.turns : geometry.turns
            return .geometry(try MathGeometryObject(kind: geometry.kind, points: geometry.points.map { try point($0) }, angleUnit: geometry.angleUnit, turns: turns))
        case .arc:
            return .geometry(try MathArcSource.image(base: geometry, matrix: matrix, translation: translation, inputExact: exact).object())
        case .ellipse, .hyperbola, .parabola, .conic:
            guard let backend else { throw MathError.unsupported("A conic/arc transformation requires the numerical geometry backend") }
            return try checked(backend(.transform, [original, .matrix(matrix), .point(translation)]))
        }
    }
}
