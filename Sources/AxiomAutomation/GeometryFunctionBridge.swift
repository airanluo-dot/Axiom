import Foundation
import AxiomMath
import AxiomGeometry

/// The one adapter between exact/typed mathematical objects and the existing
/// binary64 construction/intersection engine. Conversion rejects overflow and
/// underflow; it never silently removes imaginary parts or invents coordinates.
public enum GeometryFunctionBridge {
    public static func install(into engine: inout MathEngine) {
        engine.registerGeometryBackend { operation, arguments in
            try Task.checkCancellation()
            switch operation {
            case .intersections:
                guard arguments.count == 2 else { throw AutomationError.invalidArgument("Geometry intersections require two objects") }
                if let points = try GeometryOperations.elementaryIntersections(arguments[0], arguments[1]) {
                    return .list(points.map(MathValue.point))
                }
                let result = try GeometryOperations.intersections(intersectionGeometryValue(arguments[0]), intersectionGeometryValue(arguments[1]))
                return .list(try result.map { try mathValue(.point($0)) })
            case .circumcircle:
                guard arguments.count == 3 else { throw AutomationError.invalidArgument("A circumcircle requires three points") }
                return try mathValue(.circle(GeometryOperations.circumcircle(point(arguments[0]), point(arguments[1]), point(arguments[2]))))
            case .arcThrough:
                guard arguments.count == 3 else { throw AutomationError.invalidArgument("An arc requires three points on its path") }
                guard let start = arguments[0].pointValue, let middle = arguments[1].pointValue, let end = arguments[2].pointValue else {
                    throw AutomationError.invalidArgument("An arc requires three two-dimensional points")
                }
                return .geometry(try MathArcSource.through(start: start, middle: middle, end: end).object())
            case .glider:
                guard (2...3).contains(arguments.count) else { throw AutomationError.invalidArgument("A glider needs an object, parameter and optional conic branch") }
                if let arc = arguments[0].geometryValue, arc.kind == .arc {
                    guard arguments.count == 2 else { throw GeometryError.invalid("A branch argument is only defined for a conic glider") }
                    return .point(try MathArcDescriptor(arc: arc).point(at: MathArcDescriptor.rational(arguments[1])))
                }
                let object = try geometryValue(arguments[0]), parameter = try arguments[1].requireReal()
                let branch = arguments.count == 3 ? try integer(arguments[2]) : 1
                if arguments.count == 3 {
                    guard case .conic = object else { throw GeometryError.invalid("A branch argument is only defined for a conic glider") }
                }
                let result: GeometryPoint
                switch object {
                case .line(let line): result = try line.point(at: parameter)
                case .ray(let ray):
                    guard parameter >= 0 else { throw GeometryError.invalid("A ray glider parameter must be nonnegative") }
                    result = ray.origin + ray.direction * parameter
                case .segment(let segment), .vector(let segment):
                    guard (0...1).contains(parameter) else { throw GeometryError.invalid("A segment/vector glider parameter must be in [0,1]") }
                    result = try segment.interpolated(at: parameter)
                case .circle(let circle): result = circle.point(at: parameter)
                case .arc(let arc):
                    guard (0...1).contains(parameter) else { throw GeometryError.invalid("An arc glider parameter must be in [0,1]") }
                    result = arc.point(at: parameter)
                case .conic(let conic): result = try conic.point(at: parameter, branch: branch)
                case .polygon(let vertices):
                    guard vertices.count >= 2 else { throw GeometryError.invalid("A polygon glider requires vertices") }
                    let edgeCount = vertices.count == 2 ? 1 : vertices.count
                    guard (0...1).contains(parameter) else { throw GeometryError.invalid("A polygon glider parameter must be in [0,1]") }
                    let position = parameter * Double(edgeCount)
                    let index = min(edgeCount - 1, Int(position)), fraction = position - Double(index)
                    result = try GeometrySegment(start: vertices[index], end: vertices[(index + 1) % vertices.count]).interpolated(at: fraction)
                case .point(let point): result = point
                case .angle: throw GeometryError.unsupported("An angle object is not a glider path; use its rays or an arc")
                }
                guard result.isFinite else { throw GeometryError.invalid("The glider coordinate is outside binary64 range") }
                return try mathValue(.point(result))
            case .transform:
                guard arguments.count == 3, let matrix = arguments[1].matrixValue,
                      matrix.rowCount == 2, matrix.columnCount == 2 else { throw AutomationError.invalidArgument("A planar similarity needs a 2×2 matrix and a translation point") }
                guard let offset = arguments[2].pointValue, offset.dimension == 2 else {
                    throw AutomationError.invalidArgument("A planar similarity needs a two-dimensional translation")
                }
                func coordinate(_ value: MathValue) throws -> Rational {
                    if case .exact(let exact) = value { return exact }
                    return try Rational(exactBinary64: value.requireReal())
                }
                let linear = try SimilarityTransform(m11: matrix[0, 0].requireReal(), m12: matrix[0, 1].requireReal(),
                    m21: matrix[1, 0].requireReal(), m22: matrix[1, 1].requireReal(), tx: 0, ty: 0)
                return try mathValue(GeometryOperations.transform(geometryValue(arguments[0]), linear: linear,
                    offset: (coordinate(offset.x), coordinate(offset.y))))
            }
        }
    }

    public static func point(_ value: MathValue) throws -> GeometryPoint {
        guard let point = value.pointValue, point.dimension == 2 else { throw AutomationError.invalidArgument("A two-dimensional point is required") }
        return GeometryPoint(x: try point.x.requireReal(), y: try point.y.requireReal())
    }
    private static func integer(_ value: MathValue) throws -> Int {
        if case .exact(let number) = value, number.isInteger, let result = number.numerator.int64Value, result >= Int64(Int.min), result <= Int64(Int.max) { return Int(result) }
        let number = try value.requireReal()
        guard number.rounded() == number, number > Double(Int.min), number < Double(Int.max) else { throw AutomationError.invalidArgument("A bounded integer is required") }
        return Int(number)
    }
    private static func rational(_ value: MathValue) throws -> Rational {
        if case .exact(let exact) = value { return exact }
        return try Rational(exactBinary64: value.requireReal())
    }
    private static func normalized(_ values: [MathValue], normalCount: Int) throws -> [Double] {
        let numbers = try values.map(rational)
        let scale = numbers.prefix(normalCount).map { $0.numerator.isNegative ? -$0 : $0 }.max() ?? 0
        guard !scale.isZero else { throw AutomationError.invalidArgument("The geometric coefficients have a zero normal") }
        return try numbers.map {
            let ratio = try $0.divided(by: scale), number = try ratio.binary64()
            guard number.isFinite, number != 0 || ratio.isZero else { throw AutomationError.notSupported("Geometry coefficient normalization exceeds binary64 range") }
            return number
        }
    }

    private static func intersectionGeometryValue(_ value: MathValue) throws -> GeometryValue {
        if let object = value.geometryValue,
           let conic = try GeometryOperations.certifiedQuadraticProjection(of: object) {
            return .conic(conic)
        }
        return try geometryValue(value)
    }

    public static func geometryValue(_ value: MathValue) throws -> GeometryValue {
        if value.pointValue != nil { return .point(try point(value)) }
        if let segment = value.segmentValue {
            return .segment(GeometrySegment(start: try point(.point(segment.start)), end: try point(.point(segment.end))))
        }
        if let vector = value.vectorValue {
            return .vector(GeometrySegment(start: try point(.point(vector.start)), end: try point(.point(vector.end))))
        }
        if let triangle = value.triangleValue {
            guard triangle.dimension == 2 else { throw AutomationError.invalidArgument("Planar geometry cannot contain a three-dimensional triangle") }
            return .polygon(try triangle.vertices.map { try point(.point($0)) })
        }
        guard let geometry = value.geometryValue else { throw AutomationError.invalidArgument("A planar geometry expression must return a point or geometric object") }
        if geometry.kind == .arc, let source = geometry.arcSource { return .arc(try GeometryArc(source: source)) }
        let points = try geometry.points.map { try point(.point($0)) }
        switch geometry.kind {
        case .line:
            let coefficients = try geometry.parameters.map(rational)
            return .line(try GeometryLine(normalX: coefficients[0], normalY: coefficients[1], constant: coefficients[2]))
        case .ray: return .ray(try GeometryRay(origin: points[0], direction: points[1]))
        case .circle: return .circle(try GeometryCircle(center: points[0], radius: geometry.parameters[0].requireReal()))
        case .polygon: return .polygon(points)
        case .arc:
            return .arc(try GeometryArc(center: points[0], radius: geometry.parameters[0].requireReal(), startAngle: geometry.parameters[1].requireReal(), sweepAngle: geometry.parameters[2].requireReal()))
        case .ellipse:
            return .conic(.ellipse(center: points[0], semiMajor: try geometry.parameters[0].requireReal(), semiMinor: try geometry.parameters[1].requireReal(), rotation: try geometry.parameters[2].requireReal()))
        case .hyperbola:
            return .conic(.hyperbola(center: points[0], semiTransverse: try geometry.parameters[0].requireReal(), semiConjugate: try geometry.parameters[1].requireReal(), rotation: try geometry.parameters[2].requireReal()))
        case .parabola:
            return .conic(.parabola(vertex: points[0], focalParameter: try geometry.parameters[0].requireReal(), rotation: try geometry.parameters[1].requireReal()))
        case .conic:
            let c = try normalized(geometry.parameters, normalCount: 6)
            return .conic(.quadratic(a: c[0], b: c[1], c: c[2], d: c[3], e: c[4], f: c[5]))
        case .angle, .directedAngle:
            return .angle(try GeometryAngle(first: points[0], vertex: points[1], second: points[2], directed: geometry.kind == .directedAngle, turns: geometry.turns))
        }
    }

    public static func mathValue(_ value: GeometryValue, angleMode: AngleMode = .radians) throws -> MathValue {
        func p(_ point: GeometryPoint) throws -> MathPoint { try MathPoint([.real(point.x), .real(point.y)]) }
        func object(_ kind: MathGeometryKind, _ points: [GeometryPoint], _ parameters: [Double]) throws -> MathValue {
            .geometry(try MathGeometryObject(kind: kind, points: points.map(p), parameters: parameters.map(MathValue.real)))
        }
        switch value {
        case .point(let point): return .point(try p(point))
        case .line(let line): return try object(.line, [], [line.a, line.b, line.c])
        case .segment(let segment): return .spatial(.segment(try MathSegment(start: p(segment.start), end: p(segment.end))))
        case .vector(let vector): return .spatial(.vector(try MathVector(start: p(vector.start), end: p(vector.end))))
        case .ray(let ray): return try object(.ray, [ray.origin, ray.direction], [])
        case .circle(let circle): return try object(.circle, [circle.center], [circle.radius])
        case .polygon(let points): return try object(.polygon, points, [])
        case .arc(let arc):
            if let source = arc.source { return .geometry(try source.object()) }
            return try object(.arc, [arc.center], [arc.radius, arc.startAngle, arc.sweepAngle])
        case .conic(let conic):
            switch conic {
            case .ellipse(let center, let a, let b, let rotation): return try object(.ellipse, [center], [a, b, rotation])
            case .hyperbola(let center, let a, let b, let rotation): return try object(.hyperbola, [center], [a, b, rotation])
            case .parabola(let vertex, let parameter, let rotation): return try object(.parabola, [vertex], [parameter, rotation])
            case .quadratic(let a, let b, let c, let d, let e, let f): return try object(.conic, [], [a, b, c, d, e, f])
            }
        case .angle(let angle):
            return .geometry(try MathGeometryObject(kind: angle.directed ? .directedAngle : .angle,
                points: [p(angle.first), p(angle.vertex), p(angle.second)], angleUnit: angleMode, turns: angle.turns))
        }
    }
}
