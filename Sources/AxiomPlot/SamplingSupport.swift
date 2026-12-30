import Foundation

/// One counter covers successful and failed callback evaluations. Cached
/// samples do not consume it. Exhaustion is control flow, not a domain hole.
final class PlotEvaluationBudget {
    let maximum: Int
    private(set) var count = 0
    init(_ maximum: Int) throws {
        guard maximum > 0, maximum <= 100_000_000 else {
            throw PlotError.invalidArgument("The maximum evaluation count must be 1...100000000.")
        }
        self.maximum = maximum
    }
    func evaluate<T>(_ operation: () throws -> T) throws -> T? {
        guard count < maximum else { throw PlotError.evaluationBudgetExceeded }
        count += 1
        return try evaluatedPlotSample(operation)
    }
}

func plotCoordinate(_ lower: Double, _ upper: Double, _ fraction: Double) -> Double {
    lower * (1 - fraction) + upper * fraction
}

func validatePlotGridAxis(_ lower: Double, _ upper: Double, resolution: Int) throws {
    let step = (upper - lower) / Double(resolution)
    let first = plotCoordinate(lower, upper, 1 / Double(resolution))
    let last = plotCoordinate(lower, upper, Double(resolution - 1) / Double(resolution))
    guard step.isFinite, step > 0, first > lower, last < upper else {
        throw PlotError.invalidArgument("The requested grid spacing cannot be distinguished at these binary64 coordinates. Widen the range or reduce the resolution.")
    }
}

/// A sign change is insufficient at a pole or discontinuous step. Require an
/// actual reduction relative to the SMALLER original endpoint residual. Using
/// the larger endpoint would accept a nonzero step such as 1e-12 -> -1.
/// This remains a numerical root candidate, not a proof of continuity.
func resolvedPlotEdgeRoot(_ first: Double, _ second: Double,
                          evaluate: (Double) throws -> Double?) throws -> Double? {
    if first == 0 { return 0 }; if second == 0 { return 1 }
    guard first.isFinite, second.isFinite, (first < 0) != (second < 0) else { return nil }
    let initialResidual = min(abs(first), abs(second)), target = initialResidual * 1e-6
    var left = 0.0, right = 1.0, fl = first, fr = second
    var best: Double?, bestResidual = initialResidual
    for iteration in 0..<64 {
        try Task.checkCancellation()
        let scale = max(abs(fl), abs(fr))
        let a = fl / scale, b = fr / scale
        let fraction = a / (a - b)
        let secant = plotCoordinate(left, right, fraction)
        // The first interpolation finds affine roots near an endpoint exactly.
        // Afterwards alternate bisection with safeguarded interpolation so a
        // highly unbalanced field cannot stall a false-position iteration.
        let useSecant = iteration == 0 || (iteration % 2 == 0 && fraction > 0.1 && fraction < 0.9)
        let middle = useSecant ? secant : left / 2 + right / 2
        guard middle > left, middle < right else { break }
        guard let value = try evaluate(middle), value.isFinite else { return nil }
        if value == 0 { return middle }
        let residual = abs(value)
        if residual < bestResidual { bestResidual = residual; best = middle }
        if residual <= target, residual < initialResidual { return middle }
        if (value < 0) == (fl < 0) { left = middle; fl = value }
        else { right = middle; fr = value }
    }
    return bestResidual <= target && bestResidual < initialResidual ? best : nil
}

/// Scale coordinates before subtraction. Large affine slopes are continuous
/// and need no artificial jump cut, including coordinates around 1e200.
func plotChordResolved(_ first: Point3D, _ middle: Point3D, _ last: Point3D) -> Bool {
    let scale = max(abs(first.x), abs(first.y), abs(first.z), abs(middle.x), abs(middle.y), abs(middle.z), abs(last.x), abs(last.y), abs(last.z))
    if scale == 0 { return true }
    func scaled(_ p: Point3D) -> Point3D { Point3D(x: p.x / scale, y: p.y / scale, z: p.z / scale) }
    let a = scaled(first), b = scaled(middle), c = scaled(last)
    let chord = (c - a).length
    let error = (b - (a * 0.5 + c * 0.5)).length
    return error <= 0.025 * chord + 64 * Double.ulpOfOne
}

/// A finite unit face normal without squaring/cross-multiplying unscaled
/// coordinates. This preserves very large slopes and very small valid meshes.
func plotTriangleNormal(_ a: Point3D, _ b: Point3D, _ c: Point3D) -> Point3D {
    var u = b - a, v = c - a
    if !u.isFinite || !v.isFinite {
        let scale = max(abs(a.x), abs(a.y), abs(a.z), abs(b.x), abs(b.y), abs(b.z), abs(c.x), abs(c.y), abs(c.z))
        guard scale.isFinite, scale > 0 else { return Point3D(x: 0, y: 0, z: 0) }
        let first = Point3D(x: a.x / scale, y: a.y / scale, z: a.z / scale)
        u = Point3D(x: b.x / scale, y: b.y / scale, z: b.z / scale) - first
        v = Point3D(x: c.x / scale, y: c.y / scale, z: c.z / scale) - first
    }
    return u.normalized().cross(v.normalized()).normalized()
}

struct SampledParameterCurve {
    let segments: [[Point3D]]
    let parameters: [[PlotSampleParameters]]
    let evaluations: Int
    let warnings: [String]
}

struct ParameterCurveVertex: Equatable {
    let point: Point3D
    let parameters: PlotSampleParameters
}

/// Shared by 2D, polar and 3D curves. Refinement tests continuity relative to
/// local chord geometry, so an affine steep line is retained while a pole or
/// a persistent finite jump is split at the resolution limit.
func sampleParameterCurve(range: ClosedRange<Double>, samples: Int, maximumEvaluations: Int,
                          function: (Double) throws -> ParameterCurveVertex) throws -> SampledParameterCurve {
    try validateRange(range); try validateSamples(samples)
    let budget = try PlotEvaluationBudget(maximumEvaluations)
    struct Sample { let vertex: ParameterCurveVertex? }
    var cache: [Double: Sample] = [:], unresolved = 0, undefined = 0
    func evaluate(_ parameter: Double) throws -> ParameterCurveVertex? {
        if let value = cache[parameter] { return value.vertex }
        let value = try budget.evaluate { try function(parameter) }
        let vertex = value.flatMap { $0.point.isFinite ? $0 : nil }
        if vertex == nil { undefined += 1 }
        cache[parameter] = Sample(vertex: vertex)
        return vertex
    }
    func refine(_ lower: Double, _ upper: Double, _ a: ParameterCurveVertex?, _ b: ParameterCurveVertex?, _ depth: Int) throws -> [ParameterCurveVertex?] {
        let midpoint = lower / 2 + upper / 2
        guard midpoint > lower, midpoint < upper else { unresolved += 1; return [a, nil, b] }
        let middle = try evaluate(midpoint)
        let quarter = try evaluate(lower / 2 + midpoint / 2), threeQuarter = try evaluate(midpoint / 2 + upper / 2)
        if a == nil, b == nil, middle == nil, quarter == nil, threeQuarter == nil { return [nil] }
        if let a, let b, let middle, let quarter, let threeQuarter,
           plotChordResolved(a.point, middle.point, b.point), plotChordResolved(a.point, quarter.point, middle.point),
           plotChordResolved(middle.point, threeQuarter.point, b.point) { return [a, b] }
        if depth >= 18 {
            unresolved += 1
            return [a, nil, quarter, nil, middle, nil, threeQuarter, nil, b]
        }
        let left = try refine(lower, midpoint, a, middle, depth + 1)
        let right = try refine(midpoint, upper, middle, b, depth + 1)
        return left + right.dropFirst()
    }
    var ordered: [ParameterCurveVertex?] = []
    for index in 0..<samples {
        try Task.checkCancellation()
        let lower = plotCoordinate(range.lowerBound, range.upperBound, Double(index) / Double(samples))
        let upper = plotCoordinate(range.lowerBound, range.upperBound, Double(index + 1) / Double(samples))
        let a = try evaluate(lower), b = try evaluate(upper)
        let values = try refine(lower, upper, a, b, 0)
        ordered.append(contentsOf: index == 0 ? values : Array(values.dropFirst()))
    }
    var segments: [[ParameterCurveVertex]] = [], current: [ParameterCurveVertex] = []
    for (index, vertex) in ordered.enumerated() {
        if index % 1024 == 0 { try Task.checkCancellation() }
        if let vertex {
            // Equal xyz is not equal provenance: a retraced or stationary
            // parameterized curve can assign a different color to each t.
            if current.last != vertex { current.append(vertex) }
        } else if !current.isEmpty { segments.append(current); current = [] }
    }
    if !current.isEmpty { segments.append(current) }
    guard !segments.isEmpty else { throw PlotError.noFiniteSamples }
    var warnings = ["Adaptive finite parameter samples cannot prove continuity or resolve every subinterval feature."]
    if unresolved > 0 { warnings.append("Split \(unresolved) parameter intervals whose continuity or curvature could not be resolved at the refinement limit.") }
    if undefined > 0 { warnings.append("Excluded \(undefined) non-finite or undefined parameter samples; their intervals are not treated as connected curves.") }
    return SampledParameterCurve(segments: segments.map { $0.map(\.point) }, parameters: segments.map { $0.map(\.parameters) },
                                 evaluations: budget.count, warnings: warnings)
}
