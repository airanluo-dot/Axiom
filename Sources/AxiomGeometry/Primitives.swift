import Foundation
import AxiomMath

public enum GeometryError: Error, LocalizedError, Sendable, CustomStringConvertible {
    case invalid(String), missingObject(String), wrongType(String), cyclicDependency(String), nonUniqueIntersection, noIntersection, unsupported(String)
    public var errorDescription: String? { description }
    public var description: String {
        switch self {
        case .invalid(let message), .unsupported(let message): message
        case .missingObject(let id): "Missing geometry object: \(id)."
        case .wrongType(let id): "Geometry object \(id) has the wrong type for this construction."
        case .cyclicDependency(let id): "Cyclic geometry construction involving \(id)."
        case .nonUniqueIntersection: "These objects have infinitely many intersection points."
        case .noIntersection: "These objects have no real intersection."
        }
    }
}
public struct GeometryPoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
    public var isFinite: Bool { x.isFinite && y.isFinite }
    public var length: Double { hypot(x, y) }
    var mathPoint: MathPoint { get throws { try MathPoint([.real(x), .real(y)]) } }
    init(projecting point: MathPoint) throws {
        self.init(x: try point.x.requireReal(), y: try point.y.requireReal())
    }
    func midpoint(with other: GeometryPoint) throws -> GeometryPoint {
        try GeometryPoint(projecting: mathPoint.midpoint(with: other.mathPoint))
    }
    public func distance(to other: GeometryPoint) -> Double { (self - other).length }
    public func dot(_ other: GeometryPoint) -> Double { x * other.x + y * other.y }
    public func cross(_ other: GeometryPoint) -> Double { x * other.y - y * other.x }
    public static func + (lhs: Self, rhs: Self) -> Self { Self(x: lhs.x + rhs.x, y: lhs.y + rhs.y) }
    public static func - (lhs: Self, rhs: Self) -> Self { Self(x: lhs.x - rhs.x, y: lhs.y - rhs.y) }
    public static func * (lhs: Self, rhs: Double) -> Self { Self(x: lhs.x * rhs, y: lhs.y * rhs) }
}
public struct GeometryLine: Codable, Equatable, Sendable {
    /// Unit-normal representation a*x + b*y + c = 0.
    public let a: Double
    public let b: Double
    public let c: Double
    public init(a: Double, b: Double, c: Double) throws {
        guard a.isFinite, b.isFinite, c.isFinite else { throw GeometryError.invalid("Line coefficients must be finite.") }
        try self.init(normalX: Rational(exactBinary64: a), normalY: Rational(exactBinary64: b),
                      constant: Rational(exactBinary64: c))
    }

    private enum CodingKeys: String, CodingKey { case a, b, c }
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let a = try fields.decode(Double.self, forKey: .a)
        let b = try fields.decode(Double.self, forKey: .b)
        let c = try fields.decode(Double.self, forKey: .c)
        guard a.isFinite, b.isFinite, c.isFinite, abs(hypot(a, b) - 1) <= 2 * Double.ulpOfOne else {
            throw GeometryError.invalid("An encoded line must have a unit normal and a finite offset.")
        }
        // Preserve the stored sign (older sources may orient it oppositely)
        // and avoid accumulating rounding on repeated document reads.
        self.a = a
        self.b = b
        self.c = c
    }

    package init(normalX x: Rational, normalY y: Rational, constant z: Rational) throws {
        let square = x*x + y*y
        guard !square.isZero else { throw GeometryError.invalid("A line needs a nonzero normal.") }
        let reverse = x < 0 || (x.isZero && y < 0)
        func projected(_ coefficient: Rational) throws -> Double {
            if coefficient.isZero { return 0 }
            let result = try (coefficient * coefficient).divided(by: square).binary64(squareRoot: true)
            guard result.isFinite, result != 0 else {
                throw GeometryError.unsupported("A nonzero normalized line coefficient exceeds binary64 range.")
            }
            return (coefficient < 0) != reverse ? -result : result
        }
        self.a = try projected(x)
        self.b = try projected(y)
        self.c = try projected(z)
    }

    init(normalX a: Rational, normalY b: Rational, through p: GeometryPoint) throws {
        let offset = try a * Rational(exactBinary64: p.x) + b * Rational(exactBinary64: p.y)
        try self.init(normalX: a, normalY: b, constant: -offset)
    }

    public init(through first: GeometryPoint, and second: GeometryPoint) throws {
        guard first.isFinite, second.isFinite, first != second else { throw GeometryError.invalid("Two distinct finite points define a line.") }
        let a = try Rational(exactBinary64: first.y) - Rational(exactBinary64: second.y)
        let b = try Rational(exactBinary64: second.x) - Rational(exactBinary64: first.x)
        try self.init(normalX: a, normalY: b, through: first)
    }

    static func perpendicularBisector(_ first: GeometryPoint, _ second: GeometryPoint) throws -> Self {
        let x = try Rational(exactBinary64: first.x), y = try Rational(exactBinary64: first.y)
        let u = try Rational(exactBinary64: second.x), v = try Rational(exactBinary64: second.y)
        let c = try ((x - u)*(x + u) + (y - v)*(y + v)).divided(by: 2)
        return try Self(normalX: u - x, normalY: v - y, constant: c)
    }
    /// Throwing measurement for consumers that must distinguish an
    /// unrepresentable nonzero distance from an exactly satisfied line.
    public func checkedSignedDistance(to point: GeometryPoint) throws -> Double {
        try distanceResidual(to: point, tolerance: 0).value
    }

    func distanceResidual(to point: GeometryPoint, tolerance: Double) throws -> (value: Double, withinTolerance: Bool) {
        guard point.isFinite else { throw GeometryError.invalid("A line distance requires a finite point.") }
        let exact = try Rational(exactBinary64: a) * Rational(exactBinary64: point.x)
            + Rational(exactBinary64: b) * Rational(exactBinary64: point.y)
            + Rational(exactBinary64: c)
        let value = try exact.roundedBinary64()
        guard value.isFinite, value != 0 || exact.isZero else {
            throw MathError.resourceLimit("The nonzero line distance is outside binary64 range")
        }
        if abs(value) == tolerance {
            let magnitude = exact < 0 ? -exact : exact
            return (value, try magnitude <= Rational(exactBinary64: tolerance))
        }
        return (value, abs(value) < tolerance)
    }
    public func signedDistance(to point: GeometryPoint) -> Double {
        (try? checkedSignedDistance(to: point)) ?? .nan
    }
    private static func project(_ value: Rational) throws -> Double {
        let coordinate = try value.binary64()
        guard coordinate.isFinite, coordinate != 0 || value.isZero else {
            throw MathError.resourceLimit("The nonzero line glider result is outside binary64 range")
        }
        return coordinate
    }

    private func parameter(of point: GeometryPoint) throws -> Rational {
        guard point.isFinite else { throw GeometryError.invalid("A line projection requires finite coordinates.") }
        let x = try Rational(exactBinary64: point.x), y = try Rational(exactBinary64: point.y)
        let u = try Rational(exactBinary64: a), v = try Rational(exactBinary64: b)
        // The base point is parallel to the normal. Eliminating it before
        // the dot product avoids subtracting opposite maximal coordinates.
        return try (u * y - v * x).divided(by: u * u + v * v)
    }

    func closestParameter(to point: GeometryPoint) throws -> Double {
        try Self.project(parameter(of: point))
    }

    private func position(_ t: Rational) throws -> GeometryPoint {
        let u = try Rational(exactBinary64: a), v = try Rational(exactBinary64: b)
        let offset = try Rational(exactBinary64: -c).divided(by: u * u + v * v)
        return try GeometryPoint(x: Self.project(u * offset - v * t), y: Self.project(v * offset + u * t))
    }

    package func point(at parameter: Double) throws -> GeometryPoint {
        try position(Rational(exactBinary64: parameter))
    }

    public func projection(of point: GeometryPoint) -> GeometryPoint {
        (try? position(parameter(of: point))) ?? .init(x: .nan, y: .nan)
    }
    public var origin: GeometryPoint { projection(of: .init(x: 0, y: 0)) }
    public var direction: GeometryPoint { GeometryPoint(x: -b, y: a) }
}
public struct GeometrySegment: Codable, Equatable, Sendable {
    public var start: GeometryPoint
    public var end: GeometryPoint
    public init(start: GeometryPoint, end: GeometryPoint) { self.start = start; self.end = end }
    public var length: Double { start.distance(to: end) }
    public func interpolated(at parameter: Double) throws -> GeometryPoint {
        guard start.isFinite, end.isFinite, parameter.isFinite else {
            throw GeometryError.invalid("Segment interpolation requires finite coordinates and parameter.")
        }
        // Coordinate arithmetic, range checks and preserved real zero bits
        // all belong to the same shared interpolation used by typed gliders.
        let segment = try MathSegment(start: start.mathPoint, end: end.mathPoint)
        return try GeometryPoint(projecting: segment.interpolated(at: .real(parameter)))
    }
    public func point(at parameter: Double) -> GeometryPoint {
        (try? interpolated(at: parameter)) ?? GeometryPoint(x: .nan, y: .nan)
    }
    public func closestParameter(to point: GeometryPoint) throws -> Double {
        guard start != end else { throw GeometryError.invalid("Cannot drag a glider on a zero-length segment.") }
        return try MathSegment(start: start.mathPoint, end: end.mathPoint)
            .closestParameter(to: point.mathPoint).requireReal()
    }
}
public struct GeometryRay: Codable, Equatable, Sendable {
    public let origin: GeometryPoint
    public let direction: GeometryPoint
    public init(origin: GeometryPoint, direction: GeometryPoint) throws {
        guard origin.isFinite, direction.isFinite, direction.x != 0 || direction.y != 0 else {
            throw GeometryError.invalid("A ray needs a finite origin and a nonzero direction.")
        }
        self.origin = origin
        let unit = try GeometryPoint(projecting: MathVector(displacement: direction.mathPoint).unitDisplacement)
        self.direction = try Self.preservingAxes(unit, original: direction)
    }

    public init(origin: GeometryPoint, through: GeometryPoint) throws {
        guard origin.isFinite, through.isFinite, origin != through else {
            throw GeometryError.invalid("Two distinct finite points define a ray.")
        }
        // Subtraction of opposite finite endpoints can overflow. The
        // anchored vector forms both differences in the shared exact kernel.
        let displacement = try MathVector(start: origin.mathPoint, end: through.mathPoint)
        let unit = try GeometryPoint(projecting: displacement.unitDisplacement)
        self.origin = origin
        self.direction = try Self.preservingAxes(unit, original: through - origin)
    }

    private enum CodingKeys: String, CodingKey { case origin, direction }
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let origin = try fields.decode(GeometryPoint.self, forKey: .origin)
        let direction = try fields.decode(GeometryPoint.self, forKey: .direction)
        guard origin.isFinite, direction.isFinite, abs(direction.length - 1) <= 2 * Double.ulpOfOne else {
            throw GeometryError.invalid("An encoded ray must contain a finite origin and a unit direction.")
        }
        self.origin = origin
        self.direction = direction
    }

    private static func preservingAxes(_ projected: GeometryPoint, original: GeometryPoint) throws -> GeometryPoint {
        guard projected.isFinite, projected.x != 0 || original.x == 0, projected.y != 0 || original.y == 0 else {
            throw GeometryError.unsupported("A nonzero unit ray component falls outside binary64 range.")
        }
        return GeometryPoint(x: original.x == 0 ? original.x : projected.x,
                             y: original.y == 0 ? original.y : projected.y)
    }
}
public struct GeometryCircle: Codable, Equatable, Sendable {
    public var center: GeometryPoint
    public var radius: Double
    public init(center: GeometryPoint, radius: Double) throws {
        guard center.isFinite, radius.isFinite, radius >= 0 else { throw GeometryError.invalid("A circle needs a finite center and a nonnegative finite radius.") }
        self.center = center; self.radius = radius
    }
    public func point(at angle: Double) -> GeometryPoint { center + GeometryPoint(x: cos(angle), y: sin(angle)) * radius }
    public var area: Double { .pi * radius * radius }
    public var circumference: Double { 2 * .pi * radius }
}
public struct GeometryArc: Codable, Equatable, Sendable {
    public let center: GeometryPoint
    public let radius: Double
    public let startAngle: Double
    public let sweepAngle: Double
    public let source: MathArcSource?
    private let endpoints: [GeometryPoint]?

    public init(center: GeometryPoint, radius: Double, startAngle: Double, sweepAngle: Double, source: MathArcSource? = nil) throws {
        guard center.isFinite, radius >= 0, [radius, startAngle, sweepAngle].allSatisfy(\.isFinite) else { throw GeometryError.invalid("Arc parameters must be finite, with a nonnegative radius.") }
        var drawingStart = startAngle, drawingSweep = sweepAngle
        if let source {
            let descriptor = try source.descriptor(), display = try descriptor.presentation()
            let expectedCenter = try GeometryPoint(x: Self.projected(descriptor.center[0]), y: Self.projected(descriptor.center[1]))
            let expectedRadius = try Self.projected(descriptor.radiusSquared, squareRoot: true)
            guard center == expectedCenter, radius == expectedRadius else {
                throw GeometryError.invalid("Arc drawing parameters do not match the validated closed-arc construction.")
            }
            drawingStart = display.start; drawingSweep = display.sweep
            endpoints = try [Rational(0), Rational(1)].map { fraction in
                let point = try descriptor.point(at: fraction)
                let x = try Self.projected(MathArcDescriptor.rational(point.x)), y = try Self.projected(MathArcDescriptor.rational(point.y))
                return GeometryPoint(x: x, y: y)
            }
        } else { endpoints = nil }
        self.center = center; self.radius = radius; self.startAngle = drawingStart; self.sweepAngle = drawingSweep; self.source = source
    }
    public init(source: MathArcSource) throws {
        let descriptor = try source.descriptor(), display = try descriptor.presentation()
        try self.init(center: GeometryPoint(x: Self.projected(descriptor.center[0]), y: Self.projected(descriptor.center[1])),
            radius: Self.projected(descriptor.radiusSquared, squareRoot: true), startAngle: display.start, sweepAngle: display.sweep, source: source)
    }
    private static func projected(_ value: Rational, squareRoot: Bool = false) throws -> Double {
        let result = try value.roundedBinary64(squareRoot: squareRoot)
        guard result.isFinite, result != 0 || value.isZero else {
            throw MathError.resourceLimit("A nonzero arc coordinate or radius is outside binary64 drawing range")
        }
        return result
    }
    private enum CodingKeys: String, CodingKey { case center, radius, startAngle, sweepAngle, source }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(center: c.decode(GeometryPoint.self, forKey: .center), radius: c.decode(Double.self, forKey: .radius),
            startAngle: c.decode(Double.self, forKey: .startAngle), sweepAngle: c.decode(Double.self, forKey: .sweepAngle),
            source: c.decodeIfPresent(MathArcSource.self, forKey: .source))
    }
    public func point(at fraction: Double) -> GeometryPoint {
        if let endpoints {
            if fraction == 0 { return endpoints[0] }
            if fraction == 1 { return endpoints[1] }
        }
        let angle = startAngle + fraction * sweepAngle
        return center + GeometryPoint(x: cos(angle), y: sin(angle)) * radius
    }
    public var length: Double { radius * abs(sweepAngle) }
    func mathematicalObject() throws -> MathGeometryObject {
        if let source { return try source.object() }
        return try MathGeometryObject(kind: .arc, points: [MathPoint([.real(center.x), .real(center.y)])],
            parameters: [.real(radius), .real(startAngle), .real(sweepAngle)])
    }
    /// Native document reflection starts from the actual stored line, not a
    /// rounded near-orthogonal matrix which would turn a circle into an ellipse.
    func reflected(in line: GeometryLine) throws -> GeometryArc {
        let a = try Rational(exactBinary64: line.a), b = try Rational(exactBinary64: line.b), c = try Rational(exactBinary64: line.c)
        let norm = a * a + b * b
        let aa = try (2 * a * a).divided(by: norm), bb = try (2 * b * b).divided(by: norm), ab = try (2 * a * b).divided(by: norm)
        let matrix = try MathMatrix([[.exact(1 - aa), .exact(-ab)], [.exact(-ab), .exact(1 - bb)]])
        let translation = try MathPoint([.exact((-2 * a * c).divided(by: norm)), .exact((-2 * b * c).divided(by: norm))])
        return try GeometryArc(source: .image(base: mathematicalObject(), matrix: matrix, translation: translation, inputExact: false))
    }
}
public enum GeometryConic: Codable, Equatable, Sendable {
    case ellipse(center: GeometryPoint, semiMajor: Double, semiMinor: Double, rotation: Double)
    case hyperbola(center: GeometryPoint, semiTransverse: Double, semiConjugate: Double, rotation: Double)
    /// In local coordinates, y² = 4 * focalParameter * x.
    case parabola(vertex: GeometryPoint, focalParameter: Double, rotation: Double)
    /// A*x² + B*x*y + C*y² + D*x + E*y + F = 0.
    case quadratic(a: Double, b: Double, c: Double, d: Double, e: Double, f: Double)

    public func validate() throws {
        switch self {
        case .ellipse(let center, let a, let b, let angle), .hyperbola(let center, let a, let b, let angle):
            guard center.isFinite, a > 0, b > 0, [a,b,angle].allSatisfy(\.isFinite) else { throw GeometryError.invalid("Conic axes must be positive and parameters finite.") }
        case .parabola(let vertex, let p, let angle):
            guard vertex.isFinite, p != 0, p.isFinite, angle.isFinite else { throw GeometryError.invalid("A parabola needs a nonzero focal parameter and finite parameters.") }
        case .quadratic(let a, let b, let c, let d, let e, let f):
            guard [a,b,c,d,e,f].allSatisfy(\.isFinite), a != 0 || b != 0 || c != 0 else { throw GeometryError.invalid("A conic needs finite coefficients and a nonzero quadratic part.") }
        }
    }
    public func point(at parameter: Double, branch: Int = 1) throws -> GeometryPoint {
        try validate()
        guard parameter.isFinite, branch == 1 || branch == -1 else { throw GeometryError.invalid("Conic parameter must be finite; branch is 1 or -1.") }
        func rotated(_ p: GeometryPoint, center: GeometryPoint, angle: Double) -> GeometryPoint {
            center + GeometryPoint(x: p.x * cos(angle) - p.y * sin(angle), y: p.x * sin(angle) + p.y * cos(angle))
        }
        switch self {
        case .ellipse(let center, let a, let b, let rotation): return rotated(GeometryPoint(x: a * cos(parameter), y: b * sin(parameter)), center: center, angle: rotation)
        case .hyperbola(let center, let a, let b, let rotation): return rotated(GeometryPoint(x: Double(branch) * a * cosh(parameter), y: b * sinh(parameter)), center: center, angle: rotation)
        case .parabola(let vertex, let p, let rotation): return rotated(GeometryPoint(x: parameter * parameter / (4 * p), y: parameter), center: vertex, angle: rotation)
        case .quadratic(let a, let b, let c, let d, let e, let f):
            // General quadratic glider uses world x as its parameter, selecting a y branch.
            let roots = try realQuadratic(c, b * parameter + e, a * parameter * parameter + d * parameter + f)
            guard let y = branch > 0 ? roots.last : roots.first else { throw GeometryError.noIntersection }
            return GeometryPoint(x: parameter, y: y)
        }
    }
    public func value(at point: GeometryPoint) -> Double {
        switch self {
        case .ellipse(let center, let a, let b, let angle):
            let local = localPoint(point, center: center, angle: angle)
            return pow(local.x / a, 2) + pow(local.y / b, 2) - 1
        case .hyperbola(let center, let a, let b, let angle):
            let local = localPoint(point, center: center, angle: angle)
            return pow(local.x / a, 2) - pow(local.y / b, 2) - 1
        case .parabola(let vertex, let p, let angle):
            let local = localPoint(point, center: vertex, angle: angle)
            return local.y * local.y - 4 * p * local.x
        case .quadratic(let a, let b, let c, let d, let e, let f): return a * point.x * point.x + b * point.x * point.y + c * point.y * point.y + d * point.x + e * point.y + f
        }
    }
    private func localPoint(_ point: GeometryPoint, center: GeometryPoint, angle: Double) -> GeometryPoint {
        let delta = point - center
        return GeometryPoint(x: delta.x * cos(angle) + delta.y * sin(angle), y: -delta.x * sin(angle) + delta.y * cos(angle))
    }
}

public struct GeometryAngle: Codable, Equatable, Sendable {
    public let first: GeometryPoint
    public let vertex: GeometryPoint
    public let second: GeometryPoint
    public let directed: Bool
    public let turns: Int
    /// Derived once from the validated source, never read from serialized data.
    public let radians: Double
    public init(first: GeometryPoint, vertex: GeometryPoint, second: GeometryPoint, directed: Bool = false, turns: Int = 0) throws {
        guard first.isFinite, vertex.isFinite, second.isFinite, first != vertex, second != vertex,
              (-1000...1000).contains(turns) else { throw GeometryError.invalid("An angle requires finite points, nonzero rays and bounded full turns.") }
        self.radians = try MathGeometryObject(kind: directed ? .directedAngle : .angle,
            points: [first.mathPoint, vertex.mathPoint, second.mathPoint], angleUnit: .radians, turns: turns).radians
        self.first = first; self.vertex = vertex; self.second = second; self.directed = directed; self.turns = turns
    }
    private enum CodingKeys: String, CodingKey { case first, vertex, second, directed, turns }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(first: c.decode(GeometryPoint.self, forKey: .first), vertex: c.decode(GeometryPoint.self, forKey: .vertex),
                      second: c.decode(GeometryPoint.self, forKey: .second), directed: c.decodeIfPresent(Bool.self, forKey: .directed) ?? false,
                      turns: c.decodeIfPresent(Int.self, forKey: .turns) ?? 0)
    }
}

public enum GeometryValue: Codable, Equatable, Sendable {
    case point(GeometryPoint), line(GeometryLine), segment(GeometrySegment), ray(GeometryRay), circle(GeometryCircle), polygon([GeometryPoint]), arc(GeometryArc), conic(GeometryConic)
    case angle(GeometryAngle), vector(GeometrySegment)
}

public enum GeometryMeasurements {
    static func signedAngle(_ first: GeometryPoint, vertex: GeometryPoint, _ second: GeometryPoint) throws -> Double {
        guard first.isFinite, second.isFinite, vertex.isFinite, first != vertex, second != vertex else {
            throw GeometryError.invalid("An angle requires two finite nonzero rays.")
        }
        return try MathGeometryObject(kind: .directedAngle, points: [first.mathPoint, vertex.mathPoint, second.mathPoint],
                                      angleUnit: .radians).radians
    }
    public static func angle(_ first: GeometryPoint, vertex: GeometryPoint, _ second: GeometryPoint) throws -> Double {
        abs(try signedAngle(first, vertex: vertex, second))
    }
    public static func directedAngle(_ first: GeometryPoint, vertex: GeometryPoint, _ second: GeometryPoint) throws -> Double {
        // The direct Geometry API retains its original nonnegative range.
        let value = try signedAngle(first, vertex: vertex, second)
        return value < 0 ? value + 2 * .pi : value
    }
    private static func polygonMeasurement(_ name: String, _ points: [GeometryPoint]) throws -> Double {
        let minimum = name == "perimeter" ? 2 : 3
        guard points.count >= minimum, points.allSatisfy(\.isFinite) else {
            throw GeometryError.invalid("This polygon measurement needs at least \(minimum) finite vertices.")
        }
        return try MathGeometryObject(kind: .polygon, points: points.map { try $0.mathPoint }).planarMeasurement(name)
    }
    public static func signedArea(_ polygon: [GeometryPoint]) throws -> Double {
        try polygonMeasurement("signedarea", polygon)
    }
    public static func area(_ polygon: [GeometryPoint]) throws -> Double {
        try polygonMeasurement("area", polygon)
    }
    public static func perimeter(_ polygon: [GeometryPoint]) throws -> Double {
        try polygonMeasurement("perimeter", polygon)
    }
    public static func area(_ value: GeometryValue) throws -> Double {
        switch value {
        case .polygon(let points): try area(points)
        case .circle(let circle):
            try MathGeometryObject(kind: .circle, points: [circle.center.mathPoint], parameters: [.real(circle.radius)]).planarMeasurement("area")
        case .conic(.ellipse(let center, let a, let b, let angle)):
            try MathGeometryObject(kind: .ellipse, points: [center.mathPoint],
                                   parameters: [.real(a), .real(b), .real(angle)]).planarMeasurement("area")
        case .conic(.quadratic(let a, let b, let c, let d, let e, let f)):
            try MathGeometryObject(kind: .conic, parameters: [a, b, c, d, e, f].map { .real($0) }).planarMeasurement("area")
        default: throw GeometryError.unsupported("This object has no finite enclosed area supported by this operation.")
        }
    }
    public static func length(_ value: GeometryValue) throws -> Double {
        switch value {
        case .segment(let segment), .vector(let segment):
            try segment.start.mathPoint.distance(to: segment.end.mathPoint).requireReal()
        case .circle(let circle):
            try MathGeometryObject(kind: .circle, points: [circle.center.mathPoint], parameters: [.real(circle.radius)]).planarMeasurement("perimeter")
        case .arc(let arc): arc.length
        case .conic(.ellipse(let center, let a, let b, let angle)):
            try MathGeometryObject(kind: .ellipse, points: [center.mathPoint],
                                   parameters: [.real(a), .real(b), .real(angle)]).planarMeasurement("perimeter")
        case .conic(.quadratic(let a, let b, let c, let d, let e, let f)):
            try MathGeometryObject(kind: .conic, parameters: [a, b, c, d, e, f].map { .real($0) }).planarMeasurement("perimeter")
        case .polygon(let points): try perimeter(points)
        default: throw GeometryError.unsupported("This operation requires a segment, vector, circle, arc, bounded ellipse or polygon.")
        }
    }
}

func realQuadratic(_ a: Double, _ b: Double, _ c: Double, tolerance: Double = 1e-12) throws -> [Double] {
    let scale = max(abs(a), max(abs(b), abs(c)))
    guard scale.isFinite else { throw GeometryError.invalid("Quadratic intersection coefficients overflowed.") }
    if scale == 0 { throw GeometryError.nonUniqueIntersection }
    let aa = a / scale, bb = b / scale, cc = c / scale
    if abs(aa) < tolerance {
        if abs(bb) < tolerance { return [] }
        return [-cc / bb]
    }
    let discriminant = bb * bb - 4 * aa * cc
    if discriminant < -tolerance { return [] }
    if abs(discriminant) <= tolerance { return [-bb / (2 * aa)] }
    let q = -0.5 * (bb + (bb >= 0 ? 1 : -1) * sqrt(discriminant))
    return [q / aa, cc / q].sorted()
}
