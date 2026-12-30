import Foundation

extension MathPoint {
    public func scaled(by factor: MathValue) throws -> MathPoint { try SpatialMath.scalePoint(self, factor: factor) }
}

extension MathSegment {
    public var isDegenerate: Bool { get throws { try SpatialMath.differences(end, start).allSatisfy(\.isZero) } }
    public var length: MathValue { get throws { try SpatialMath.distance(start, end) } }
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
