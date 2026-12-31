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
        return try MathGeometryObject(kind: .line, parameters: coefficients.map { try SpatialMath.value($0, exact: first.isExact && second.isExact) })
    }
    static func supportingLine(_ value: MathValue) throws -> MathGeometryObject {
        if let object = value.geometryValue {
            if object.kind == .line { return object }
            if object.kind == .ray {
                let origin = try object.points[0].coordinates.map(SpatialMath.rational)
                let direction = try object.points[1].coordinates.map(SpatialMath.rational)
                let coefficients = [-direction[1], direction[0], direction[1] * origin[0] - direction[0] * origin[1]]
                return try MathGeometryObject(kind: .line, parameters: coefficients.map { try SpatialMath.value($0, exact: object.isExact) })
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
        return try MathGeometryObject(kind: .line, parameters: result.map { try SpatialMath.value($0, exact: line.isExact && point.isExact) })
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
        return try MathGeometryObject(kind: .circle, points: [center], parameters: [SpatialMath.distance(center, first)])
    }
    static func angleProducts(_ value: MathGeometryObject) throws -> (cross: Rational, dot: Rational) {
        guard value.isAngle else { throw MathError.domain("An angle object is required") }
        let a = try SpatialMath.differences(value.points[0], value.points[1])
        let b = try SpatialMath.differences(value.points[2], value.points[1])
        return (a[0]*b[1] - a[1]*b[0], a[0]*b[0] + a[1]*b[1])
    }
    static func angleRadians(_ value: MathGeometryObject) throws -> Double {
        // Retain the exact orientation even when the display angle rounds
        // onto a quadrant boundary.
        let (cross, dot) = try angleProducts(value)
        let magnitudeCross = cross.numerator.isNegative ? -cross : cross
        let magnitudeDot = dot.numerator.isNegative ? -dot : dot
        let scale = max(magnitudeCross, magnitudeDot)
        guard !scale.isZero else { throw MathError.domain("An angle requires nonzero rays") }
        var result = atan2(try cross.divided(by: scale).binary64(), try dot.divided(by: scale).binary64())
        if value.kind == .angle { result = abs(result) }
        return result + Double(value.turns) * 2 * Double.pi
    }
    static func angleMeasure(_ value: MathGeometryObject) throws -> Double {
        let radians = try angleRadians(value)
        return value.angleUnit == .degrees ? radians * (180 / Double.pi) : radians
    }
    static func polygon(_ value: MathValue) throws -> [MathPoint] {
        if let geometry = value.geometryValue, geometry.kind == .polygon { return geometry.points }
        if let triangle = value.triangleValue, triangle.dimension == 2 { return triangle.vertices }
        throw MathError.domain("A planar polygon or triangle is required")
    }
    static func signedArea(_ points: [MathPoint]) throws -> MathValue {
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
        return try SpatialMath.value(area.divided(by: 2), exact: points.allSatisfy(\.isExact))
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
        var result: MathValue = .integer(0)
        for index in points.indices {
            try Task.checkCancellation()
            result = try arithmetic("+", result, SpatialMath.distance(points[index], points[(index + 1) % points.count]))
        }
        // A two-point polygon is its one connecting segment, not a doubled edge.
        return points.count == 2 ? try arithmetic("/", result, .integer(2)) : result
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
