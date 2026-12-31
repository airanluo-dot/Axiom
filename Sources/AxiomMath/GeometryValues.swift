import Foundation

/// Two-dimensional objects that are not already represented by MathPoint or
/// MathSpatialPrimitive. The coordinate/parameter layout is stable public data,
/// not a renderer token or an opaque reference into a particular document.
public enum MathGeometryKind: String, Codable, Sendable, CaseIterable {
    case line, ray, circle, polygon, arc, ellipse, hyperbola, parabola, conic
    case angle, directedAngle
}

public struct MathGeometryObject: Codable, Equatable, Sendable, CustomStringConvertible {
    public let kind: MathGeometryKind
    public let points: [MathPoint]
    public let parameters: [MathValue]
    /// Only angle objects have a scalar interpretation. Their unit is retained
    /// in the value so a serialized result does not silently change its measure.
    public let angleUnit: AngleMode?
    public let turns: Int
    /// Validated closed-arc construction; absent in legacy raw-radian values.
    public let arcSource: MathArcSource?

    /// Layouts: line=[a,b,c]; ray=[origin,direction]; circle=[center],[radius];
    /// polygon=[vertices]; arc=[center],[radius,startRadians,sweepRadians];
    /// ellipse/hyperbola=[center],[axisA,axisB,rotationRadians];
    /// parabola=[vertex],[focalParameter,rotationRadians]; conic=[a,b,c,d,e,f];
    /// angle/directedAngle=[first,vertex,second], with an explicit scalar unit.
    public init(kind: MathGeometryKind, points: [MathPoint] = [], parameters: [MathValue] = [],
                angleUnit: AngleMode? = nil, turns: Int = 0, arcSource: MathArcSource? = nil) throws {
        try Task.checkCancellation()
        guard points.count <= 10_000, points.allSatisfy({ $0.dimension == 2 }) else {
            throw MathError.dimensionMismatch("Planar geometry requires two-dimensional points (at most 10,000 vertices)")
        }
        for parameter in parameters { try SpatialMath.validateReal(parameter) }
        func shape(_ pointCount: Int, _ parameterCount: Int) throws {
            guard points.count == pointCount, parameters.count == parameterCount else {
                throw MathError.dimensionMismatch("Invalid coordinate/parameter layout for \(kind.rawValue)")
            }
        }
        func positive(_ value: MathValue, allowZero: Bool = false) throws {
            let number = try SpatialMath.rational(value)
            guard !number.numerator.isNegative, allowZero || !number.isZero else {
                throw MathError.domain("\(kind.rawValue) requires \(allowZero ? "nonnegative" : "positive") size parameters")
            }
        }
        switch kind {
        case .line:
            try shape(0, 3)
            guard !SpatialMath.isZero(parameters[0]) || !SpatialMath.isZero(parameters[1]) else {
                throw MathError.domain("A line requires a nonzero normal")
            }
        case .ray:
            try shape(2, 0)
            guard !points[1].isOrigin else { throw MathError.domain("A ray requires a nonzero direction") }
        case .circle:
            try shape(1, 1); try positive(parameters[0], allowZero: true)
        case .polygon:
            guard points.count >= 2, parameters.isEmpty else { throw MathError.dimensionMismatch("A polygon requires at least two vertices") }
        case .arc:
            try shape(1, 3); try positive(parameters[0], allowZero: true)
            _ = try parameters[1].requireReal(); _ = try parameters[2].requireReal()
        case .ellipse, .hyperbola:
            try shape(1, 3); try positive(parameters[0]); try positive(parameters[1]); _ = try parameters[2].requireReal()
        case .parabola:
            try shape(1, 2)
            guard !SpatialMath.isZero(parameters[0]) else { throw MathError.domain("A parabola requires a nonzero focal parameter") }
            _ = try parameters[1].requireReal()
        case .conic:
            try shape(0, 6)
            guard parameters.prefix(3).contains(where: { !SpatialMath.isZero($0) }) else {
                throw MathError.domain("A conic requires at least one nonzero quadratic coefficient")
            }
        case .angle, .directedAngle:
            try shape(3, 0)
            guard angleUnit != nil, (-1000...1000).contains(turns) else {
                throw MathError.domain("An angle requires its explicit unit and a bounded number of full turns")
            }
            guard !(try SpatialMath.equalPoint(points[0], points[1])), !(try SpatialMath.equalPoint(points[2], points[1])) else {
                throw MathError.domain("An angle requires two nonzero rays at its vertex")
            }
        }
        if kind != .angle && kind != .directedAngle {
            guard angleUnit == nil, turns == 0 else { throw MathError.domain("Only angle objects carry a scalar unit or full-turn offset") }
        }
        var storedParameters = parameters
        if let arcSource {
            guard kind == .arc else { throw MathError.domain("Only an arc can carry an arc construction") }
            let display = try arcSource.descriptor().presentation()
            guard points == [display.center], parameters[0] == display.radius else {
                throw MathError.domain("Arc support does not match its validated construction; arbitrary provenance is not accepted")
            }
            // Angles are a drawing cache. Recompute them on decode rather
            // than making mathematical identity depend on a platform libm's
            // last bit. Closed boundaries are always taken from arcSource.
            storedParameters = [display.radius, .real(display.start), .real(display.sweep)]
        }
        self.arcSource = arcSource
        self.kind = kind; self.points = points; self.parameters = storedParameters
        self.angleUnit = angleUnit; self.turns = turns
    }

    private enum CodingKeys: String, CodingKey { case kind, points, parameters, angleUnit, turns, arcSource }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(kind: c.decode(MathGeometryKind.self, forKey: .kind),
                      points: c.decodeIfPresent([MathPoint].self, forKey: .points) ?? [],
                      parameters: c.decodeIfPresent([MathValue].self, forKey: .parameters) ?? [],
                      angleUnit: c.decodeIfPresent(AngleMode.self, forKey: .angleUnit),
                      turns: c.decodeIfPresent(Int.self, forKey: .turns) ?? 0,
                      arcSource: c.decodeIfPresent(MathArcSource.self, forKey: .arcSource))
    }
    public var dimension: Int { 2 }
    public var isAngle: Bool { kind == .angle || kind == .directedAngle }
    public var isExact: Bool { arcSource?.isExact ?? (!isAngle && points.allSatisfy(\.isExact) && parameters.allSatisfy(\.isExact)) }
    public var center: MathPoint? {
        [.circle, .arc, .ellipse, .hyperbola].contains(kind) ? points.first : nil
    }
    public var radius: MathValue? { [.circle, .arc].contains(kind) ? parameters.first : nil }
    public var vertices: [MathPoint]? { kind == .polygon || isAngle ? points : nil }
    public var scalarValue: Double? {
        guard isAngle else { return nil }
        return try? GeometryMath.angleMeasure(self)
    }
    public var radians: Double { get throws {
        guard isAngle else { throw MathError.domain("This geometry object is not an angle") }
        return try GeometryMath.angleRadians(self)
    } }
    public var measure: MathValue { get throws {
        guard isAngle else { throw MathError.domain("Only angle objects have a direct scalar measurement") }
        return .real(try GeometryMath.angleMeasure(self))
    } }

    /// A source-level constructor with explicit stored angular units. Use the
    /// arguments rather than parsing description when serializing typed values.
    public var constructor: (name: String, arguments: [MathValue]) {
        switch kind {
        case .line: return ("lineCoefficients", parameters)
        case .ray: return ("rayDirection", points.map(MathValue.point))
        case .circle: return ("circle", points.map(MathValue.point) + parameters)
        case .polygon: return ("polygon", [.list(points.map(MathValue.point))])
        case .arc: return arcSource?.constructor ?? ("arcRadians", points.map(MathValue.point) + parameters)
        case .ellipse: return ("ellipseRadians", points.map(MathValue.point) + parameters)
        case .hyperbola: return ("hyperbolaRadians", points.map(MathValue.point) + parameters)
        case .parabola: return ("parabolaRadians", points.map(MathValue.point) + parameters)
        case .conic: return ("conic", parameters)
        case .angle, .directedAngle:
            return ("angleObject", points.map(MathValue.point) + [.boolean(kind == .directedAngle), .integer(Int64(turns)), .boolean(angleUnit == .degrees)])
        }
    }
    public var description: String {
        let call = constructor
        return call.name + "(" + call.arguments.map(\.description).joined(separator: ", ") + ")"
    }
}

/// Operations requiring the independently implemented numerical geometry
/// module. Primitive constructors and exact affine arithmetic do not need it.
public enum GeometryBackendOperation: String, Codable, Sendable {
    case intersections, glider, circumcircle, arcThrough, transform
}
public typealias GeometryBackend = @Sendable (GeometryBackendOperation, [MathValue]) throws -> MathValue

extension MathEngine {
    public mutating func registerGeometryBackend(_ backend: @escaping GeometryBackend) { geometryBackend = backend }
}
