import Foundation

/// A closed segment, including the degenerate segment whose endpoints coincide.
/// Coordinates are immutable mathematical values; no renderer representation is stored.
public struct MathSegment: Codable, Sendable, Equatable, CustomStringConvertible {
    public let start: MathPoint
    public let end: MathPoint
    public var dimension: Int { start.dimension }
    public var isExact: Bool { start.isExact && end.isExact }
    public var vertices: [MathPoint] { [start, end] }
    public init(start: MathPoint, end: MathPoint) throws {
        guard start.dimension == end.dimension else { throw MathError.dimensionMismatch("Segment endpoints must have the same dimension") }
        self.start = start; self.end = end
    }
    private enum CodingKeys: String, CodingKey { case start, end }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(start: values.decode(MathPoint.self, forKey: .start), end: values.decode(MathPoint.self, forKey: .end))
    }
    public var description: String { "segment(\(start), \(end))" }
}

/// An ordered triangle in two or three dimensions. Collinear or repeated
/// vertices remain valid data and have zero area; no fictitious face normal is created.
public struct MathTriangle: Codable, Sendable, Equatable, CustomStringConvertible {
    public let vertices: [MathPoint]
    public var dimension: Int { vertices[0].dimension }
    public var isExact: Bool { vertices.allSatisfy(\.isExact) }
    public init(vertices: [MathPoint]) throws {
        guard vertices.count == 3 else { throw MathError.dimensionMismatch("A triangle requires exactly three vertices") }
        guard vertices.allSatisfy({ $0.dimension == vertices[0].dimension }) else { throw MathError.dimensionMismatch("Triangle vertices must have the same dimension") }
        self.vertices = vertices
    }
    private enum CodingKeys: String, CodingKey { case vertices }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(vertices: values.decode([MathPoint].self, forKey: .vertices))
    }
    public var description: String { "triangle(" + vertices.map(\.description).joined(separator: ", ") + ")" }
}

/// The spherical surface with a nonnegative real radius. Radius zero is the
/// singleton center. A nonuniform linear image is not represented as a sphere.
public struct MathSphere: Codable, Sendable, Equatable, CustomStringConvertible {
    public let center: MathPoint
    public let radius: MathValue
    public var dimension: Int { 3 }
    public var isExact: Bool { center.isExact && radius.isExact }
    public init(center: MathPoint, radius: MathValue) throws {
        guard center.dimension == 3 else { throw MathError.dimensionMismatch("A sphere requires a three-dimensional center") }
        try SpatialMath.validateReal(radius)
        guard !(try SpatialMath.rational(radius)).numerator.isNegative else { throw MathError.domain("A sphere radius must be nonnegative; radius zero denotes its center") }
        self.center = center; self.radius = radius
    }
    private enum CodingKeys: String, CodingKey { case center, radius }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(center: values.decode(MathPoint.self, forKey: .center), radius: values.decode(MathValue.self, forKey: .radius))
    }
    public var description: String { "sphere(\(center), \(radius))" }
}

/// A drawn, anchored vector. Origin-based vectors additionally support free
/// vector algebra. `vector(v)` explicitly rebases a drawn vector at the origin.
public struct MathVector: Codable, Sendable, Equatable, CustomStringConvertible {
    public let start: MathPoint
    public let end: MathPoint
    public var dimension: Int { start.dimension }
    public var isExact: Bool { start.isExact && end.isExact }
    public var isBasedAtOrigin: Bool { start.isOrigin }
    public var displacement: MathPoint { get throws { try SpatialMath.difference(end, start) } }
    public init(start: MathPoint, end: MathPoint) throws {
        guard start.dimension == end.dimension else { throw MathError.dimensionMismatch("Vector endpoints must have the same dimension") }
        self.start = start; self.end = end
    }
    public init(displacement: MathPoint) throws { try self.init(start: .origin(dimension: displacement.dimension), end: displacement) }
    private enum CodingKeys: String, CodingKey { case start, end }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(start: values.decode(MathPoint.self, forKey: .start), end: values.decode(MathPoint.self, forKey: .end))
    }
    public var description: String { "vector(\(start), \(end))" }
}

/// Geometry is an atomic value, distinct from its coordinate lists and from a
/// point. The validating payload decoders reject inconsistent dimensions.
public enum MathSpatialPrimitive: Codable, Sendable, Equatable, CustomStringConvertible {
    case segment(MathSegment)
    case triangle(MathTriangle)
    case sphere(MathSphere)
    case vector(MathVector)

    public var dimension: Int {
        switch self { case .segment(let value): return value.dimension; case .triangle(let value): return value.dimension; case .sphere: return 3; case .vector(let value): return value.dimension }
    }
    public var isExact: Bool {
        switch self { case .segment(let value): return value.isExact; case .triangle(let value): return value.isExact; case .sphere(let value): return value.isExact; case .vector(let value): return value.isExact }
    }
    public var description: String {
        switch self { case .segment(let value): return value.description; case .triangle(let value): return value.description; case .sphere(let value): return value.description; case .vector(let value): return value.description }
    }
    public func translated(by displacement: MathPoint) throws -> MathSpatialPrimitive {
        guard case .spatial(let result) = try SpatialMath.translate(.spatial(self), by: displacement) else { throw MathError.domain("A geometry translation must return geometry") }
        return result
    }
    public func dilated(by factor: MathValue, about center: MathPoint) throws -> MathSpatialPrimitive {
        guard case .spatial(let result) = try SpatialMath.dilate(.spatial(self), center: center, factor: factor) else { throw MathError.domain("A geometry dilation must return geometry") }
        return result
    }
    /// Matrix dimensions must match the point dimension, and output dimension
    /// must be two or three. Spheres require a proved uniform 3D similarity.
    public func transformed(by matrix: MathMatrix) throws -> MathSpatialPrimitive {
        guard case .spatial(let result) = try SpatialMath.transform(.spatial(self), matrix: matrix) else { throw MathError.domain("A geometry transformation must return geometry") }
        return result
    }
}
