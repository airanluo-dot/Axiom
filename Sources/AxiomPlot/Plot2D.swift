import Foundation

/// A host's structural or resource failure must escape sampling instead of
/// becoming a local undefined-domain hole. Ordinary domain errors stay local.
public protocol PlotUnrecoverableSampleError: Error {}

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
    public static let adaptiveSamplingNotice = "Finite adaptive samples cannot prove continuity or resolve all narrow features."
    public var segments: [[Point2D]]
    public var evaluationCount: Int
    public var warnings: [String]
    /// Original sample parameters in exactly the same segment/vertex order.
    /// Nil means no parameter provenance (for example an implicit curve).
    public var parameters: [[PlotSampleParameters]]?
    public init(segments: [[Point2D]], evaluationCount: Int = 0, warnings: [String] = [], parameters: [[PlotSampleParameters]]? = nil) {
        self.segments = segments; self.evaluationCount = evaluationCount; self.warnings = warnings; self.parameters = parameters
    }
    public func validateParameters() throws {
        try validateParameterSegments(parameters, lengths: segments.map(\.count), kinds: [.curve, .polar])
    }
    private enum CodingKeys: String, CodingKey { case segments, evaluationCount, warnings, parameters }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        segments = try values.decode([[Point2D]].self, forKey: .segments)
        evaluationCount = try values.decodeIfPresent(Int.self, forKey: .evaluationCount) ?? 0
        warnings = try values.decodeIfPresent([String].self, forKey: .warnings) ?? []
        parameters = try values.decodeIfPresent([[PlotSampleParameters]].self, forKey: .parameters)
        try validateParameters()
    }
    public func encode(to encoder: Encoder) throws {
        try validateParameters()
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(segments, forKey: .segments)
        try values.encode(evaluationCount, forKey: .evaluationCount)
        try values.encode(warnings, forKey: .warnings)
        try values.encodeIfPresent(parameters, forKey: .parameters)
    }
}
public struct Region2D: Codable, Sendable {
    public var polygons: [[Point2D]]
    public var boundary: Curve2D
    public var evaluationCount: Int
    public var warnings: [String]
    public init(polygons: [[Point2D]], boundary: Curve2D, evaluationCount: Int, warnings: [String] = []) {
        self.polygons = polygons; self.boundary = boundary; self.evaluationCount = evaluationCount; self.warnings = warnings
    }
    private enum CodingKeys: String, CodingKey { case polygons, boundary, evaluationCount, warnings }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        polygons = try values.decode([[Point2D]].self, forKey: .polygons)
        boundary = try values.decode(Curve2D.self, forKey: .boundary)
        evaluationCount = try values.decode(Int.self, forKey: .evaluationCount)
        warnings = try values.decodeIfPresent([String].self, forKey: .warnings) ?? []
    }
}

public enum PlotSampler2D {
    /// Adaptive midpoint and quarter-point refinement. Domain failures and
    /// unresolved jumps split paths without discarding continuous affine slopes.
    /// This is a numerical rendering approximation, not a proof of continuity or exhaustive root isolation.
    public static func explicit(bounds: PlotBounds2D, samples: Int = 256, tolerance: Double = 0.002, maximumEvaluations: Int = 1_000_000, function: (Double) throws -> Double) throws -> Curve2D {
        try bounds.validate(); try validateSamples(samples)
        guard tolerance > 0, tolerance.isFinite else { throw PlotError.invalidArgument("Plot tolerance must be positive and finite.") }
        let yScale = bounds.yMax - bounds.yMin
        let budget = try PlotEvaluationBudget(maximumEvaluations)
        var cache: [Double: Sample2D] = [:], breaks = 0, undefined = 0
        func evaluate(_ x: Double) throws -> Point2D? {
            if let cached = cache[x] { return cached.point }
            let value = try budget.evaluate { try function(x) }
            let point = value.flatMap { $0.isFinite ? Point2D(x: x, y: $0) : nil }
            if point == nil { undefined += 1 }
            cache[x] = Sample2D(point: point); return point
        }
        func refine(_ left: Double, _ right: Double, _ p: Point2D?, _ q: Point2D?, _ depth: Int) throws -> [Point2D?] {
            let middle = left / 2 + right / 2
            if middle == left || middle == right { breaks += 1; return [p, nil, q] }
            let m = try evaluate(middle)
            let quarter = try evaluate(left / 2 + middle / 2), threeQuarter = try evaluate(middle / 2 + right / 2)
            if p == nil && q == nil && m == nil && quarter == nil && threeQuarter == nil { return [nil] }
            if let p, let q, let m, let quarter, let threeQuarter {
                let scale = max(abs(p.y), abs(q.y), abs(m.y), abs(quarter.y), abs(threeQuarter.y), yScale)
                let midpointError = abs(m.y / scale - (p.y / scale * 0.5 + q.y / scale * 0.5))
                let firstError = abs(quarter.y / scale - (p.y / scale * 0.75 + q.y / scale * 0.25))
                let lastError = abs(threeQuarter.y / scale - (p.y / scale * 0.25 + q.y / scale * 0.75))
                let deviation = max(midpointError, firstError, lastError)
                let allowed = max(tolerance * (yScale / scale), 64 * Double.ulpOfOne)
                // A large affine slope is not a discontinuity. Requiring a
                // small vertical jump used to erase legitimate steep lines.
                if deviation <= allowed { return [p, q] }
                if depth >= 14 {
                    breaks += 1; return [p, nil, quarter, nil, m, nil, threeQuarter, nil, q]
                }
                // Avoid spending recursion on a smooth branch entirely far outside the viewport.
                let ys = [p.y, q.y, m.y, quarter.y, threeQuarter.y]
                let outside = ys.allSatisfy({ ($0 - bounds.yMax) / yScale > 10 }) || ys.allSatisfy({ (bounds.yMin - $0) / yScale > 10 })
                func spatial(_ point: Point2D) -> Point3D { Point3D(x: point.x, y: point.y, z: 0) }
                if outside, plotChordResolved(spatial(p), spatial(m), spatial(q)),
                   plotChordResolved(spatial(p), spatial(quarter), spatial(m)),
                   plotChordResolved(spatial(m), spatial(threeQuarter), spatial(q)) {
                    return [p, quarter, m, threeQuarter, q]
                }
            } else if depth >= 14 { breaks += 1; return [p, nil, quarter, nil, m, nil, threeQuarter, nil, q] }
            let first = try refine(left, middle, p, m, depth + 1)
            let second = try refine(middle, right, m, q, depth + 1)
            return first + second.dropFirst()
        }
        var ordered: [Point2D?] = []
        for i in 0..<samples {
            if i % 64 == 0 { try Task.checkCancellation() }
            let left = plotCoordinate(bounds.xMin, bounds.xMax, Double(i) / Double(samples))
            let right = plotCoordinate(bounds.xMin, bounds.xMax, Double(i + 1) / Double(samples))
            let p = try evaluate(left), q = try evaluate(right)
            let chunk = try refine(left, right, p, q, 0)
            ordered.append(contentsOf: i == 0 ? chunk : Array(chunk.dropFirst()))
        }
        let segments = try assemble(ordered)
        guard !segments.isEmpty else { throw PlotError.noFiniteSamples }
        var warnings = [Curve2D.adaptiveSamplingNotice]
        if breaks > 0 { warnings.append("Split \(breaks) intervals at undefined samples or unresolved curvature/discontinuities; a gap is not proof of an empty solution interval.") }
        if undefined > 0 { warnings.append("Excluded \(undefined) non-finite or undefined samples.") }
        return Curve2D(segments: segments, evaluationCount: budget.count, warnings: warnings)
    }

    public static func parametric(range: ClosedRange<Double>, samples: Int = 512, maximumEvaluations: Int = 1_000_000, function: (Double) throws -> Point2D) throws -> Curve2D {
        let result = try sampleParameterCurve(range: range, samples: samples, maximumEvaluations: maximumEvaluations) { parameter in
            let point = try function(parameter)
            return ParameterCurveVertex(point: Point3D(x: point.x, y: point.y, z: 0), parameters: .curve(t: parameter))
        }
        let segments = result.segments.map { $0.map { Point2D(x: $0.x, y: $0.y) } }
        return Curve2D(segments: segments, evaluationCount: result.evaluations, warnings: result.warnings, parameters: result.parameters)
    }

    /// Range and callback theta both use angleUnit. The original signed radius
    /// and unwrapped angle are captured in the same evaluation as the position.
    public static func polar(range: ClosedRange<Double>, samples: Int = 512, maximumEvaluations: Int = 1_000_000, angleUnit: PlotAngleUnit = .radians, radius: (Double) throws -> Double) throws -> Curve2D {
        let result = try sampleParameterCurve(range: range, samples: samples, maximumEvaluations: maximumEvaluations) { theta in
            let r = try radius(theta)
            let radians = angleUnit == .degrees ? (theta / 180) * .pi : theta
            let point = Point3D(x: r * cos(radians), y: r * sin(radians), z: 0)
            return ParameterCurveVertex(point: point, parameters: .polar(theta: theta, radius: r, angleUnit: angleUnit))
        }
        let segments = result.segments.map { $0.map { Point2D(x: $0.x, y: $0.y) } }
        return Curve2D(segments: segments, evaluationCount: result.evaluations, warnings: result.warnings, parameters: result.parameters)
    }

    /// A square grid refined at cell centers, triangulated for unambiguous
    /// saddle connectivity. Center samples also reveal some closed components
    /// with no sign change on the original square edges.
    public static func implicit(bounds: PlotBounds2D, resolution: Int = 128, maximumEvaluations: Int = 4_000_000, function: (Double, Double) throws -> Double) throws -> Curve2D {
        try bounds.validate(); try validateResolution(resolution, maximum: 1024)
        let budget = try PlotEvaluationBudget(maximumEvaluations)
        let grid = try sampleGrid(bounds: bounds, resolution: resolution, budget: budget, function: function)
        return try contours(bounds: bounds, resolution: resolution, grid: grid, budget: budget, function: function)
    }

    private struct FieldGrid { let values: [[Double]]; let evaluationCount: Int }
    private struct FieldPointKey: Hashable {
        let x: Double; let y: Double
        init(_ point: Point2D) { x = point.x; y = point.y }
    }
    private struct FieldEdgeKey: Hashable {
        let first: FieldPointKey; let second: FieldPointKey
        init(_ p: Point2D, _ q: Point2D) {
            if p.x < q.x || (p.x == q.x && p.y <= q.y) { first = FieldPointKey(p); second = FieldPointKey(q) }
            else { first = FieldPointKey(q); second = FieldPointKey(p) }
        }
    }
    private struct FieldSample { let value: Double? }
    private struct EdgeZero { let point: Point2D? }

    private static func contours(bounds: PlotBounds2D, resolution: Int, grid: FieldGrid, budget: PlotEvaluationBudget,
                                 function: (Double, Double) throws -> Double) throws -> Curve2D {
        let startCount = budget.count
        var centers = Array(repeating: Array(repeating: Double.nan, count: resolution), count: resolution)
        func evaluate(_ point: Point2D) throws -> Double? {
            guard let value = try budget.evaluate({ try function(point.x, point.y) }), value.isFinite else { return nil }
            return value
        }
        for j in 0..<resolution { for i in 0..<resolution {
            let points = cellPoints(bounds: bounds, resolution: resolution, i: i, j: j)
            let center = midpoint(points[0], points[2])
            centers[j][i] = try evaluate(center) ?? .nan
        } }
        if grid.values.joined().allSatisfy({ $0 == 0 }), centers.joined().allSatisfy({ $0 == 0 }) {
            return Curve2D(segments: [], evaluationCount: grid.evaluationCount + budget.count - startCount,
                           warnings: ["All grid and center samples are zero: no unique one-dimensional contour is represented. For an identically zero field the solution is the entire viewport, not its grid lines. Finite samples alone do not prove that the field is identically zero."])
        }
        var segments: [[Point2D]] = [], roots: [FieldEdgeKey: EdgeZero] = [:]
        var emitted: Set<FieldEdgeKey> = [], forbiddenZeroEdges: Set<FieldEdgeKey> = [], isolated: Set<FieldPointKey> = []
        var rejectedRoots = 0, undefinedChords = 0, undefinedTriangles = 0, zeroTriangles = 0
        func root(_ p: Point2D, _ q: Point2D, _ fp: Double, _ fq: Double) throws -> Point2D? {
            let key = FieldEdgeKey(p, q)
            if let cached = roots[key] { return cached.point }
            let fraction = try resolvedPlotEdgeRoot(fp, fq) { fraction in
                try evaluate(interpolate(p, q, fraction: fraction))
            }
            let point = fraction.map { interpolate(p, q, fraction: $0) }
            if point == nil { rejectedRoots += 1 }
            roots[key] = EdgeZero(point: point)
            return point
        }
        func append(_ first: Point2D, _ second: Point2D, zeroEdge: Bool = false) throws {
            if first == second {
                if isolated.insert(FieldPointKey(first)).inserted { segments.append([first]) }
                return
            }
            let key = FieldEdgeKey(first, second)
            if emitted.contains(key) { return }
            if forbiddenZeroEdges.contains(key) {
                for point in [first, second] where isolated.insert(FieldPointKey(point)).inserted { segments.append([point]) }
                return
            }
            for fraction in [0.25, 0.5, 0.75] {
                guard let value = try evaluate(interpolate(first, second, fraction: fraction)) else { undefinedChords += 1; return }
                if zeroEdge, value != 0 { rejectedRoots += 1; forbiddenZeroEdges.insert(key); return }
            }
            emitted.insert(key); segments.append([first, second])
        }
        for j in 0..<resolution { for i in 0..<resolution {
            if i % 64 == 0 { try Task.checkCancellation() }
            var points = cellPoints(bounds: bounds, resolution: resolution, i: i, j: j)
            points.append(midpoint(points[0], points[2]))
            let values = [grid.values[j][i], grid.values[j][i + 1], grid.values[j + 1][i + 1], grid.values[j + 1][i], centers[j][i]]
            for corner in 0..<4 {
                let indices = [corner, (corner + 1) % 4, 4]
                guard indices.allSatisfy({ values[$0].isFinite }) else { undefinedTriangles += 1; continue }
                if indices.allSatisfy({ values[$0] == 0 }) { zeroTriangles += 1; continue }
                var crossings: [Point2D] = []
                for edge in 0..<3 {
                    let a = indices[edge], b = indices[(edge + 1) % 3]
                    if values[a] == 0, values[b] == 0 {
                        try append(points[a], points[b], zeroEdge: true)
                    } else if values[a] == 0 || values[b] == 0 || (values[a] < 0) != (values[b] < 0) {
                        if let point = try root(points[a], points[b], values[a], values[b]), !crossings.contains(point) { crossings.append(point) }
                    }
                }
                if crossings.count == 2 { try append(crossings[0], crossings[1]) }
                else if crossings.count == 1, isolated.insert(FieldPointKey(crossings[0])).inserted { segments.append([crossings[0]]) }
            }
        } }
        var warnings = ["Implicit contours use finite grid, center and edge samples; unresolved small components or singularities may remain. A sampled chord is a rendering approximation, not a proof of a continuous zero set."]
        if rejectedRoots > 0 { warnings.append("Rejected \(rejectedRoots) sign changes/zero-endpoint edges that did not demonstrate convergence toward zero; poles and discontinuous steps are not drawn as roots.") }
        if undefinedChords > 0 || undefinedTriangles > 0 { warnings.append("Omitted \(undefinedTriangles) triangles and \(undefinedChords) contour chords containing detected undefined samples; the excluded cells remain unresolved.") }
        if zeroTriangles > 0 { warnings.append("\(zeroTriangles) sampled triangles have all-zero vertices. A zero-valued area does not define a unique contour; their grid edges are not fabricated as a curve.") }
        if segments.isEmpty { warnings.append("No contour was resolved by these samples. This is not a proof that the equation has no solutions.") }
        return Curve2D(segments: segments, evaluationCount: grid.evaluationCount + budget.count - startCount, warnings: warnings)
    }

    /// Conservative sampled triangle clipping for f(x,y) <= 0. A sign change
    /// across a pole is not linearly interpolated into a fictitious zero. Cells
    /// with unresolved signs or undefined interiors are refined, then omitted
    /// with diagnostics rather than filled across an unknown domain boundary.
    public static func inequality(bounds: PlotBounds2D, resolution: Int = 96, maximumEvaluations: Int = 4_000_000, function: (Double, Double) throws -> Double) throws -> Region2D {
        try bounds.validate(); try validateResolution(resolution, maximum: 512)
        let budget = try PlotEvaluationBudget(maximumEvaluations)
        let grid = try sampleGrid(bounds: bounds, resolution: resolution, budget: budget, function: function)
        var cache: [FieldPointKey: FieldSample] = [:], intersections: [FieldEdgeKey: EdgeZero] = [:]
        for j in 0...resolution { for i in 0...resolution {
            let point = Point2D(x: plotCoordinate(bounds.xMin, bounds.xMax, Double(i) / Double(resolution)),
                                y: plotCoordinate(bounds.yMin, bounds.yMax, Double(j) / Double(resolution)))
            let value = grid.values[j][i]
            cache[FieldPointKey(point)] = FieldSample(value: value.isFinite ? value : nil)
        } }
        func evaluate(_ point: Point2D) throws -> Double? {
            let key = FieldPointKey(point)
            if let cached = cache[key] { return cached.value }
            let result = try budget.evaluate { try function(point.x, point.y) }
            let value = result.flatMap { $0.isFinite ? $0 : nil }
            cache[key] = FieldSample(value: value)
            return value
        }
        func intersection(_ p: Point2D, _ q: Point2D, _ fp: Double, _ fq: Double) throws -> Point2D? {
            let key = FieldEdgeKey(p, q)
            if let cached = intersections[key] { return cached.point }
            guard let fraction = try resolvedPlotEdgeRoot(fp, fq, evaluate: { try evaluate(interpolate(p, q, fraction: $0)) }) else {
                intersections[key] = EdgeZero(point: nil); return nil
            }
            let candidate = interpolate(p, q, fraction: fraction)
            guard let value = try evaluate(candidate) else { intersections[key] = EdgeZero(point: nil); return nil }
            if value <= 0 { intersections[key] = EdgeZero(point: candidate); return candidate }
            // Return the known INSIDE side of the final bracket. A small
            // positive residual must not become a filled outside vertex.
            var inside = fp <= 0 ? 0.0 : 1.0, outside = fraction
            for _ in 0..<36 {
                let mid = inside / 2 + outside / 2
                if mid == inside || mid == outside { break }
                guard let sampled = try evaluate(interpolate(p, q, fraction: mid)) else { intersections[key] = EdgeZero(point: nil); return nil }
                if sampled <= 0 { inside = mid } else { outside = mid }
            }
            let result = interpolate(p, q, fraction: inside)
            intersections[key] = EdgeZero(point: result)
            return result
        }
        var polygons: [[Point2D]] = [], unresolved = 0
        func validPolygon(_ polygon: [Point2D]) throws -> Bool {
            let count = Double(polygon.count)
            let center = polygon.reduce(Point2D(x: 0, y: 0)) { partial, point in
                Point2D(x: partial.x + point.x / count, y: partial.y + point.y / count)
            }
            guard let middleValue = try evaluate(center), middleValue <= 0 else { return false }
            for index in polygon.indices {
                guard let value = try evaluate(polygon[index]), value <= 0 else { return false }
                let next = polygon[(index + 1) % polygon.count]
                for fraction in [0.25, 0.5, 0.75] {
                    guard let value = try evaluate(interpolate(polygon[index], next, fraction: fraction)), value <= 0 else { return false }
                }
            }
            return true
        }
        func process(_ points: [Point2D], _ values: [Double?], _ depth: Int) throws {
            try Task.checkCancellation()
            let midpoints = [midpoint(points[0], points[1]), midpoint(points[1], points[2]), midpoint(points[2], points[0])]
            let midValues = try midpoints.map(evaluate)
            let center = Point2D(x: points[0].x / 3 + points[1].x / 3 + points[2].x / 3,
                                 y: points[0].y / 3 + points[1].y / 3 + points[2].y / 3)
            let centerValue = try evaluate(center)
            let probes = values + midValues + [centerValue]
            if probes.allSatisfy({ $0 == nil }) { unresolved += 1; return }
            if probes.allSatisfy({ $0.map { $0 > 0 } ?? false }) { return }
            if probes.allSatisfy({ $0.map { $0 <= 0 } ?? false }) {
                if try validPolygon(points) { polygons.append(points); return }
            } else if values.allSatisfy({ $0 != nil }), probes.allSatisfy({ $0 != nil }) {
                let finite = values.map { $0! }
                var polygon: [Point2D] = [], resolved = true
                for index in 0..<3 {
                    let next = (index + 1) % 3, inside = finite[index] <= 0, nextInside = finite[next] <= 0
                    if inside, !polygon.contains(points[index]) { polygon.append(points[index]) }
                    if inside != nextInside {
                        if let point = try intersection(points[index], points[next], finite[index], finite[next]) {
                            if !polygon.contains(point) { polygon.append(point) }
                        } else { resolved = false; break }
                    }
                }
                if resolved, polygon.count >= 3, try validPolygon(polygon) { polygons.append(polygon); return }
                if resolved, polygon.count < 3, probes.allSatisfy({ $0.map { $0 >= 0 } ?? false }) { return }
            }
            guard depth < 5 else { unresolved += 1; return }
            try process([points[0], midpoints[0], midpoints[2]], [values[0], midValues[0], midValues[2]], depth + 1)
            try process([midpoints[0], points[1], midpoints[1]], [midValues[0], values[1], midValues[1]], depth + 1)
            try process([midpoints[2], midpoints[1], points[2]], [midValues[2], midValues[1], values[2]], depth + 1)
            try process([midpoints[0], midpoints[1], midpoints[2]], midValues, depth + 1)
        }
        for j in 0..<resolution { for i in 0..<resolution {
            let points = cellPoints(bounds: bounds, resolution: resolution, i: i, j: j)
            let field = [grid.values[j][i], grid.values[j][i + 1], grid.values[j + 1][i + 1], grid.values[j + 1][i]]
            let values = field.map { $0.isFinite ? Optional($0) : nil }
            try process([points[0], points[1], points[2]], [values[0], values[1], values[2]], 0)
            try process([points[0], points[2], points[3]], [values[0], values[2], values[3]], 0)
        } }
        let boundary = try contours(bounds: bounds, resolution: resolution, grid: grid, budget: budget, function: function)
        var warnings = ["Inequality polygons are finite sampled approximations. Interior and edge probes reject detected outside/undefined points, but cannot certify every point in a cell or exclude narrower unseen holes."]
        if unresolved > 0 { warnings.append("Omitted \(unresolved) unresolved triangles at domain or sign boundaries after refinement; their area is not asserted to be empty.") }
        if polygons.isEmpty { warnings.append("No filled region was resolved by the samples; this does not prove that the inequality has no solutions.") }
        return Region2D(polygons: polygons, boundary: boundary, evaluationCount: budget.count, warnings: warnings + boundary.warnings)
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
    private static func sampleGrid(bounds: PlotBounds2D, resolution: Int, budget: PlotEvaluationBudget, function: (Double, Double) throws -> Double) throws -> FieldGrid {
        try validatePlotGridAxis(bounds.xMin, bounds.xMax, resolution: resolution)
        try validatePlotGridAxis(bounds.yMin, bounds.yMax, resolution: resolution)
        let start = budget.count
        var values = Array(repeating: Array(repeating: Double.nan, count: resolution + 1), count: resolution + 1)
        var finiteCount = 0
        for j in 0...resolution {
            let y = plotCoordinate(bounds.yMin, bounds.yMax, Double(j) / Double(resolution))
            for i in 0...resolution {
                let x = plotCoordinate(bounds.xMin, bounds.xMax, Double(i) / Double(resolution))
                let value = try budget.evaluate { try function(x, y) } ?? .nan
                if value.isFinite { values[j][i] = value; finiteCount += 1 }
            }
        }
        guard finiteCount > 0 else { throw PlotError.noFiniteSamples }
        return FieldGrid(values: values, evaluationCount: budget.count - start)
    }
    private static func cellPoints(bounds: PlotBounds2D, resolution: Int, i: Int, j: Int) -> [Point2D] {
        let x0 = plotCoordinate(bounds.xMin, bounds.xMax, Double(i) / Double(resolution))
        let x1 = plotCoordinate(bounds.xMin, bounds.xMax, Double(i + 1) / Double(resolution))
        let y0 = plotCoordinate(bounds.yMin, bounds.yMax, Double(j) / Double(resolution))
        let y1 = plotCoordinate(bounds.yMin, bounds.yMax, Double(j + 1) / Double(resolution))
        return [Point2D(x: x0, y: y0), Point2D(x: x1, y: y0), Point2D(x: x1, y: y1), Point2D(x: x0, y: y1)]
    }
    private static func midpoint(_ p: Point2D, _ q: Point2D) -> Point2D { interpolate(p, q, fraction: 0.5) }
    private static func interpolate(_ p: Point2D, _ q: Point2D, fraction: Double) -> Point2D {
        Point2D(x: plotCoordinate(p.x, q.x, fraction), y: plotCoordinate(p.y, q.y, fraction))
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
    catch PlotError.evaluationBudgetExceeded { throw PlotError.evaluationBudgetExceeded }
    catch let error as any PlotUnrecoverableSampleError { throw error }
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
