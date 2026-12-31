import Foundation

// Rotation derivation: Lynch and Park, Modern Robotics, section 3.2.3,
// https://modernrobotics.northwestern.edu/nu-gm-book-resource/3-2-3-exponential-coordinates-of-rotation-part-2-of-2/

extension SpatialMath {
    static func mapPoints(_ value: MathValue, transform: (MathPoint) throws -> MathPoint, sphereRadius: (MathValue) throws -> MathValue) throws -> MathValue {
        try Task.checkCancellation()
        if let point = value.pointValue { return .point(try transform(point)) }
        guard let geometry = value.spatialValue else { throw MathError.domain("A geometric transformation requires a point, segment, vector, triangle or sphere") }
        switch geometry {
        case .segment(let segment): return .spatial(.segment(try MathSegment(start: transform(segment.start), end: transform(segment.end))))
        case .vector(let vector): return .spatial(.vector(try MathVector(start: transform(vector.start), end: transform(vector.end))))
        case .triangle(let triangle): return .spatial(.triangle(try MathTriangle(vertices: triangle.vertices.map(transform))))
        case .sphere(let sphere): return .spatial(.sphere(try MathSphere(center: transform(sphere.center), radius: sphereRadius(sphere.radius))))
        }
    }
    static func translate(_ value: MathValue, by displacement: MathPoint) throws -> MathValue {
        try mapPoints(value, transform: { try add($0, displacement) }, sphereRadius: { $0 })
    }
    static func addDisplacement(_ point: MathPoint, from start: MathPoint, to end: MathPoint) throws -> MathPoint {
        try sameDimension(point, start); try sameDimension(start, end)
        return try MathPoint((0..<point.dimension).map { i in
            let p = point.coordinates[i], a = start.coordinates[i], b = end.coordinates[i]
            return try value(rational(p) + rational(b) - rational(a), exact: p.isExact && a.isExact && b.isExact)
        })
    }
    static func translate(_ value: MathValue, from start: MathPoint, to end: MathPoint) throws -> MathValue {
        try mapPoints(value, transform: { try addDisplacement($0, from: start, to: end) }, sphereRadius: { $0 })
    }
    static func dilate(_ value: MathValue, center: MathPoint, factor: MathValue) throws -> MathValue {
        let coefficient = try rational(factor)
        return try mapPoints(value, transform: { point in
            try sameDimension(point, center)
            return try MathPoint(zip(point.coordinates, center.coordinates).map { coordinate, origin in
                let a = try rational(coordinate), c = try rational(origin)
                return try self.value(c + coefficient * (a - c), exact: coordinate.isExact && origin.isExact && factor.isExact)
            })
        }, sphereRadius: { radius in
            let scale = coefficient.numerator.isNegative ? -coefficient : coefficient
            return try self.value(rational(radius) * scale, exact: radius.isExact && factor.isExact)
        })
    }
    static func divide(_ value: MathValue, by scalar: MathValue) throws -> MathValue {
        let divisor = try rational(scalar)
        guard !divisor.isZero else { throw MathError.divisionByZero }
        return try mapPoints(value, transform: { point in
            try MathPoint(point.coordinates.map { coordinate in
                try self.value(rational(coordinate).divided(by: divisor), exact: coordinate.isExact && scalar.isExact)
            })
        }, sphereRadius: { radius in
            let magnitude = divisor.numerator.isNegative ? -divisor : divisor
            return try self.value(rational(radius).divided(by: magnitude), exact: radius.isExact && scalar.isExact)
        })
    }
    static func transform(_ value: MathValue, matrix: MathMatrix) throws -> MathValue {
        var sphereScale: Rational?
        if let sphere = value.sphereValue {
            guard matrix.rowCount == 3, matrix.columnCount == 3 else { throw MathError.dimensionMismatch("A spherical surface requires a 3 by 3 similarity transformation") }
            // The image of a singleton is still a singleton even under a
            // nonuniform map; validate the real matrix via transformPoint.
            if isZero(sphere.radius) { sphereScale = 0 }
            else {
                let rows = try matrix.values.map { try $0.map(rational) }
                let columns = (0..<3).map { column in rows.map { $0[column] } }
                let squaredScale = try dotRationals(columns[0], columns[0])
                for i in 0..<3 {
                    for j in i..<3 {
                        let dot = try dotRationals(columns[i], columns[j])
                        guard dot == (i == j ? squaredScale : 0) else {
                            throw MathError.unsupported("This matrix is not a proved uniform similarity; its image of a sphere may be an ellipsoid. Use rotate/rotate3d/dilate for their defined transformations")
                        }
                    }
                }
                let numerator = try squaredScale.numerator.squareRoot(), denominator = try squaredScale.denominator.squareRoot()
                guard numerator.remainder.isZero && denominator.remainder.isZero else {
                    throw MathError.unsupported("The sphere's matrix scale has no exact rational representation")
                }
                sphereScale = try Rational(numerator.root, denominator.root)
            }
        }
        return try mapPoints(value, transform: { try transformPoint($0, matrix: matrix) }, sphereRadius: { radius in
            guard let scale = sphereScale else { throw MathError.unsupported("A sphere requires a uniform similarity transformation") }
            return try self.value(rational(radius) * scale, exact: radius.isExact && matrix.isExact)
        })
    }
    /// Degree angles are reduced as exact rationals before trig evaluation.
    /// Quadrantal degree rotations therefore preserve rational coordinates.
    static func sineCosine(_ angle: MathValue, options: EvaluationOptions) throws -> (sine: MathValue, cosine: MathValue) {
        let original = try rational(angle)
        if original.isZero { return (.integer(0), .integer(1)) }
        if options.angleUnit == .degrees {
            let turns = try original.divided(by: 360)
            let quotient = try turns.numerator.quotientAndRemainder(dividingBy: turns.denominator).quotient
            let reduced = original - Rational(quotient) * 360
            let quarters = try reduced.divided(by: 90)
            if quarters.isInteger, let rawIndex = quarters.numerator.int64Value {
                let index = Int((rawIndex % 4 + 4) % 4)
                let sine: [Int64] = [0, 1, 0, -1], cosine: [Int64] = [1, 0, -1, 0]
                return (.integer(sine[index]), .integer(cosine[index]))
            }
            let radians = try reduced.binary64() * (.pi / 180)
            guard radians.isFinite, radians != 0 || reduced.isZero else { throw MathError.resourceLimit("Rotation angle is below binary64 resolution") }
            return (.real(sin(radians)), .real(cos(radians)))
        }
        let radians = try angle.requireReal()
        return (.real(sin(radians)), .real(cos(radians)))
    }
    static func affine(_ point: MathPoint, center: MathPoint, matrix: MathMatrix) throws -> MathPoint {
        try sameDimension(point, center)
        guard matrix.rowCount == point.dimension, matrix.columnCount == point.dimension else { throw MathError.dimensionMismatch("Rotation matrix dimensions must match the point") }
        let offsets = try differences(point, center)
        return try MathPoint(matrix.values.enumerated().map { rowIndex, row in
            let transformed = try dotRationals(row.map(rational), offsets) + rational(center.coordinates[rowIndex])
            let exact = point.isExact && center.isExact && row.allSatisfy(\.isExact)
            return try value(transformed, exact: exact)
        })
    }
    static func rotate(_ value: MathValue, center: MathPoint, angle: MathValue, options: EvaluationOptions) throws -> MathValue {
        guard center.dimension == 2 else { throw MathError.dimensionMismatch("rotate uses a 2D center; use rotate3d with an axis vector in three dimensions") }
        let trig = try sineCosine(angle, options: options)
        let negativeSine = try self.value(-rational(trig.sine), exact: trig.sine.isExact)
        let matrix = try MathMatrix([[trig.cosine, negativeSine], [trig.sine, trig.cosine]])
        return try mapPoints(value, transform: { try affine($0, center: center, matrix: matrix) }, sphereRadius: { $0 })
    }
    /// Rodrigues needs cos(t) and the signed sin(t)/|axis|. Keeping
    /// sin²(t) rational permits an exact cancellation with |axis|² for
    /// quarter turns and multiples of 60 degrees.
    private static func rotationFactors(_ angle: MathValue, options: EvaluationOptions) throws
        -> (cosine: Rational, sineSquared: Rational, negative: Bool, exact: Bool) {
        let original = try rational(angle)
        if original.isZero { return (1, 0, false, angle.isExact) }
        if options.angleUnit == .degrees {
            let sixths = try original.divided(by: 60)
            if sixths.isInteger {
                let mod = try sixths.numerator.quotientAndRemainder(dividingBy: 6).remainder
                guard let raw = mod.int64Value else { throw MathError.nonConvergence("Angle reduction failed") }
                let sector = (raw + 6) % 6
                let twiceCosine: [Int64] = [2, 1, -1, -2, -1, 1]
                let cosine = try Rational(twiceCosine[Int(sector)]).divided(by: 2)
                return (cosine, 1 - cosine * cosine, sector > 3, angle.isExact)
            }
            if try original.divided(by: 90).isInteger {
                let pair = try sineCosine(angle, options: options)
                return (0, 1, try rational(pair.sine) < 0, angle.isExact)
            }
        }
        // Use the shared ordinary scalar builtins, including their exact-input
        // reduction and the configured angle unit. A user override is not a
        // new definition of the geometric rotation.
        let sine = try rational(BuiltinFunctions.apply("sin", [angle], options: options))
        let cosine = try rational(BuiltinFunctions.apply("cos", [angle], options: options))
        return (cosine, sine * sine, sine < 0, false)
    }

    static func rotate3d(_ value: MathValue, axis: MathVector, angle: MathValue, options: EvaluationOptions) throws -> MathValue {
        guard axis.dimension == 3 else { throw MathError.dimensionMismatch("A 3D rotation axis must have three-dimensional endpoints") }
        let direction = try differences(axis.end, axis.start)
        let normSquared = try dotRationals(direction, direction)
        guard !normSquared.isZero else { throw MathError.domain("The zero vector has no rotation axis") }
        let factors = try rotationFactors(angle, options: options)
        let skewSquare = try factors.sineSquared.divided(by: normSquared)
        let rationalSkew = try rationalLength(skewSquare)
        let origin = try axis.start.coordinates.map(rational)
        return try mapPoints(value, transform: { point in
            let delta = try differences(point, axis.start)
            let cross = try crossRationals(direction, delta)
            let along = try dotRationals(direction, delta).divided(by: normSquared)
            let exact = point.isExact && axis.isExact && factors.exact
            return try MathPoint((0..<3).map { i -> MathValue in
                let axisProjection = direction[i] * along
                let base = origin[i] + axisProjection + factors.cosine * (delta[i] - axisProjection)
                let component = factors.negative ? -cross[i] : cross[i]
                if component.isZero { return try self.value(base, exact: exact) }
                if let rationalSkew { return try self.value(base + rationalSkew * component, exact: exact) }
                let square = skewSquare * component * component
                if base.isZero {
                    let magnitude = try square.squareRootApproximation()
                    return .real(component < 0 ? -magnitude : magnitude)
                }
                var projection = MathEngine()
                projection.constants = ["a": .exact(base), "b": .exact(square)]
                let formula = component < 0 ? "a-builtin(sqrt,b)" : "a+builtin(sqrt,b)"
                return .real(try projection.highPrecisionBinary64(formula))
            })
        }, sphereRadius: { $0 })
    }
    static func reflect(_ value: MathValue, start: MathPoint, end: MathPoint) throws -> MathValue {
        try sameDimension(start, end)
        guard start.dimension == 2 else { throw MathError.dimensionMismatch("Line reflection requires a two-dimensional line") }
        let direction = try differences(end, start), squaredLength = try dotRationals(direction, direction)
        guard !squaredLength.isZero else { throw MathError.domain("A reflection line requires distinct endpoints") }
        return try mapPoints(value, transform: { point in
            try sameDimension(point, start)
            let offset = try differences(point, start)
            let factor = try (2 * dotRationals(direction, offset)).divided(by: squaredLength)
            let coordinates = try (0..<2).map { i in try rational(start.coordinates[i]) + factor * direction[i] - offset[i] }
            return try self.point(coordinates, exact: point.isExact && start.isExact && end.isExact)
        }, sphereRadius: { $0 })
    }
}
