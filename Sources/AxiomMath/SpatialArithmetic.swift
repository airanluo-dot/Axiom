import Foundation

// Euclidean dot/cross products and triangle-area identities:
// https://openstax.org/books/calculus-volume-3/pages/2-3-the-dot-product
// https://openstax.org/books/calculus-volume-3/pages/2-4-the-cross-product

/// Small-dimensional geometry can afford exact accumulation of its supplied
/// scalars. A binary64 input is represented by its actual IEEE value while
/// accumulating, then rounded back to binary64; it is never labeled exact.
enum SpatialMath {
    static func validateReal(_ value: MathValue) throws {
        switch value {
        case .exact, .real, .regressionParameter: _ = try checked(value)
        case .complex(let number) where number.imaginary == 0: _ = try checked(value)
        case .geometry(let angle) where angle.isAngle: _ = try angle.measure
        default: throw MathError.notReal("Geometry coordinates and scale factors require real scalars")
        }
    }
    static func isZero(_ value: MathValue) -> Bool {
        switch value {
        case .exact(let number): return number.isZero
        case .real(let number): return number == 0
        case .complex(let number): return number.real == 0 && number.imaginary == 0
        case .regressionParameter(let parameter): return parameter.estimate == 0
        case .geometry(let angle) where angle.isAngle: return angle.scalarValue == 0
        default: return false
        }
    }
    static func rational(_ value: MathValue) throws -> Rational {
        try validateReal(value)
        if case .exact(let number) = value { return number }
        let number = try value.requireReal()
        if number == 0 { return 0 }
        let bits = number.bitPattern
        let exponentBits = Int((bits >> 52) & 0x7ff)
        let mantissa = bits & 0x000f_ffff_ffff_ffff
        let significand = exponentBits == 0 ? mantissa : (mantissa | (1 << 52))
        let exponent = exponentBits == 0 ? -1074 : exponentBits - 1023 - 52
        var numerator = BigInteger(Int64(significand))
        if bits >> 63 != 0 { numerator = -numerator }
        if exponent >= 0 { return Rational(try numerator * BigInteger(2).power(exponent)) }
        return try Rational(numerator, BigInteger(2).power(-exponent))
    }
    static func value(_ number: Rational, exact: Bool) throws -> MathValue {
        _ = try checked(.exact(number))
        if exact { return .exact(number) }
        let result = try number.roundedBinary64()
        guard result.isFinite, result != 0 || number.isZero else {
            throw MathError.resourceLimit("The geometry result is outside binary64 range; use exact coordinates or high-precision scalar arithmetic")
        }
        return .real(result)
    }
    static func point(_ coordinates: [Rational], exact: Bool) throws -> MathPoint {
        try MathPoint(coordinates.map { try value($0, exact: exact) })
    }
    static func equalPoint(_ a: MathPoint, _ b: MathPoint) throws -> Bool {
        guard a.dimension == b.dimension else { return false }
        return try zip(a.coordinates, b.coordinates).allSatisfy { try truth(arithmetic("=", $0, $1)) }
    }
    static func sameDimension(_ a: MathPoint, _ b: MathPoint) throws {
        guard a.dimension == b.dimension else { throw MathError.dimensionMismatch("Point dimensions must match") }
    }
    static func add(_ a: MathPoint, _ b: MathPoint) throws -> MathPoint {
        try sameDimension(a, b)
        return try MathPoint(zip(a.coordinates, b.coordinates).map { left, right in
            try value(rational(left) + rational(right), exact: left.isExact && right.isExact)
        })
    }
    static func difference(_ a: MathPoint, _ b: MathPoint) throws -> MathPoint {
        try sameDimension(a, b)
        return try MathPoint(zip(a.coordinates, b.coordinates).map { left, right in
            try value(rational(left) - rational(right), exact: left.isExact && right.isExact)
        })
    }
    static func differences(_ a: MathPoint, _ b: MathPoint) throws -> [Rational] {
        try sameDimension(a, b)
        return try zip(a.coordinates, b.coordinates).map { try rational($0) - rational($1) }
    }
    static func midpoint(_ a: MathPoint, _ b: MathPoint) throws -> MathPoint {
        try sameDimension(a, b)
        return try MathPoint(zip(a.coordinates, b.coordinates).map { left, right in
            try value((rational(left) + rational(right)).divided(by: 2), exact: left.isExact && right.isExact)
        })
    }
    static func scalePoint(_ point: MathPoint, factor: MathValue) throws -> MathPoint {
        let coefficient = try rational(factor)
        return try MathPoint(point.coordinates.map { coordinate in
            try value(rational(coordinate) * coefficient, exact: coordinate.isExact && factor.isExact)
        })
    }
    static func dotRationals(_ a: [Rational], _ b: [Rational]) throws -> Rational {
        guard a.count == b.count else { throw MathError.dimensionMismatch("Vector dimensions must match") }
        var result: Rational = 0
        for (left, right) in zip(a, b) { try Task.checkCancellation(); result = result + left * right; _ = try checked(.exact(result)) }
        return result
    }
    static func crossRationals(_ a: [Rational], _ b: [Rational]) throws -> [Rational] {
        guard a.count == 3, b.count == 3 else { throw MathError.dimensionMismatch("The cross product requires three dimensions") }
        return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
    }
    static func rationalLength(_ squared: Rational) throws -> Rational? {
        let numerator = try squared.numerator.squareRoot(), denominator = try squared.denominator.squareRoot()
        guard numerator.remainder.isZero && denominator.remainder.isZero else { return nil }
        return try Rational(numerator.root, denominator.root)
    }
    static func norm(_ coordinates: [Rational], exact: Bool, factor: Rational = 1) throws -> MathValue {
        try Task.checkCancellation()
        let squared = try dotRationals(coordinates, coordinates) * factor * factor
        _ = try checked(.exact(squared))
        if let length = try rationalLength(squared) { return try value(length, exact: exact) }
        return .real(try squared.squareRootApproximation())
    }
    static func distance(_ a: MathPoint, _ b: MathPoint) throws -> MathValue {
        try norm(differences(a, b), exact: a.isExact && b.isExact)
    }
    static func magnitude(_ value: MathValue) throws -> MathValue {
        if let point = value.pointValue { return try norm(point.coordinates.map(rational), exact: point.isExact) }
        if let vector = value.vectorValue { return try distance(vector.start, vector.end) }
        if let segment = value.segmentValue { return try distance(segment.start, segment.end) }
        throw MathError.domain("Magnitude requires a point, vector or segment")
    }
    static func freePoint(_ value: MathValue) throws -> MathPoint {
        if let point = value.pointValue { return point }
        if let vector = value.vectorValue {
            guard vector.isBasedAtOrigin else { throw MathError.domain("Vector algebra requires an origin-based vector; use vector(v) to rebase it or v.displacement for its displacement point") }
            return vector.end
        }
        throw MathError.domain("This operation requires a point or an origin-based vector")
    }
    static func normalized(_ original: MathValue) throws -> MathValue {
        let p = try freePoint(original), coordinates = try p.coordinates.map(rational)
        let result = try normalizedCoordinates(coordinates, exact: p.isExact)
        if original.vectorValue != nil { return .spatial(.vector(try MathVector(displacement: result))) }
        return .point(result)
    }
    static func normalizedCoordinates(_ coordinates: [Rational], exact: Bool) throws -> MathPoint {
        guard let largest = coordinates.map({ $0.numerator.isNegative ? -$0 : $0 }).max(), !largest.isZero else {
            throw MathError.domain("The zero vector or origin has no normalized direction")
        }
        // Normalize after exact rescaling, so a valid direction is not lost
        // merely because the unnormalized length overflows binary64.
        let scaled = try coordinates.map { try $0.divided(by: largest) }
        let squared = try dotRationals(scaled, scaled)
        if let length = try rationalLength(squared) {
            return try point(scaled.map { try $0.divided(by: length) }, exact: exact)
        }
        // Each component is sign(v_i) * sqrt(v_i² / sum(v_j²)). Keep
        // the ratio exact, avoiding a rounded length before division.
        return try MathPoint(scaled.map { component in
            let ratio = try (component * component).divided(by: squared)
            let magnitude = try ratio.squareRootApproximation()
            return .real(component < 0 ? -magnitude : magnitude)
        })
    }
    static func area(_ triangle: MathTriangle) throws -> MathValue {
        let a = try differences(triangle.vertices[1], triangle.vertices[0])
        let b = try differences(triangle.vertices[2], triangle.vertices[0])
        if triangle.dimension == 2 {
            let determinant = a[0] * b[1] - a[1] * b[0]
            let magnitude = determinant.numerator.isNegative ? -determinant : determinant
            return try value(magnitude.divided(by: 2), exact: triangle.isExact)
        }
        return try norm(crossRationals(a, b), exact: triangle.isExact, factor: Rational(1).divided(by: 2))
    }
    static func perimeter(_ triangle: MathTriangle) throws -> MathValue {
        let squares = try (0..<3).map { index -> Rational in
            let delta = try differences(triangle.vertices[index], triangle.vertices[(index + 1) % 3])
            return try dotRationals(delta, delta)
        }
        let exactLengths = try squares.compactMap(rationalLength)
        if exactLengths.count == 3 {
            return try value(exactLengths.reduce(0, +), exact: triangle.isExact)
        }
        // Enclose the sum before projection. The three separate binary64
        // lengths can lose a representable perimeter even for finite inputs.
        var projection = MathEngine()
        projection.constants = ["a": .exact(squares[0]), "b": .exact(squares[1]), "c": .exact(squares[2])]
        return .real(try projection.highPrecisionBinary64("builtin(sqrt,a)+builtin(sqrt,b)+builtin(sqrt,c)"))
    }
    static func transformPoint(_ point: MathPoint, matrix: MathMatrix) throws -> MathPoint {
        guard matrix.columnCount == point.dimension, matrix.rowCount == 2 || matrix.rowCount == 3 else {
            throw MathError.dimensionMismatch("A point transformation requires two or three output rows and one column per input coordinate")
        }
        let coordinates = try point.coordinates.map(rational)
        return try MathPoint(matrix.values.map { row in
            try value(dotRationals(row.map(rational), coordinates), exact: point.isExact && row.allSatisfy(\.isExact))
        })
    }
    static func equalGeometry(_ a: MathSpatialPrimitive, _ b: MathSpatialPrimitive) throws -> Bool {
        switch (a, b) {
        case (.segment(let x), .segment(let y)): return try equalPoint(x.start, y.start) && equalPoint(x.end, y.end)
        case (.vector(let x), .vector(let y)): return try equalPoint(x.start, y.start) && equalPoint(x.end, y.end)
        case (.triangle(let x), .triangle(let y)): return try zip(x.vertices, y.vertices).allSatisfy { try equalPoint($0, $1) }
        case (.sphere(let x), .sphere(let y)): return try equalPoint(x.center, y.center) && truth(arithmetic("=", x.radius, y.radius))
        default: return false
        }
    }
}

/// Called after list broadcasting and before the point/matrix scalar dispatch.
/// Unknown scalar operations return nil; invalid geometric operations fail.
func spatialArithmetic(_ operation: String, _ a: MathValue, _ b: MathValue) throws -> MathValue? {
    if operation == "*", let matrix = a.matrixValue, b.pointValue != nil || b.spatialValue != nil {
        return try SpatialMath.transform(b, matrix: matrix)
    }
    guard a.spatialValue != nil || b.spatialValue != nil else { return nil }
    try Task.checkCancellation()
    if operation == "=" || operation == "!=" {
        let equal: Bool
        if let left = a.spatialValue, let right = b.spatialValue { equal = try SpatialMath.equalGeometry(left, right) } else { equal = false }
        return .boolean(operation == "=" ? equal : !equal)
    }
    if let left = a.vectorValue, let right = b.vectorValue, operation == "+" || operation == "-" {
        let x = try SpatialMath.freePoint(a), y = try SpatialMath.freePoint(b)
        guard left.dimension == right.dimension else { throw MathError.dimensionMismatch("Vector dimensions must match") }
        let end: MathPoint
        if operation == "+" { end = try SpatialMath.add(x, y) } else { end = try SpatialMath.difference(x, y) }
        return .spatial(.vector(try MathVector(displacement: end)))
    }
    if a.spatialValue != nil, let point = b.pointValue, operation == "+" || operation == "-" {
        return try SpatialMath.translate(a, by: operation == "+" ? point : SpatialMath.scalePoint(point, factor: .integer(-1)))
    }
    if let point = a.pointValue, b.spatialValue != nil, operation == "+" { return try SpatialMath.translate(b, by: point) }
    if a.spatialValue != nil, operation == "*" || operation == "/", b.pointValue == nil, b.spatialValue == nil, b.matrixValue == nil {
        if operation == "/" { return try SpatialMath.divide(a, by: b) }
        return try SpatialMath.dilate(a, center: .origin(dimension: a.spatialValue!.dimension), factor: b)
    }
    if b.spatialValue != nil, operation == "*", a.pointValue == nil, a.spatialValue == nil, a.matrixValue == nil {
        return try SpatialMath.dilate(b, center: .origin(dimension: b.spatialValue!.dimension), factor: a)
    }
    throw MathError.domain("This geometric operation is undefined. Use dot/cross for origin-based vectors, a point for translation, or a left matrix/scalar for a transformation")
}
