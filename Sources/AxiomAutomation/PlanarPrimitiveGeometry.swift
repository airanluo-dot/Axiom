import Foundation
import AxiomMath
import AxiomGeometry
import AxiomPlot

/// Retains actual typed objects and explicit viewport clipping. Generated
/// circle/arc tessellation has no fictitious document t/u/v provenance.
public enum PlanarPrimitiveGeometry {
    public static func render(_ value: MathValue, bounds: PlotBounds2D, samples: Int = 256) throws -> SpatialPrimitiveRenderResult {
        try Task.checkCancellation(); try bounds.validate()
        if let object = value.geometryValue { return try render(object, bounds: bounds, samples: samples) }
        if let coordinate = value.pointValue {
            guard coordinate.dimension == 2 else { throw PlotError.invalidArgument("The geometry canvas requires a 2D point") }
            return .init(dimension: 2, point2D: try point(coordinate))
        }
        if let primitive = value.spatialValue {
            guard primitive.dimension == 2 else { throw PlotError.invalidArgument("The geometry canvas requires a 2D primitive") }
            return try SpatialPrimitiveGeometry.render(primitive)
        }
        throw PlotError.invalidArgument("A planar construction must evaluate to a point or typed geometry object")
    }
    public static func render(_ object: MathGeometryObject, bounds: PlotBounds2D, samples: Int = 256) throws -> SpatialPrimitiveRenderResult {
        try Task.checkCancellation(); try bounds.validate()
        guard (16...4096).contains(samples) else { throw PlotError.invalidArgument("Planar primitive samples must be 16...4096") }
        if object.kind == .line || object.kind == .ray {
            let points = try clippedLine(object, bounds: bounds)
            let curve = Curve2D(segments: points.isEmpty ? [] : [points], evaluationCount: 0)
            return .init(dimension: 2, curve2D: curve, viewportBounds2D: bounds,
                warnings: points.isEmpty ? ["This line/ray has no intersection with the requested viewport."] : [])
        }
        if object.kind == .polygon {
            let points = try object.points.map(point)
            for index in object.points.indices {
                let next = (index + 1) % points.count
                if points[index] == points[next], !samePoint(object.points[index], object.points[next]) {
                    throw PlotError.invalidArgument("Distinct polygon vertices collapse at plotting precision")
                }
            }
            let curve = Curve2D(segments: [points + (points.first.map { [$0] } ?? [])], evaluationCount: 0)
            return .init(dimension: 2, curve2D: curve,
                region2D: points.count >= 3 ? Region2D(polygons: [points], boundary: curve, evaluationCount: 0) : nil)
        }
        if object.isAngle {
            let vertex = object.points[1], firstVector = try MathVector(start: vertex, end: object.points[0])
            let secondVector = try MathVector(start: vertex, end: object.points[2])
            let radius = min(try firstVector.scaledLength(by: .real(0.18)).requireReal(), try secondVector.scaledLength(by: .real(0.18)).requireReal())
            guard radius > 0 else { throw PlotError.invalidArgument("The angle marker cannot be resolved at plotting precision") }
            let direction = try firstVector.unitDisplacement
            let beginning = atan2(try direction.y.requireReal(), try direction.x.requireReal())
            var sweep = try object.radians
            if object.kind == .angle {
                let directed = try MathGeometryObject(kind: .directedAngle, points: object.points, angleUnit: .radians)
                if try directed.radians < 0 { sweep = -sweep }
            }
            let arc = try circlePoints(center: vertex, radius: .real(radius), start: beginning, sweep: sweep, count: samples)
            let center = try point(vertex)
            let curve = Curve2D(segments: [[try point(object.points[0]), center, try point(object.points[2])], arc], evaluationCount: 0)
            return .init(dimension: 2, curve2D: curve)
        }
        if object.kind == .circle || object.kind == .arc {
            let radius = object.parameters[0]
            if isZero(radius) { return .init(dimension: 2, point2D: try point(object.points[0])) }
            let start = object.kind == .arc ? try object.parameters[1].requireReal() : 0
            let sweep = object.kind == .arc ? try object.parameters[2].requireReal() : 2 * Double.pi
            let points = try circlePoints(center: object.points[0], radius: radius, start: start, sweep: sweep, count: samples, closed: object.kind == .circle)
            return .init(dimension: 2, curve2D: Curve2D(segments: [points], evaluationCount: 0))
        }
        guard case .conic(let conic) = try GeometryFunctionBridge.geometryValue(.geometry(object)) else { throw PlotError.invalidArgument("Unsupported planar primitive") }
        let sampled = try PlotSampler2D.implicit(bounds: bounds, resolution: min(256, max(16, samples / 2))) { x, y in
            let result = conic.value(at: GeometryPoint(x: x, y: y))
            guard result.isFinite else { throw PlotError.invalidArgument("Conic evaluation exceeds binary64 range in this viewport") }
            return result
        }
        // A static implicit contour carries only x/y sample positions.
        let curve = Curve2D(segments: sampled.segments, evaluationCount: sampled.evaluationCount, warnings: sampled.warnings)
        return .init(dimension: 2, curve2D: curve, viewportBounds2D: bounds, warnings: sampled.warnings)
    }

    private static func rational(_ value: MathValue) throws -> Rational {
        if case .exact(let exact) = value { return exact }
        return try Rational(exactBinary64: value.requireReal())
    }
    private static func samePoint(_ a: MathPoint, _ b: MathPoint) -> Bool {
        guard let first = try? a.coordinates.map(rational), let second = try? b.coordinates.map(rational) else { return false }
        return first == second
    }
    private static func isZero(_ value: MathValue) -> Bool {
        if case .exact(let exact) = value { return exact.isZero }; return value.realValue == 0
    }
    private static func point(_ value: MathPoint) throws -> Point2D {
        guard value.dimension == 2 else { throw PlotError.invalidArgument("A planar primitive requires two-dimensional coordinates") }
        return try Point2D(x: value.x.requireReal(), y: value.y.requireReal())
    }
    private static func circlePoints(center: MathPoint, radius: MathValue, start: Double, sweep: Double,
                                     count: Int, closed: Bool = false) throws -> [Point2D] {
        guard start.isFinite, sweep.isFinite, abs(sweep) <= 32 * Double.pi else { throw PlotError.invalidArgument("Render at most sixteen full turns of an angle/arc at a time") }
        let r = try rational(radius), x = try rational(center.x), y = try rational(center.y)
        var points: [Point2D] = []
        for index in 0...count {
            try Task.checkCancellation()
            if closed && index == count, let first = points.first { points.append(first); continue }
            let angle = start + sweep * Double(index) / Double(count)
            let cosine = try Rational(exactBinary64: cos(angle)), sine = try Rational(exactBinary64: sin(angle))
            points.append(try Point2D(x: MathValue.exact(x + r * cosine).requireReal(), y: MathValue.exact(y + r * sine).requireReal()))
        }
        if !r.isZero, sweep != 0, let first = points.first, points.allSatisfy({ $0 == first }) {
            throw PlotError.invalidArgument("The nondegenerate circle/arc collapses at plotting precision")
        }
        return points
    }
    private static func clippedLine(_ geometry: MathGeometryObject, bounds: PlotBounds2D) throws -> [Point2D] {
        let coefficients: [Rational]
        var origin: [Rational]?, direction: [Rational]?
        if geometry.kind == .line { coefficients = try geometry.parameters.map(rational) }
        else {
            let o = try geometry.points[0].coordinates.map(rational), d = try geometry.points[1].coordinates.map(rational)
            coefficients = [-d[1], d[0], d[1] * o[0] - d[0] * o[1]]; origin = o; direction = d
        }
        let xMin = try Rational(exactBinary64: bounds.xMin), xMax = try Rational(exactBinary64: bounds.xMax)
        let yMin = try Rational(exactBinary64: bounds.yMin), yMax = try Rational(exactBinary64: bounds.yMax)
        let a = coefficients[0], b = coefficients[1], c = coefficients[2]
        var candidates: [[Rational]] = []
        func add(_ p: [Rational]) {
            guard p[0] >= xMin, p[0] <= xMax, p[1] >= yMin, p[1] <= yMax else { return }
            if let o = origin, let d = direction, (p[0] - o[0]) * d[0] + (p[1] - o[1]) * d[1] < 0 { return }
            if !candidates.contains(p) { candidates.append(p) }
        }
        if !b.isZero {
            add([xMin, try (-(a * xMin + c)).divided(by: b)])
            add([xMax, try (-(a * xMax + c)).divided(by: b)])
        }
        if !a.isZero {
            add([try (-(b * yMin + c)).divided(by: a), yMin])
            add([try (-(b * yMax + c)).divided(by: a), yMax])
        }
        if let origin { add(origin) }
        candidates.sort { $0[0] == $1[0] ? $0[1] < $1[1] : $0[0] < $1[0] }
        if candidates.count > 2 { candidates = [candidates[0], candidates[candidates.count - 1]] }
        let result = try candidates.map { try Point2D(x: MathValue.exact($0[0]).requireReal(), y: MathValue.exact($0[1]).requireReal()) }
        if result.count == 2, result[0] == result[1], candidates[0] != candidates[1] { throw PlotError.invalidArgument("The visible line segment collapses at plotting precision") }
        return result
    }
}
