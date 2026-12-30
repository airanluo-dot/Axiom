import Foundation

/// Explicit 2D/3D points retain exact real coordinates. Lists, matrices, colors
/// and tuples are distinct types, so a list is never silently a point.
public struct MathPoint: Codable, Sendable, Equatable, CustomStringConvertible {
    public let coordinates: [MathValue]
    public var dimension: Int { coordinates.count }
    public var isExact: Bool { coordinates.allSatisfy(\.isExact) }
    public var x: MathValue { coordinates[0] }
    public var y: MathValue { coordinates[1] }
    public var z: MathValue? { dimension == 3 ? coordinates[2] : nil }
    /// Exact zero tests prevent a tiny nonzero rational from being mistaken
    /// for the origin after conversion to binary64.
    public var isOrigin: Bool { coordinates.allSatisfy(SpatialMath.isZero) }
    public init(_ coordinates: [MathValue]) throws {
        let coordinates = try coordinates.map { value -> MathValue in
            if let angle = value.geometryValue, angle.isAngle { return try angle.measure }
            return value
        }
        guard coordinates.count == 2 || coordinates.count == 3 else { throw MathError.dimensionMismatch("A point has two or three coordinates") }
        for coordinate in coordinates {
            switch coordinate {
            case .exact, .real, .regressionParameter: _ = try checked(coordinate)
            case .complex(let number) where number.imaginary == 0: _ = try checked(coordinate)
            default: throw MathError.notReal("Point coordinates must be real scalars")
            }
        }
        self.coordinates = coordinates
    }
    private enum CodingKeys: String, CodingKey { case coordinates }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(values.decode([MathValue].self, forKey: .coordinates))
    }
    public var description: String { "(" + coordinates.map(\.description).joined(separator: ", ") + ")" }
    public static func origin(dimension: Int) throws -> MathPoint {
        guard dimension == 2 || dimension == 3 else { throw MathError.dimensionMismatch("An origin has dimension two or three") }
        return try MathPoint(Array(repeating: .integer(0), count: dimension))
    }
    public func distance(to other: MathPoint) throws -> MathValue { try SpatialMath.distance(self, other) }
    public func midpoint(with other: MathPoint) throws -> MathPoint { try SpatialMath.midpoint(self, other) }
    public func translated(by displacement: MathPoint) throws -> MathPoint { try SpatialMath.add(self, displacement) }
    public func transformed(by matrix: MathMatrix) throws -> MathPoint { try SpatialMath.transformPoint(self, matrix: matrix) }
}

func pointArithmetic(_ operation: String, _ left: MathValue, _ right: MathValue) throws -> MathValue {
    if let a = left.pointValue, let b = right.pointValue {
        if operation == "=" || operation == "!=" {
            guard a.dimension == b.dimension else { return .boolean(operation == "!=") }
            let equal = try zip(a.coordinates, b.coordinates).allSatisfy { try truth(arithmetic("=", $0, $1)) }
            return .boolean(operation == "=" ? equal : !equal)
        }
        guard a.dimension == b.dimension else { throw MathError.dimensionMismatch("Point dimensions must match") }
        guard ["+", "-"].contains(operation) else { throw MathError.domain("Points support coordinate addition/subtraction and scalar multiplication/division") }
        if operation == "+" { return .point(try SpatialMath.add(a, b)) }
        return .point(try SpatialMath.difference(a, b))
    }
    if let point = left.pointValue, ["*", "/"].contains(operation) {
        if operation == "*" { return .point(try SpatialMath.scalePoint(point, factor: right)) }
        let divisor = try SpatialMath.rational(right)
        return .point(try MathPoint(point.coordinates.map { coordinate in
            try SpatialMath.value(SpatialMath.rational(coordinate).divided(by: divisor), exact: coordinate.isExact && right.isExact)
        }))
    }
    if let point = right.pointValue, operation == "*" {
        return .point(try SpatialMath.scalePoint(point, factor: left))
    }
    if operation == "=" || operation == "!=" { return .boolean(operation == "!=") }
    throw MathError.domain("This operation requires matching points or a point and a real scalar")
}
