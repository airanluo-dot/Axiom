import Foundation

/// Exact homogeneous line arithmetic and shoelace/dot-product measurements.
/// Binary64 inputs accumulate through their actual rational values and return
/// binary64 results; they are never relabeled as exact user measurements.
enum GeometryMath {
    static func point(_ value: MathValue) throws -> MathPoint {
        guard let point = value.pointValue, point.dimension == 2 else { throw MathError.dimensionMismatch("A two-dimensional point is required") }
        return point
    }
    static func line(_ first: MathPoint, _ second: MathPoint) throws -> MathGeometryObject {
        let a = try first.coordinates.map(SpatialMath.rational), b = try second.coordinates.map(SpatialMath.rational)
        guard first.dimension == 2, second.dimension == 2 else { throw MathError.dimensionMismatch("A planar line requires two-dimensional points") }
        let coefficients = [a[1] - b[1], b[0] - a[0], a[0] * b[1] - a[1] * b[0]]
        return try linearSupport(coefficients, exact: first.isExact && second.isExact)
    }

    private static func linearSupport(_ coefficients: [Rational], exact: Bool) throws -> MathGeometryObject {
        // Keep a common exact scale if a raw coefficient would overflow,
        // underflow or lose relative precision in the subnormal range.
        var values = coefficients
        if !exact {
            let least = try Rational(exactBinary64: Double.leastNormalMagnitude)
            let greatest = try Rational(exactBinary64: Double.greatestFiniteMagnitude)
            func magnitude(_ value: Rational) -> Rational { value < 0 ? -value : value }
            for value in coefficients { _ = try checked(.exact(value)) }
            if coefficients.contains(where: { !$0.isZero && (magnitude($0) < least || magnitude($0) > greatest) }) {
                let normal = max(magnitude(coefficients[0]), magnitude(coefficients[1]))
                guard !normal.isZero else { throw MathError.domain("A line requires a nonzero normal") }
                // A unit normal can be up to sqrt(2) times its largest component.
                let scale = magnitude(coefficients[2]) > normal * greatest ? 2 * normal : normal
                values = try coefficients.map { try $0.divided(by: scale) }
            }
        }
        return try MathGeometryObject(kind: .line, parameters: values.map { try SpatialMath.value($0, exact: exact) })
    }

    static func supportingLine(_ value: MathValue) throws -> MathGeometryObject {
        if let object = value.geometryValue {
            if object.kind == .line { return object }
            if object.kind == .ray {
                let origin = try object.points[0].coordinates.map(SpatialMath.rational)
                let direction = try object.points[1].coordinates.map(SpatialMath.rational)
                let coefficients = [-direction[1], direction[0], direction[1] * origin[0] - direction[0] * origin[1]]
                return try linearSupport(coefficients, exact: object.isExact)
            }
        }
        if let segment = value.segmentValue { return try line(segment.start, segment.end) }
        if let vector = value.vectorValue { return try line(vector.start, vector.end) }
        throw MathError.domain("A line, ray, segment or vector is required")
    }
    static func perpendicular(_ original: MathValue, through point: MathPoint, parallel: Bool) throws -> MathGeometryObject {
        let line = try supportingLine(original), coefficients = try line.parameters.map(SpatialMath.rational)
        let a = parallel ? coefficients[0] : -coefficients[1]
        let b = parallel ? coefficients[1] : coefficients[0]
        let xy = try point.coordinates.map(SpatialMath.rational)
        let result = [a, b, -(a * xy[0] + b * xy[1])]
        return try linearSupport(result, exact: line.isExact && point.isExact)
    }
    static func lineIntersections(_ first: MathGeometryObject, _ second: MathGeometryObject) throws -> [MathPoint] {
        let a = try first.parameters.map(SpatialMath.rational), b = try second.parameters.map(SpatialMath.rational)
        let determinant = a[0] * b[1] - a[1] * b[0]
        if determinant.isZero {
            if a[0] * b[2] == a[2] * b[0] && a[1] * b[2] == a[2] * b[1] {
                throw MathError.domain("Coincident lines have infinitely many intersection points")
            }
            return []
        }
        let x = try (a[1] * b[2] - a[2] * b[1]).divided(by: determinant)
        let y = try (a[2] * b[0] - a[0] * b[2]).divided(by: determinant)
        return [try SpatialMath.point([x, y], exact: first.isExact && second.isExact)]
    }
    /// Common rational circumcenter data, retained before a radius or point
    /// is projected for presentation. Arcs consume the same construction.
    static func circumcircleComponents(_ first: MathPoint, _ second: MathPoint, _ third: MathPoint) throws -> (center: [Rational], radiusSquared: Rational, orientation: Rational) {
        let u = try SpatialMath.differences(second, first), v = try SpatialMath.differences(third, first)
        let orientation = u[0] * v[1] - u[1] * v[0], determinant = 2 * orientation
        guard !determinant.isZero else { throw MathError.domain("Three distinct, noncollinear points are required for a circumcircle or arc") }
        let uu = try SpatialMath.dotRationals(u, u), vv = try SpatialMath.dotRationals(v, v)
        let dx = try (v[1] * uu - u[1] * vv).divided(by: determinant)
        let dy = try (u[0] * vv - v[0] * uu).divided(by: determinant)
        let initial = try first.coordinates.map(SpatialMath.rational)
        return ([initial[0] + dx, initial[1] + dy], dx * dx + dy * dy, orientation)
    }
    static func circumcircle(_ first: MathPoint, _ second: MathPoint, _ third: MathPoint) throws -> MathGeometryObject {
        let data = try circumcircleComponents(first, second, third)
        let exact = first.isExact && second.isExact && third.isExact
        let center = try SpatialMath.point(data.center, exact: exact)
        // The displayed center can round to one of the original points.
        // Compute the radius from the original rational displacement.
        _ = try checked(.exact(data.radiusSquared))
        let radius: MathValue
        if let exactLength = try SpatialMath.rationalLength(data.radiusSquared) {
            radius = try SpatialMath.value(exactLength, exact: exact)
        } else {
            radius = .real(try data.radiusSquared.squareRootApproximation())
        }
        return try MathGeometryObject(kind: .circle, points: [center], parameters: [radius])
    }
    static func angleProducts(_ value: MathGeometryObject) throws -> (cross: Rational, dot: Rational) {
        guard value.isAngle else { throw MathError.domain("An angle object is required") }
        let a = try SpatialMath.differences(value.points[0], value.points[1])
        let b = try SpatialMath.differences(value.points[2], value.points[1])
        return (a[0]*b[1] - a[1]*b[0], a[0]*b[0] + a[1]*b[1])
    }
    private static func projectedAngle(_ value: MathGeometryObject, degrees: Bool) throws -> Double {
        let (cross, dot) = try angleProducts(value)
        // The output unit must be applied before rounding near zero. An
        // angle may fit binary64 in degrees while its radian value does not.
        if value.turns == 0, dot > 0 {
            if cross.isZero { return 0 }
            let ratio = try cross.divided(by: dot)
            guard let angle = try ScalarElementary.exactUnary("atan", ratio, degrees: degrees) else {
                throw MathError.unsupported("The native arctangent projection is unavailable")
            }
            let result = try angle.requireReal()
            return value.kind == .angle ? abs(result) : result
        }
        // With a nonzero turn or an obtuse angle, only its orientation
        // near the principal-value cut can affect a tiny cross product.
        let magnitudeCross = cross.numerator.isNegative ? -cross : cross
        let magnitudeDot = dot.numerator.isNegative ? -dot : dot
        let scale = max(magnitudeCross, magnitudeDot)
        guard !scale.isZero else { throw MathError.domain("An angle requires nonzero rays") }
        var result = atan2(try cross.divided(by: scale).binary64(), try dot.divided(by: scale).binary64())
        if value.kind == .angle { result = abs(result) }
        return degrees ? result * (180 / Double.pi) + Double(value.turns) * 360
                       : result + Double(value.turns) * 2 * Double.pi
    }
    static func angleRadians(_ value: MathGeometryObject) throws -> Double {
        try projectedAngle(value, degrees: false)
    }
    static func angleMeasure(_ value: MathGeometryObject) throws -> Double {
        try projectedAngle(value, degrees: value.angleUnit == .degrees)
    }
    static func piMultiple(_ coefficient: Rational) throws -> MathValue {
        // radians(180q) = πq. Reuse the scalar Arb enclosure and project
        // the complete expression, including a subnormal final result.
        guard let result = try ScalarElementary.exactUnary("radians", 180 * coefficient, degrees: false) else {
            throw MathError.unsupported("The native radian projection is unavailable")
        }
        return result
    }
    static func polygon(_ value: MathValue) throws -> [MathPoint] {
        if let geometry = value.geometryValue, geometry.kind == .polygon { return geometry.points }
        if let triangle = value.triangleValue, triangle.dimension == 2 { return triangle.vertices }
        throw MathError.domain("A planar polygon or triangle is required")
    }
    static func twiceSignedArea(_ points: [MathPoint]) throws -> Rational {
        guard points.count >= 2 else { throw MathError.domain("At least two vertices are required") }
        let origin = points[0]
        let coordinates = try points.map { try SpatialMath.differences($0, origin) }
        var area: Rational = 0
        for index in points.indices {
            try Task.checkCancellation()
            let next = (index + 1) % points.count
            area = area + coordinates[index][0] * coordinates[next][1] - coordinates[index][1] * coordinates[next][0]
            _ = try checked(.exact(area))
        }
        return area
    }
    static func signedArea(_ points: [MathPoint]) throws -> MathValue {
        try SpatialMath.value(twiceSignedArea(points).divided(by: 2), exact: points.allSatisfy(\.isExact))
    }
    static func validateSimplePolygon(_ points: [MathPoint]) throws {
        if points.count <= 3 { return }
        guard points.count <= 2048 else { throw MathError.resourceLimit("Certified simple-polygon area/angles currently permit at most 2048 vertices; signedarea retains the ordered boundary sum") }
        let p = try points.map { try $0.coordinates.map(SpatialMath.rational) }
        func cross(_ a: [Rational], _ b: [Rational], _ c: [Rational]) -> Rational {
            (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
        }
        func contains(_ a: [Rational], _ b: [Rational], _ c: [Rational]) -> Bool {
            c[0] >= min(a[0], b[0]) && c[0] <= max(a[0], b[0]) && c[1] >= min(a[1], b[1]) && c[1] <= max(a[1], b[1])
        }
        for i in p.indices {
            try Task.checkCancellation()
            let nextI = (i + 1) % p.count
            for j in (i + 1)..<p.count {
                let nextJ = (j + 1) % p.count
                if nextI == j || nextJ == i { continue }
                let a = cross(p[i], p[nextI], p[j]), b = cross(p[i], p[nextI], p[nextJ])
                let c = cross(p[j], p[nextJ], p[i]), d = cross(p[j], p[nextJ], p[nextI])
                let proper = !a.isZero && !b.isZero && !c.isZero && !d.isZero && a.numerator.isNegative != b.numerator.isNegative && c.numerator.isNegative != d.numerator.isNegative
                let touching = a.isZero && contains(p[i], p[nextI], p[j]) || b.isZero && contains(p[i], p[nextI], p[nextJ])
                    || c.isZero && contains(p[j], p[nextJ], p[i]) || d.isZero && contains(p[j], p[nextJ], p[nextI])
                guard !proper && !touching else { throw MathError.domain("Area/interior angles require a simple polygon; this boundary intersects itself. signedarea returns its oriented boundary sum.") }
            }
        }
    }
    static func perimeter(_ points: [MathPoint]) throws -> MathValue {
        guard points.count >= 2 else { throw MathError.domain("A perimeter requires at least two vertices") }
        // A two-vertex polygon is the segment. Doubling then halving its
        // length can overflow even when the length is representable.
        if points.count == 2 { return try SpatialMath.distance(points[0], points[1]) }
        var rational: Rational = 0
        var radicals = [Rational: Int64]()
        for i in points.indices {
            try Task.checkCancellation()
            let delta = try SpatialMath.differences(points[i], points[(i + 1) % points.count])
            let square = try SpatialMath.dotRationals(delta, delta)
            if let length = try SpatialMath.rationalLength(square) {
                rational = rational + length
                _ = try checked(.exact(rational))
            } else {
                radicals[square, default: 0] += 1
            }
        }
        if radicals.isEmpty { return try SpatialMath.value(rational, exact: points.allSatisfy(\.isExact)) }
        // Sum outward MPFR bounds before projecting, including edges
        // shorter than the smallest positive binary64 value. A nonempty
        // radical sum has a strictly positive mathematical perimeter.
        var digits = 64
        while true {
            try Task.checkCancellation()
            let arithmetic = try DecimalArithmetic(digits: digits, requestedDigits: 24)
            var sum = try arithmetic.from(rational)
            for (square, count) in radicals {
                let edge = try arithmetic.elementary("sqrt", arithmetic.from(square))
                sum = try arithmetic.add(sum, arithmetic.multiplyInteger(edge, count))
            }
            let lower = try Rational(sum.lower, arithmetic.scale).binary64()
            let upper = try Rational(sum.upper, arithmetic.scale).binary64()
            if lower == upper {
                guard lower > 0, lower.isFinite else {
                    throw MathError.resourceLimit("The nonzero perimeter is outside finite nonzero binary64 range")
                }
                return .real(lower)
            }
            guard digits < 12_000 else {
                throw MathError.nonConvergence("The enclosed perimeter does not determine one binary64 result")
            }
            digits = min(12_000, max(digits * 2, arithmetic.requiredWorkingDigits + 8))
        }
    }
    static func rayGlider(_ ray: MathGeometryObject, parameter: MathValue) throws -> MathPoint {
        let distance = try SpatialMath.rational(parameter)
        guard distance >= 0 else { throw MathError.domain("A ray glider parameter must be nonnegative") }
        let origin = try ray.points[0].coordinates.map(SpatialMath.rational)
        let vector = try ray.points[1].coordinates.map(SpatialMath.rational)
        let exact = ray.isExact && parameter.isExact
        if distance.isZero { return try SpatialMath.point(origin, exact: exact) }
        let square = try SpatialMath.dotRationals(vector, vector)
        guard !square.isZero else { throw MathError.domain("A ray requires a nonzero direction") }
        if let length = try SpatialMath.rationalLength(square) {
            let factor = try distance.divided(by: length)
            return try SpatialMath.point(zip(origin, vector).map { $0 + $1 * factor }, exact: exact)
        }
        // Express each offset by its signed squared length. Even huge
        // direction components then cancel before floating-point conversion.
        var projection = MathEngine()
        return try MathPoint(zip(origin, vector).map { base, component in
            let offset = distance * component
            let magnitudeSquared = try (offset * offset).divided(by: square)
            projection.constants = ["u": .exact(base), "q": .exact(magnitudeSquared)]
            let source = offset < 0 ? "u-builtin(sqrt,q)" : "u+builtin(sqrt,q)"
            return .real(try projection.highPrecisionBinary64(source))
        })
    }
    static func angleBisector(_ angle: MathGeometryObject, external: Bool = false) throws -> MathGeometryObject {
        guard angle.isAngle else { throw MathError.domain("An angle object is required") }
        func direction(_ point: MathPoint) throws -> [Rational] {
            let v = try SpatialMath.differences(point, angle.points[1])
            let scale = max(v[0] < 0 ? -v[0] : v[0], v[1] < 0 ? -v[1] : v[1])
            guard !scale.isZero else { throw MathError.domain("An angle bisector needs nonzero rays") }
            return try v.map { try $0.divided(by: scale) }
        }
        let a = try direction(angle.points[0]), b = try direction(angle.points[2])
        let dot = try SpatialMath.dotRationals(a, b), cross = a[0]*b[1] - a[1]*b[0]
        var exact = angle.points.allSatisfy(\.isExact)
        var v: [Rational]
        if cross.isZero {
            // The positive half-turn convention bisects antipodal rays CCW.
            v = dot < 0 ? [-a[1], a[0]] : a
        } else {
            // For an obtuse angle use the difference of unit directions
            // followed by a signed quarter turn. This avoids cancellation
            // of the entire vector when the rays are almost opposite.
            let ratio = try SpatialMath.dotRationals(a,a).divided(by: SpatialMath.dotRationals(b,b))
            let signed = dot < 0 ? b.map { -$0 } : b
            if let scale = try SpatialMath.rationalLength(ratio) {
                v = [a[0] + signed[0]*scale, a[1] + signed[1]*scale]
            } else {
                exact = false
                var projection = MathEngine()
                v = try (0..<2).map { i in
                    projection.constants = ["u": .exact(a[i]), "w": .exact(signed[i]), "q": .exact(ratio)]
                    return try Rational(exactBinary64: projection.highPrecisionBinary64("u+w*builtin(sqrt,q)"))
                }
            }
            if dot < 0 { v = cross > 0 ? [-v[1], v[0]] : [v[1], -v[0]] }
        }
        if external { v = angle.kind == .angle && cross < 0 ? [v[1], -v[0]] : [-v[1], v[0]] }
        if !angle.turns.isMultiple(of: 2) { v = v.map { -$0 } }
        return try MathGeometryObject(kind: .ray, points: [angle.points[1], SpatialMath.point(v, exact: exact)])
    }
}

func geometryArithmetic(_ operation: String, _ left: MathValue, _ right: MathValue, matrixBackend: MatrixBackend? = nil) throws -> MathValue? {
    guard left.geometryValue != nil || right.geometryValue != nil else { return nil }
    let a = left.geometryValue, b = right.geometryValue
    // Angles participate in scalar operations in the unit carried by each
    // value. Other objects never masquerade as coordinate lists or numbers.
    if a?.isAngle == true || b?.isAngle == true {
        if a != nil && a?.isAngle != true || b != nil && b?.isAngle != true {
            throw MathError.domain("An angle measurement cannot be combined arithmetically with a non-angle object")
        }
        return try arithmetic(operation, a?.isAngle == true ? a!.measure : left, b?.isAngle == true ? b!.measure : right, matrixBackend: matrixBackend)
    }
    if operation == "*", let matrix = left.matrixValue, let b {
        return try GeometryTransforms.linearImage(b, by: matrix)
    }
    let implicit = (a ?? b).map { [.line, .ray, .circle, .polygon, .arc].contains($0.kind) } ?? false
    if implicit, operation == "+" || operation == "-" {
        if a != nil, let point = right.pointValue {
            let delta = try operation == "-" ? SpatialMath.scalePoint(point, factor: .integer(-1)) : point
            return try GeometryTransforms.apply("translate", [left, .point(delta)], options: .init(), backend: nil)
        }
        if operation == "+", b != nil, left.pointValue != nil {
            return try GeometryTransforms.apply("translate", [right, left], options: .init(), backend: nil)
        }
    }
    if implicit, operation == "*", (a == nil) != (b == nil) {
        let shape = a == nil ? right : left
        let factor = a == nil ? left : right
        try SpatialMath.validateReal(factor)
        return try GeometryTransforms.apply("dilate", [shape, .point(.origin(dimension: 2)), factor],
                                            options: .init(), backend: nil)
    }
    if operation == "=" || operation == "!=" {
        var equal = left == right
        if let a, let b, a.kind == .line, b.kind == .line {
            let x = try a.parameters.map(SpatialMath.rational), y = try b.parameters.map(SpatialMath.rational)
            equal = x[0] * y[1] == x[1] * y[0] && x[0] * y[2] == x[2] * y[0] && x[1] * y[2] == x[2] * y[1]
        }
        return .boolean(operation == "=" ? equal : !equal)
    }
    throw MathError.unsupported("Use an explicit geometric transformation for non-angle geometry objects")
}
