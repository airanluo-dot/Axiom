import Foundation

public enum PlotError: Error, LocalizedError, Sendable, CustomStringConvertible {
    case invalidArgument(String), noFiniteSamples, evaluationBudgetExceeded
    public var errorDescription: String? { description }
    public var description: String {
        switch self {
        case .invalidArgument(let message): message
        case .noFiniteSamples: "The expression has no finite samples in this viewport."
        case .evaluationBudgetExceeded: "Plot sampling exceeded its evaluation budget. Reduce the range or resolution."
        }
    }
}

public struct Point2D: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
    public var isFinite: Bool { x.isFinite && y.isFinite }
}
public struct PlotBounds2D: Codable, Equatable, Sendable {
    public var xMin: Double
    public var xMax: Double
    public var yMin: Double
    public var yMax: Double
    public init(xMin: Double = -10, xMax: Double = 10, yMin: Double = -10, yMax: Double = 10) {
        self.xMin = xMin; self.xMax = xMax; self.yMin = yMin; self.yMax = yMax
    }
    public func validate() throws {
        guard [xMin, xMax, yMin, yMax].allSatisfy(\.isFinite), xMin < xMax, yMin < yMax, (xMax - xMin).isFinite, (yMax - yMin).isFinite else { throw PlotError.invalidArgument("Plot bounds must be finite and increasing.") }
    }
}
public struct Curve2D: Codable, Sendable {
    public var segments: [[Point2D]]
    public var evaluationCount: Int
    public var warnings: [String]
    public init(segments: [[Point2D]], evaluationCount: Int = 0, warnings: [String] = []) {
        self.segments = segments; self.evaluationCount = evaluationCount; self.warnings = warnings
    }
}
public struct Region2D: Codable, Sendable {
    public var polygons: [[Point2D]]
    public var boundary: Curve2D
    public var evaluationCount: Int
}

public enum PlotSampler2D {
    /// Adaptive midpoint refinement. Domain failures and unresolved steep jumps split paths.
    /// This is a numerical rendering approximation, not a proof of continuity or exhaustive root isolation.
    public static func explicit(bounds: PlotBounds2D, samples: Int = 256, tolerance: Double = 0.002, function: (Double) throws -> Double) throws -> Curve2D {
        try bounds.validate(); try validateSamples(samples)
        guard tolerance > 0, tolerance.isFinite else { throw PlotError.invalidArgument("Plot tolerance must be positive and finite.") }
        let yScale = bounds.yMax - bounds.yMin
        var cache: [Double: Sample2D] = [:], evaluations = 0, breaks = 0
        func evaluate(_ x: Double) throws -> Point2D? {
            if let cached = cache[x] { return cached.point }
            guard evaluations < 300_000 else { throw PlotError.evaluationBudgetExceeded }
            evaluations += 1
            let value = try evaluatedPlotSample { try function(x) }
            let point = value.flatMap { $0.isFinite && abs($0) < 1e150 ? Point2D(x: x, y: $0) : nil }
            cache[x] = Sample2D(point: point); return point
        }
        func refine(_ left: Double, _ right: Double, _ p: Point2D?, _ q: Point2D?, _ depth: Int) throws -> [Point2D?] {
            let middle = left / 2 + right / 2
            if middle == left || middle == right { return [p, q] }
            let m = try evaluate(middle)
            if p == nil && q == nil && m == nil { return [nil] }
            if let p, let q, let m {
                let deviation = abs(m.y - (p.y / 2 + q.y / 2)) / yScale
                let jump = abs(q.y - p.y) / yScale
                if deviation <= tolerance && jump < 2 { return [p, q] }
                if depth >= 14 {
                    if jump > 2 || deviation > 0.2 { breaks += 1; return [p, nil, q] }
                    return [p, m, q]
                }
                // Avoid spending recursion on a smooth branch entirely far outside the viewport.
                if [p.y, q.y, m.y].allSatisfy({ $0 > bounds.yMax + 10 * yScale }) || [p.y, q.y, m.y].allSatisfy({ $0 < bounds.yMin - 10 * yScale }) {
                    return [p, m, q]
                }
            } else if depth >= 14 { breaks += 1; return [p, m, q] }
            let first = try refine(left, middle, p, m, depth + 1)
            let second = try refine(middle, right, m, q, depth + 1)
            return first + second.dropFirst()
        }
        var ordered: [Point2D?] = []
        for i in 0..<samples {
            if i % 64 == 0 { try Task.checkCancellation() }
            let left = bounds.xMin + (bounds.xMax - bounds.xMin) * Double(i) / Double(samples)
            let right = bounds.xMin + (bounds.xMax - bounds.xMin) * Double(i + 1) / Double(samples)
            let p = try evaluate(left), q = try evaluate(right)
            let chunk = try refine(left, right, p, q, 0)
            ordered.append(contentsOf: i == 0 ? chunk : Array(chunk.dropFirst()))
        }
        let segments = try assemble(ordered)
        guard !segments.isEmpty else { throw PlotError.noFiniteSamples }
        return Curve2D(segments: segments, evaluationCount: evaluations, warnings: breaks > 0 ? ["Paths were split at undefined samples or unresolved steep jumps."] : [])
    }

    public static func parametric(range: ClosedRange<Double>, samples: Int = 512, function: (Double) throws -> Point2D) throws -> Curve2D {
        try validateRange(range); try validateSamples(samples)
        let values: [Point2D?] = try (0...samples).map { i in
            let t = range.lowerBound + (range.upperBound - range.lowerBound) * Double(i) / Double(samples)
            guard let point = try evaluatedPlotSample({ try function(t) }), point.isFinite else { return nil }
            return point
        }
        let segments = try assemble(values)
        guard !segments.isEmpty else { throw PlotError.noFiniteSamples }
        return Curve2D(segments: segments, evaluationCount: samples + 1, warnings: ["Uniform parameter sampling; features narrower than a sample interval may be unresolved."])
    }

    public static func polar(range: ClosedRange<Double>, samples: Int = 512, radius: (Double) throws -> Double) throws -> Curve2D {
        try parametric(range: range, samples: samples) { theta in
            let r = try radius(theta)
            return Point2D(x: r * cos(theta), y: r * sin(theta))
        }
    }

    /// Marching squares with a center-value disambiguation of saddle cells.
    public static func implicit(bounds: PlotBounds2D, resolution: Int = 128, function: (Double, Double) throws -> Double) throws -> Curve2D {
        try bounds.validate(); try validateResolution(resolution, maximum: 1024)
        let grid = try sampleGrid(bounds: bounds, resolution: resolution, function: function)
        var segments: [[Point2D]] = [], evaluations = grid.evaluationCount
        func zeroOnEdge(_ p: Point2D, _ q: Point2D, _ fp: Double, _ fq: Double) throws -> Point2D? {
            if fp == 0 { return p }; if fq == 0 { return q }
            var left = p, right = q, fl = fp, fr = fq
            let scale = max(abs(fp), abs(fq))
            var best = abs(fl) < abs(fr) ? left : right, bestValue = min(abs(fl), abs(fr))
            for _ in 0..<18 {
                let mid = Point2D(x: left.x / 2 + right.x / 2, y: left.y / 2 + right.y / 2)
                let fm = try evaluatedPlotSample { try function(mid.x, mid.y) } ?? .nan; evaluations += 1
                if !fm.isFinite { return nil }
                if abs(fm) < bestValue { best = mid; bestValue = abs(fm) }
                if fm == 0 { return mid }
                if (fm < 0) == (fl < 0) { left = mid; fl = fm } else { right = mid; fr = fm }
            }
            // A pole or step can change sign without approaching zero. Do not draw it as a level set.
            return bestValue <= scale * 1e-4 ? best : nil
        }
        for j in 0..<resolution { for i in 0..<resolution {
            if i % 64 == 0 { try Task.checkCancellation() }
            let points = cellPoints(bounds: bounds, resolution: resolution, i: i, j: j)
            let values = [grid.values[j][i], grid.values[j][i + 1], grid.values[j + 1][i + 1], grid.values[j + 1][i]]
            guard values.allSatisfy(\.isFinite) else { continue }
            var crossings: [(Int, Point2D)] = []
            for edge in 0..<4 {
                let next = (edge + 1) % 4
                if values[edge] == 0 && values[next] == 0 {
                    segments.append([points[edge], points[next]])
                } else if (values[edge] < 0) != (values[next] < 0), let crossing = try zeroOnEdge(points[edge], points[next], values[edge], values[next]) {
                    crossings.append((edge, crossing))
                }
            }
            if crossings.count == 2 { segments.append([crossings[0].1, crossings[1].1]) }
            else if crossings.count == 4 {
                let cx = (points[0].x + points[2].x) / 2, cy = (points[0].y + points[2].y) / 2
                let center = try evaluatedPlotSample { try function(cx, cy) } ?? .nan; evaluations += 1
                guard center.isFinite else { continue }
                // Pair edges around the two corners opposite to the center sign.
                if (center < 0) == (values[0] < 0) {
                    segments.append([crossings[0].1, crossings[1].1]); segments.append([crossings[2].1, crossings[3].1])
                } else {
                    segments.append([crossings[0].1, crossings[3].1]); segments.append([crossings[1].1, crossings[2].1])
                }
            }
        } }
        return Curve2D(segments: segments, evaluationCount: evaluations, warnings: ["Implicit contours are grid approximations; singularities and subcell components require a finer grid."])
    }

    /// Piecewise-linear clipping of grid triangles. Includes the region where f(x,y) <= 0.
    public static func inequality(bounds: PlotBounds2D, resolution: Int = 96, function: (Double, Double) throws -> Double) throws -> Region2D {
        try bounds.validate(); try validateResolution(resolution, maximum: 512)
        let grid = try sampleGrid(bounds: bounds, resolution: resolution, function: function)
        var polygons: [[Point2D]] = []
        for j in 0..<resolution { for i in 0..<resolution {
            if i % 64 == 0 { try Task.checkCancellation() }
            let points = cellPoints(bounds: bounds, resolution: resolution, i: i, j: j)
            let values = [grid.values[j][i], grid.values[j][i + 1], grid.values[j + 1][i + 1], grid.values[j + 1][i]]
            guard values.allSatisfy(\.isFinite) else { continue }
            for indices in [[0, 1, 2], [0, 2, 3]] {
                var polygon: [Point2D] = []
                for k in 0..<3 {
                    let a = indices[k], b = indices[(k + 1) % 3], aInside = values[a] <= 0, bInside = values[b] <= 0
                    if aInside { polygon.append(points[a]) }
                    if aInside != bInside { polygon.append(interpolate(points[a], points[b], values[a], values[b])) }
                }
                if polygon.count >= 3 { polygons.append(polygon) }
            }
        } }
        let boundary = try implicit(bounds: bounds, resolution: resolution, function: function)
        return Region2D(polygons: polygons, boundary: boundary, evaluationCount: grid.evaluationCount + boundary.evaluationCount)
    }

    private struct Sample2D { let point: Point2D? }
    private static func assemble(_ points: [Point2D?]) throws -> [[Point2D]] {
        var segments: [[Point2D]] = [], current: [Point2D] = []
        for (index, point) in points.enumerated() {
            if index % 1024 == 0 { try Task.checkCancellation() }
            if let point {
                if current.last != point { current.append(point) }
            } else if !current.isEmpty { segments.append(current); current = [] }
        }
        if !current.isEmpty { segments.append(current) }
        return segments
    }
    private static func sampleGrid(bounds: PlotBounds2D, resolution: Int, function: (Double, Double) throws -> Double) throws -> (values: [[Double]], evaluationCount: Int) {
        var values = Array(repeating: Array(repeating: Double.nan, count: resolution + 1), count: resolution + 1)
        var finiteCount = 0
        for j in 0...resolution {
            let y = bounds.yMin + (bounds.yMax - bounds.yMin) * Double(j) / Double(resolution)
            for i in 0...resolution {
                let x = bounds.xMin + (bounds.xMax - bounds.xMin) * Double(i) / Double(resolution)
                let value = try evaluatedPlotSample { try function(x, y) } ?? .nan
                if value.isFinite { values[j][i] = value; finiteCount += 1 }
            }
        }
        guard finiteCount > 0 else { throw PlotError.noFiniteSamples }
        return (values, (resolution + 1) * (resolution + 1))
    }
    private static func cellPoints(bounds: PlotBounds2D, resolution: Int, i: Int, j: Int) -> [Point2D] {
        let dx = (bounds.xMax - bounds.xMin) / Double(resolution), dy = (bounds.yMax - bounds.yMin) / Double(resolution)
        let x = bounds.xMin + Double(i) * dx, y = bounds.yMin + Double(j) * dy
        return [Point2D(x: x, y: y), Point2D(x: x + dx, y: y), Point2D(x: x + dx, y: y + dy), Point2D(x: x, y: y + dy)]
    }
    private static func interpolate(_ p: Point2D, _ q: Point2D, _ fp: Double, _ fq: Double) -> Point2D {
        let scale = max(abs(fp), abs(fq)), a = scale > 0 ? fp / scale : 0, b = scale > 0 ? fq / scale : 0
        let fraction = a == b ? 0.5 : a / (a - b)
        let t = min(1, max(0, fraction))
        return Point2D(x: (1 - t) * p.x + t * q.x, y: (1 - t) * p.y + t * q.y)
    }
}

/// Ordinary domain failures create plot breaks. Cancellation is control flow and
/// must reach the caller instead of turning a cancelled job into an empty graph.
func evaluatedPlotSample<T>(_ operation: () throws -> T) throws -> T? {
    try Task.checkCancellation()
    do {
        let value = try operation()
        try Task.checkCancellation()
        return value
    }
    catch is CancellationError { throw CancellationError() }
    catch {
        try Task.checkCancellation()
        return nil
    }
}

func validateSamples(_ samples: Int) throws {
    guard samples >= 2, samples <= 100_000 else { throw PlotError.invalidArgument("Sample count must be 2...100000.") }
}
func validateResolution(_ resolution: Int, maximum: Int) throws {
    guard resolution >= 2, resolution <= maximum else { throw PlotError.invalidArgument("Grid resolution must be 2...\(maximum).") }
}
func validateRange(_ range: ClosedRange<Double>) throws {
    guard range.lowerBound.isFinite, range.upperBound.isFinite, range.lowerBound < range.upperBound, (range.upperBound - range.lowerBound).isFinite else { throw PlotError.invalidArgument("Parameter range must be finite and increasing.") }
}
