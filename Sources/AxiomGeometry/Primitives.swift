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
        let norm = hypot(a, b)
        guard [a, b, c].allSatisfy(\.isFinite), norm > 0, norm.isFinite else { throw GeometryError.invalid("A line needs finite coefficients and a nonzero normal.") }
        let sign = a < 0 || (a == 0 && b < 0) ? -1.0 : 1.0
        self.a = sign * a / norm; self.b = sign * b / norm; self.c = sign * c / norm
    }
    public init(through first: GeometryPoint, and second: GeometryPoint) throws {
        guard first.isFinite, second.isFinite, first != second else { throw GeometryError.invalid("Two distinct finite points define a line.") }
        try self.init(a: first.y - second.y, b: second.x - first.x, c: first.x * second.y - second.x * first.y)
    }
    public func signedDistance(to point: GeometryPoint) -> Double { a * point.x + b * point.y + c }
    public func projection(of point: GeometryPoint) -> GeometryPoint { point - GeometryPoint(x: a, y: b) * signedDistance(to: point) }
    public var origin: GeometryPoint { GeometryPoint(x: -a * c, y: -b * c) }
    public var direction: GeometryPoint { GeometryPoint(x: -b, y: a) }
}
public struct GeometrySegment: Codable, Equatable, Sendable {
    public var start: GeometryPoint
    public var end: GeometryPoint
    public init(start: GeometryPoint, end: GeometryPoint) { self.start = start; self.end = end }
    public var length: Double { start.distance(to: end) }
    public func point(at parameter: Double) -> GeometryPoint { start * (1 - parameter) + end * parameter }
}
public struct GeometryRay: Codable, Equatable, Sendable {
    public let origin: GeometryPoint
    public let direction: GeometryPoint
    public init(origin: GeometryPoint, direction: GeometryPoint) throws {
        guard origin.isFinite, direction.isFinite, direction.length > 0 else { throw GeometryError.invalid("A ray needs a finite origin and a nonzero direction.") }
        self.origin = origin; self.direction = direction * (1 / direction.length)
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
    public init(first: GeometryPoint, vertex: GeometryPoint, second: GeometryPoint, directed: Bool = false, turns: Int = 0) throws {
        guard first.isFinite, vertex.isFinite, second.isFinite, first != vertex, second != vertex,
              (-1000...1000).contains(turns) else { throw GeometryError.invalid("An angle requires finite points, nonzero rays and bounded full turns.") }
        self.first = first; self.vertex = vertex; self.second = second; self.directed = directed; self.turns = turns
    }
    private enum CodingKeys: String, CodingKey { case first, vertex, second, directed, turns }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(first: c.decode(GeometryPoint.self, forKey: .first), vertex: c.decode(GeometryPoint.self, forKey: .vertex),
                      second: c.decode(GeometryPoint.self, forKey: .second), directed: c.decodeIfPresent(Bool.self, forKey: .directed) ?? false,
                      turns: c.decodeIfPresent(Int.self, forKey: .turns) ?? 0)
    }
    public var radians: Double {
        func direction(_ point: GeometryPoint) -> GeometryPoint {
            var difference = point - vertex
            if !difference.isFinite {
                let scale = max(abs(point.x), max(abs(point.y), max(abs(vertex.x), abs(vertex.y))))
                difference = GeometryPoint(x: point.x / scale - vertex.x / scale, y: point.y / scale - vertex.y / scale)
            }
            let scale = max(abs(difference.x), abs(difference.y))
            return GeometryPoint(x: difference.x / scale, y: difference.y / scale)
        }
        let a = direction(first), b = direction(second), signed = atan2(a.cross(b), a.dot(b))
        return (directed ? signed : abs(signed)) + Double(turns) * 2 * .pi
    }
}

public enum GeometryValue: Codable, Equatable, Sendable {
    case point(GeometryPoint), line(GeometryLine), segment(GeometrySegment), ray(GeometryRay), circle(GeometryCircle), polygon([GeometryPoint]), arc(GeometryArc), conic(GeometryConic)
    case angle(GeometryAngle), vector(GeometrySegment)
}

public enum GeometryMeasurements {
    public static func angle(_ first: GeometryPoint, vertex: GeometryPoint, _ second: GeometryPoint) throws -> Double {
        let a = first - vertex, b = second - vertex
        guard a.length > 0, b.length > 0 else { throw GeometryError.invalid("An angle requires two nonzero rays.") }
        return atan2(abs(a.cross(b)), a.dot(b))
    }
    public static func directedAngle(_ first: GeometryPoint, vertex: GeometryPoint, _ second: GeometryPoint) throws -> Double {
        let a = first - vertex, b = second - vertex
        guard a.length > 0, b.length > 0 else { throw GeometryError.invalid("An angle requires two nonzero rays.") }
        let value = atan2(a.cross(b), a.dot(b)); return value < 0 ? value + 2 * .pi : value
    }
    public static func signedArea(_ polygon: [GeometryPoint]) throws -> Double {
        guard polygon.count >= 3, polygon.allSatisfy(\.isFinite) else { throw GeometryError.invalid("A polygon needs at least three finite vertices.") }
        // Translation avoids cancellation from a large common coordinate origin.
        let origin = polygon[0]
        var sum = 0.0
        for i in polygon.indices { sum += (polygon[i] - origin).cross(polygon[(i + 1) % polygon.count] - origin) }
        return sum / 2
    }
    public static func area(_ polygon: [GeometryPoint]) throws -> Double { abs(try signedArea(polygon)) }
    public static func perimeter(_ polygon: [GeometryPoint]) throws -> Double {
        guard polygon.count >= 2, polygon.allSatisfy(\.isFinite) else { throw GeometryError.invalid("A perimeter needs at least two finite vertices.") }
        return polygon.indices.reduce(0) { $0 + polygon[$1].distance(to: polygon[($1 + 1) % polygon.count]) }
    }
    public static func area(_ value: GeometryValue) throws -> Double {
        switch value {
        case .polygon(let points): try area(points)
        case .circle(let circle): circle.area
        case .conic(.ellipse(_, let a, let b, _)): .pi * a * b
        default: throw GeometryError.unsupported("This object has no finite enclosed area supported by this operation.")
        }
    }
    public static func length(_ value: GeometryValue) throws -> Double {
        switch value {
        case .segment(let segment): segment.length
        case .circle(let circle): circle.circumference
        case .arc(let arc): arc.length
        case .polygon(let points): try perimeter(points)
        default: throw GeometryError.unsupported("This operation requires a segment, circle, arc or polygon.")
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
