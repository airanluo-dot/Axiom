import Foundation

extension MathPoint {
    public func scaled(by factor: MathValue) throws -> MathPoint { try SpatialMath.scalePoint(self, factor: factor) }
}

extension MathSegment {
    public var isDegenerate: Bool { get throws { try SpatialMath.differences(end, start).allSatisfy(\.isZero) } }
    public var length: MathValue { get throws { try SpatialMath.distance(start, end) } }

    /// Interpolate the supplied coordinates before their single final projection.
    /// The caller chooses whether the parameter is constrained to the segment.
    public func interpolated(at parameter: MathValue) throws -> MathPoint {
        let t = try SpatialMath.rational(parameter)
        let delta = try SpatialMath.differences(end, start)
        let origin = try start.coordinates.map(SpatialMath.rational)
        let projected = try SpatialMath.point(zip(origin, delta).map { $0 + $1 * t },
                                              exact: isExact && parameter.isExact)
        var coordinates = projected.coordinates
        for index in coordinates.indices {
            guard case .real(let rounded) = coordinates[index], rounded == 0 else { continue }
            // Rational zero has no sign. Restore only the supplied binary64
            // endpoint bits or an unchanged, identically signed real zero axis.
            // Projection still determines types and rejects nonzero underflow.
            if t.isZero, case .real(let first) = start.coordinates[index], first == 0 {
                coordinates[index] = .real(first)
            } else if t == 1, case .real(let last) = end.coordinates[index], last == 0 {
                coordinates[index] = .real(last)
            } else if case .real(let first) = start.coordinates[index],
                      case .real(let last) = end.coordinates[index],
                      first == 0, first.bitPattern == last.bitPattern {
                coordinates[index] = .real(first)
            }
        }
        return try MathPoint(coordinates)
    }

    /// Closest parameter on the closed segment. The dot products and ratio
    /// remain exact until after clamping, including opposite finite endpoints.
    public func closestParameter(to point: MathPoint) throws -> MathValue {
        let direction = try SpatialMath.differences(end, start)
        let displacement = try SpatialMath.differences(point, start)
        let denominator = try SpatialMath.dotRationals(direction, direction)
        guard !denominator.isZero else { throw MathError.domain("A zero-length segment has no unique drag parameter") }
        let numerator = try SpatialMath.dotRationals(displacement, direction)
        let parameter = try numerator.divided(by: denominator)
        return try SpatialMath.value(min(1, max(0, parameter)), exact: isExact && point.isExact)
    }
}

extension MathVector {
    public var isDegenerate: Bool { get throws { try SpatialMath.differences(end, start).allSatisfy(\.isZero) } }
    /// Measures the anchored vector's direction as a point. This is an
    /// explicit displacement operation, not implicit free-vector rebasing.
    public var unitDisplacement: MathPoint {
        get throws { try SpatialMath.normalizedCoordinates(SpatialMath.differences(end, start), exact: isExact) }
    }
    /// Computes |factor| times the length before binary64 conversion, so a
    /// representable scaled length does not require a representable full length.
    public func scaledLength(by factor: MathValue) throws -> MathValue {
        try SpatialMath.norm(SpatialMath.differences(end, start), exact: isExact && factor.isExact, factor: SpatialMath.rational(factor))
    }
}

extension MathTriangle {
    public var isDegenerate: Bool {
        get throws {
            let a = try SpatialMath.differences(vertices[1], vertices[0])
            let b = try SpatialMath.differences(vertices[2], vertices[0])
            if dimension == 2 { return (a[0] * b[1] - a[1] * b[0]).isZero }
            return try SpatialMath.crossRationals(a, b).allSatisfy(\.isZero)
        }
    }
    /// The oriented unit normal follows the stored vertex order. Degenerate
    /// triangles have no unique normal and fail explicitly.
    public var unitNormal: MathPoint {
        get throws {
            guard dimension == 3 else { throw MathError.dimensionMismatch("A spatial unit normal requires a three-dimensional triangle") }
            let a = try SpatialMath.differences(vertices[1], vertices[0])
            let b = try SpatialMath.differences(vertices[2], vertices[0])
            return try SpatialMath.normalizedCoordinates(SpatialMath.crossRationals(a, b), exact: isExact)
        }
    }
}
