import Foundation

/// Explicit 2D/3D points retain exact real coordinates. Lists, matrices, colors
/// and tuples are distinct types, so a list is never silently a point.
public struct MathPoint: Codable, Sendable, Equatable, CustomStringConvertible {
    public let coordinates: [MathValue]
    public var dimension: Int { coordinates.count }
    public var isExact: Bool { coordinates.allSatisfy(\.isExact) }
    public init(_ coordinates: [MathValue]) throws {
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
        return .point(try MathPoint(zip(a.coordinates, b.coordinates).map { try arithmetic(operation, $0, $1) }))
    }
    if let point = left.pointValue, ["*", "/"].contains(operation) {
        return .point(try MathPoint(point.coordinates.map { try arithmetic(operation, $0, right) }))
    }
    if let point = right.pointValue, operation == "*" {
        return .point(try MathPoint(point.coordinates.map { try arithmetic("*", left, $0) }))
    }
    if operation == "=" || operation == "!=" { return .boolean(operation == "!=") }
    throw MathError.domain("This operation requires matching points or a point and a real scalar")
}
