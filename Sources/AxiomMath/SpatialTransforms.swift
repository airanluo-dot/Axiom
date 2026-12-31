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
    static func rotate3d(_ value: MathValue, axis: MathVector, angle: MathValue, options: EvaluationOptions) throws -> MathValue {
        guard axis.dimension == 3 else { throw MathError.dimensionMismatch("A 3D rotation axis must have three-dimensional endpoints") }
        let unit = try normalizedCoordinates(differences(axis.end, axis.start), exact: axis.isExact)
        let trig = try sineCosine(angle, options: options)
        let u = try unit.coordinates.map(rational), sine = try rational(trig.sine), cosine = try rational(trig.cosine)
        let complement: Rational = 1 - cosine
        let skew: [[Rational]] = [[0, -u[2], u[1]], [u[2], 0, -u[0]], [-u[1], u[0], 0]]
        let exact = unit.isExact && trig.sine.isExact && trig.cosine.isExact
        var rows = [[MathValue]]()
        for i in 0..<3 {
            var row = [MathValue]()
            for j in 0..<3 {
                let identity: Rational = i == j ? cosine : 0
                row.append(try self.value(identity + complement * u[i] * u[j] + sine * skew[i][j], exact: exact))
            }
            rows.append(row)
        }
        let matrix = try MathMatrix(rows)
        // Rodrigues' formula defines a rotation. Its computed floating matrix
        // is not reclassified as an arbitrary exact matrix or as an ellipsoid.
        return try mapPoints(value, transform: { try affine($0, center: axis.start, matrix: matrix) }, sphereRadius: { $0 })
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
