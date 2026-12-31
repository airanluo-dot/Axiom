import Foundation

public struct Point3D: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double
    public init(x: Double, y: Double, z: Double) { self.x = x; self.y = y; self.z = z }
    public var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }
    public var length: Double { hypot(hypot(x, y), z) }
    public func normalized() -> Point3D {
        let scale = max(abs(x), abs(y), abs(z))
        guard isFinite, scale > 0 else { return Point3D(x: 0, y: 0, z: 0) }
        let scaled = Point3D(x: x / scale, y: y / scale, z: z / scale), norm = scaled.length
        return Point3D(x: scaled.x / norm, y: scaled.y / norm, z: scaled.z / norm)
    }
    public func dot(_ other: Point3D) -> Double { x * other.x + y * other.y + z * other.z }
    public func cross(_ other: Point3D) -> Point3D { Point3D(x: y * other.z - z * other.y, y: z * other.x - x * other.z, z: x * other.y - y * other.x) }
    public static func + (lhs: Point3D, rhs: Point3D) -> Point3D { Point3D(x: lhs.x + rhs.x, y: lhs.y + rhs.y, z: lhs.z + rhs.z) }
    public static func - (lhs: Point3D, rhs: Point3D) -> Point3D { Point3D(x: lhs.x - rhs.x, y: lhs.y - rhs.y, z: lhs.z - rhs.z) }
    public static func * (lhs: Point3D, rhs: Double) -> Point3D { Point3D(x: lhs.x * rhs, y: lhs.y * rhs, z: lhs.z * rhs) }
}
public struct Triangle3D: Codable, Equatable, Sendable {
    public let a: Int
    public let b: Int
    public let c: Int
    public init(a: Int, b: Int, c: Int) { self.a = a; self.b = b; self.c = c }
}
public struct PlotBounds3D: Codable, Equatable, Sendable {
    public var xMin: Double
    public var xMax: Double
    public var yMin: Double
    public var yMax: Double
    public var zMin: Double
    public var zMax: Double
    public init(xMin: Double = -5, xMax: Double = 5, yMin: Double = -5, yMax: Double = 5, zMin: Double = -5, zMax: Double = 5) {
        self.xMin = xMin; self.xMax = xMax; self.yMin = yMin; self.yMax = yMax; self.zMin = zMin; self.zMax = zMax
    }
    public func validate() throws {
        guard [xMin, xMax, yMin, yMax, zMin, zMax].allSatisfy(\.isFinite), xMin < xMax, yMin < yMax, zMin < zMax, [xMax - xMin, yMax - yMin, zMax - zMin].allSatisfy(\.isFinite) else { throw PlotError.invalidArgument("3D plot bounds must be finite and increasing.") }
    }
}
public struct Mesh3D: Codable, Sendable {
    public var vertices: [Point3D]
    public var normals: [Point3D]
    public var triangles: [Triangle3D]
    public var evaluationCount: Int
    public var warnings: [String]
    /// Actual u/v inputs, one for every retained vertex; nil for nonparametric meshes.
    public var parameters: [PlotSampleParameters]?
    public init(vertices: [Point3D], normals: [Point3D], triangles: [Triangle3D], evaluationCount: Int = 0, warnings: [String] = [], parameters: [PlotSampleParameters]? = nil) {
        self.vertices = vertices; self.normals = normals; self.triangles = triangles; self.evaluationCount = evaluationCount; self.warnings = warnings; self.parameters = parameters
    }
    public func validateParameters() throws {
        try validateParameterSegments(parameters.map { [$0] }, lengths: [vertices.count], kinds: [.surface])
    }
    private enum CodingKeys: String, CodingKey { case vertices, normals, triangles, evaluationCount, warnings, parameters }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        vertices = try values.decode([Point3D].self, forKey: .vertices)
        normals = try values.decode([Point3D].self, forKey: .normals)
        triangles = try values.decode([Triangle3D].self, forKey: .triangles)
        evaluationCount = try values.decodeIfPresent(Int.self, forKey: .evaluationCount) ?? 0
        warnings = try values.decodeIfPresent([String].self, forKey: .warnings) ?? []
        parameters = try values.decodeIfPresent([PlotSampleParameters].self, forKey: .parameters)
        try validateParameters()
    }
    public func encode(to encoder: Encoder) throws {
        try validateParameters()
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(vertices, forKey: .vertices); try values.encode(normals, forKey: .normals)
        try values.encode(triangles, forKey: .triangles); try values.encode(evaluationCount, forKey: .evaluationCount)
        try values.encode(warnings, forKey: .warnings); try values.encodeIfPresent(parameters, forKey: .parameters)
    }
}
public struct Curve3D: Codable, Sendable {
    public let segments: [[Point3D]]
    public let evaluationCount: Int
    public let warnings: [String]
    public let parameters: [[PlotSampleParameters]]?
    public init(segments: [[Point3D]], evaluationCount: Int, warnings: [String] = [], parameters: [[PlotSampleParameters]]? = nil) {
        self.segments = segments; self.evaluationCount = evaluationCount; self.warnings = warnings; self.parameters = parameters
    }
    public func validateParameters() throws {
        try validateParameterSegments(parameters, lengths: segments.map(\.count), kinds: [.curve])
    }
    private enum CodingKeys: String, CodingKey { case segments, evaluationCount, warnings, parameters }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        segments = try values.decode([[Point3D]].self, forKey: .segments)
        evaluationCount = try values.decode(Int.self, forKey: .evaluationCount)
        warnings = try values.decodeIfPresent([String].self, forKey: .warnings) ?? []
        parameters = try values.decodeIfPresent([[PlotSampleParameters]].self, forKey: .parameters)
        try validateParameters()
    }
    public func encode(to encoder: Encoder) throws {
        try validateParameters()
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(segments, forKey: .segments); try values.encode(evaluationCount, forKey: .evaluationCount)
        try values.encode(warnings, forKey: .warnings); try values.encodeIfPresent(parameters, forKey: .parameters)
    }
}
public struct SpatialRegion: Codable, Sendable {
    public let interiorSamples: [Point3D]
    public let cellSize: Point3D
    public let estimatedVolume: Double
    public let boundary: Mesh3D
    public let evaluationCount: Int
    public let warnings: [String]
    public init(interiorSamples: [Point3D], cellSize: Point3D, estimatedVolume: Double, boundary: Mesh3D, evaluationCount: Int = 0, warnings: [String] = []) {
        self.interiorSamples = interiorSamples; self.cellSize = cellSize; self.estimatedVolume = estimatedVolume; self.boundary = boundary
        self.evaluationCount = evaluationCount; self.warnings = warnings
    }
    private enum CodingKeys: String, CodingKey { case interiorSamples, cellSize, estimatedVolume, boundary, evaluationCount, warnings }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        interiorSamples = try values.decode([Point3D].self, forKey: .interiorSamples)
        cellSize = try values.decode(Point3D.self, forKey: .cellSize)
        estimatedVolume = try values.decode(Double.self, forKey: .estimatedVolume)
        boundary = try values.decode(Mesh3D.self, forKey: .boundary)
        evaluationCount = try values.decodeIfPresent(Int.self, forKey: .evaluationCount) ?? boundary.evaluationCount
        warnings = try values.decodeIfPresent([String].self, forKey: .warnings) ?? []
    }
}
public enum Axis3D: String, Codable, Sendable { case x, y, z }
public struct TangentPlane: Codable, Sendable {
    public let point: Point3D
    public let normal: Point3D
    public let basisU: Point3D
    public let basisV: Point3D
    /// Plane is normal.x*x + normal.y*y + normal.z*z = offset.
    public var offset: Double { normal.dot(point) }
}

public enum MeshSampler3D {
    public static func explicit(xRange: ClosedRange<Double>, yRange: ClosedRange<Double>, resolution: Int = 48, maximumEvaluations: Int = 4_000_000, function: (Double, Double) throws -> Double) throws -> Mesh3D {
        var result = try parametric(uRange: xRange, vRange: yRange, resolution: resolution, maximumEvaluations: maximumEvaluations) { x, y in
            Point3D(x: x, y: y, z: try function(x, y))
        }
        // u/v are implementation-local loop names here, not user parameters.
        result.parameters = nil
        return result
    }
    public static func parametric(uRange: ClosedRange<Double>, vRange: ClosedRange<Double>, resolution: Int = 48, maximumEvaluations: Int = 4_000_000, function: (Double, Double) throws -> Point3D) throws -> Mesh3D {
        try validateRange(uRange); try validateRange(vRange); try validateResolution(resolution, maximum: 512)
        try validatePlotGridAxis(uRange.lowerBound, uRange.upperBound, resolution: resolution)
        try validatePlotGridAxis(vRange.lowerBound, vRange.upperBound, resolution: resolution)
        let budget = try PlotEvaluationBudget(maximumEvaluations)
        struct Parameter: Hashable { let u: Double; let v: Double }
        struct Edge: Hashable {
            let first: Parameter; let second: Parameter
            init(_ a: Parameter, _ b: Parameter) {
                if a.u < b.u || (a.u == b.u && a.v <= b.v) { first = a; second = b }
                else { first = b; second = a }
            }
        }
        struct Sample { let point: Point3D? }
        var samples: [Parameter: Sample] = [:], edgeChecks: [Edge: Bool] = [:]
        var undefined = 0, rejected = 0
        func parameter(_ i: Int, _ j: Int) -> Parameter {
            Parameter(u: plotCoordinate(uRange.lowerBound, uRange.upperBound, Double(i) / Double(resolution)),
                      v: plotCoordinate(vRange.lowerBound, vRange.upperBound, Double(j) / Double(resolution)))
        }
        func evaluate(_ p: Parameter) throws -> Point3D? {
            if let cached = samples[p] { return cached.point }
            let value = try budget.evaluate { try function(p.u, p.v) }
            let point = value.flatMap { $0.isFinite ? $0 : nil }
            if point == nil { undefined += 1 }
            samples[p] = Sample(point: point)
            return point
        }
        func continuousEdge(_ a: Parameter, _ b: Parameter, _ p: Point3D, _ q: Point3D, _ depth: Int = 0) throws -> Bool {
            let key = Edge(a, b)
            if let valid = edgeChecks[key] { return valid }
            let middle = Parameter(u: a.u / 2 + b.u / 2, v: a.v / 2 + b.v / 2)
            guard middle != a, middle != b, let point = try evaluate(middle) else { edgeChecks[key] = false; return false }
            let quarter = Parameter(u: a.u / 2 + middle.u / 2, v: a.v / 2 + middle.v / 2)
            let threeQuarter = Parameter(u: middle.u / 2 + b.u / 2, v: middle.v / 2 + b.v / 2)
            guard let firstProbe = try evaluate(quarter), let lastProbe = try evaluate(threeQuarter) else { edgeChecks[key] = false; return false }
            if plotChordResolved(p, point, q), plotChordResolved(p, firstProbe, point), plotChordResolved(point, lastProbe, q) { edgeChecks[key] = true; return true }
            guard depth < 14 else { edgeChecks[key] = false; return false }
            let left = try continuousEdge(a, middle, p, point, depth + 1)
            let right = left ? try continuousEdge(middle, b, point, q, depth + 1) : false
            edgeChecks[key] = left && right
            return left && right
        }
        func validInterior(_ parameters: [Parameter], _ points: [Point3D]) throws -> Bool {
            let center = Parameter(u: parameters[0].u / 3 + parameters[1].u / 3 + parameters[2].u / 3,
                                   v: parameters[0].v / 3 + parameters[1].v / 3 + parameters[2].v / 3)
            guard let actual = try evaluate(center) else { return false }
            let scale = (points + [actual]).reduce(0.0) { max($0, abs($1.x), abs($1.y), abs($1.z)) }
            if scale == 0 { return true }
            func scaled(_ p: Point3D) -> Point3D { Point3D(x: p.x / scale, y: p.y / scale, z: p.z / scale) }
            let a = scaled(points[0]), b = scaled(points[1]), c = scaled(points[2])
            let predicted = a * (1.0 / 3) + b * (1.0 / 3) + c * (1.0 / 3)
            let span = max((a - b).length, (b - c).length, (c - a).length)
            if (scaled(actual) - predicted).length <= 0.05 * span + 64 * Double.ulpOfOne { return true }
            // An interior pole can be missed by the three boundary edges.
            // Validate paths from each vertex to this sampled interior point.
            for index in 0..<3 {
                if try !continuousEdge(parameters[index], center, points[index], actual) { return false }
            }
            return true
        }
        var indices = Array(repeating: Array(repeating: -1, count: resolution + 1), count: resolution + 1)
        var vertices: [Point3D] = [], triangles: [Triangle3D] = [], provenance: [PlotSampleParameters] = []
        for j in 0...resolution { for i in 0...resolution {
            let input = parameter(i, j)
            if let point = try evaluate(input) {
                indices[j][i] = vertices.count; vertices.append(point)
                provenance.append(.surface(u: input.u, v: input.v))
            }
        } }
        guard !vertices.isEmpty else { throw PlotError.noFiniteSamples }
        func appendTriangle(_ ids: [Int], _ parameters: [Parameter]) throws {
            guard ids.allSatisfy({ $0 >= 0 }) else { rejected += 1; return }
            let points = ids.map { vertices[$0] }
            guard plotTriangleNormal(points[0], points[1], points[2]).length > 0 else { rejected += 1; return }
            for index in 0..<3 {
                let next = (index + 1) % 3
                if try !continuousEdge(parameters[index], parameters[next], points[index], points[next]) { rejected += 1; return }
            }
            guard try validInterior(parameters, points) else { rejected += 1; return }
            triangles.append(Triangle3D(a: ids[0], b: ids[1], c: ids[2]))
        }
        for j in 0..<resolution { for i in 0..<resolution {
            try Task.checkCancellation()
            let a = indices[j][i], b = indices[j][i + 1], c = indices[j + 1][i + 1], d = indices[j + 1][i]
            try appendTriangle([a, b, c], [parameter(i, j), parameter(i + 1, j), parameter(i + 1, j + 1)])
            try appendTriangle([a, c, d], [parameter(i, j), parameter(i + 1, j + 1), parameter(i, j + 1)])
        } }
        var warnings = ["Uniform parameter faces with adaptive edge and interior continuity probes; finite sampling cannot certify an entire face or detect every narrower hole."]
        if rejected > 0 { warnings.append("Omitted \(rejected) faces at detected domain gaps, unresolved jumps/curvature or degenerate vertices; the omitted cells are not asserted to be empty.") }
        if undefined > 0 { warnings.append("Excluded \(undefined) undefined/non-finite parameter samples.") }
        return Mesh3D(vertices: vertices, normals: try vertexNormals(vertices: vertices, triangles: triangles), triangles: triangles,
                      evaluationCount: budget.count, warnings: warnings, parameters: provenance)
    }

    public static func curve(range: ClosedRange<Double>, samples: Int = 512, maximumEvaluations: Int = 1_000_000, function: (Double) throws -> Point3D) throws -> Curve3D {
        let result = try sampleParameterCurve(range: range, samples: samples, maximumEvaluations: maximumEvaluations) { t in
            ParameterCurveVertex(point: try function(t), parameters: .curve(t: t))
        }
        return Curve3D(segments: result.segments, evaluationCount: result.evaluations, warnings: result.warnings, parameters: result.parameters)
    }

    /// Twelve center-to-face tetrahedra per cube share consistent face
    /// diagonals. Center samples can reveal small closed components whose
    /// signs agree at all eight original cube vertices.
    public static func implicit(bounds: PlotBounds3D, resolution: Int = 24, maximumEvaluations: Int = 8_000_000, function: (Double, Double, Double) throws -> Double) throws -> Mesh3D {
        try bounds.validate(); try validateResolution(resolution, maximum: 96)
        let budget = try PlotEvaluationBudget(maximumEvaluations)
        return try implicitMesh(bounds: bounds, resolution: resolution, budget: budget, function: function)
    }

    private static func implicitMesh(bounds: PlotBounds3D, resolution: Int, budget: PlotEvaluationBudget,
                                     function: (Double, Double, Double) throws -> Double) throws -> Mesh3D {
        try validatePlotGridAxis(bounds.xMin, bounds.xMax, resolution: resolution)
        try validatePlotGridAxis(bounds.yMin, bounds.yMax, resolution: resolution)
        try validatePlotGridAxis(bounds.zMin, bounds.zMax, resolution: resolution)
        let startCount = budget.count, side = resolution + 1
        let gridCount = side * side * side
        let dx = (bounds.xMax - bounds.xMin) / Double(resolution), dy = (bounds.yMax - bounds.yMin) / Double(resolution), dz = (bounds.zMax - bounds.zMin) / Double(resolution)
        func index(_ i: Int, _ j: Int, _ k: Int) -> Int { (k * side + j) * side + i }
        func point(_ i: Int, _ j: Int, _ k: Int) -> Point3D {
            Point3D(x: plotCoordinate(bounds.xMin, bounds.xMax, Double(i) / Double(resolution)),
                    y: plotCoordinate(bounds.yMin, bounds.yMax, Double(j) / Double(resolution)),
                    z: plotCoordinate(bounds.zMin, bounds.zMax, Double(k) / Double(resolution)))
        }
        func evaluate(_ p: Point3D) throws -> Double? {
            guard let value = try budget.evaluate({ try function(p.x, p.y, p.z) }), value.isFinite else { return nil }
            return value
        }
        var field = Array(repeating: Double.nan, count: gridCount), finiteCount = 0
        for k in 0...resolution { for j in 0...resolution { for i in 0...resolution {
            if let value = try evaluate(point(i, j, k)) { field[index(i, j, k)] = value; finiteCount += 1 }
        } } }
        guard finiteCount > 0 else { throw PlotError.noFiniteSamples }
        let tetrahedra = [[8,0,1,2], [8,0,2,3], [8,4,5,6], [8,4,6,7],
                          [8,0,1,5], [8,0,5,4], [8,3,2,6], [8,3,6,7],
                          [8,0,3,7], [8,0,7,4], [8,1,2,6], [8,1,6,5]]
        let edges = [(0,1), (0,2), (0,3), (1,2), (1,3), (2,3)]
        var vertices: [Point3D] = [], normals: [Point3D] = [], triangles: [Triangle3D] = []
        var rejectedRoots = 0, undefinedCells = 0, undefinedFaces = 0, zeroTetrahedra = 0, allCentersZero = true
        let step = min(dx, min(dy, dz)) * 1e-3, coordinateScale = max(dx, dy, dz)
        struct EdgeKey: Hashable { let first: Int; let second: Int }
        struct EdgeSample { let point: Point3D? }
        struct VertexKey: Hashable {
            let x: Double; let y: Double; let z: Double
            init(_ p: Point3D) { x = p.x; y = p.y; z = p.z }
        }
        struct FaceKey: Hashable { let a: VertexKey; let b: VertexKey; let c: VertexKey }
        var crossings: [EdgeKey: EdgeSample] = [:]
        var emittedFaces: Set<FaceKey> = []
        func edgeRoot(_ p: Point3D, _ q: Point3D, _ fp: Double, _ fq: Double, _ firstID: Int, _ secondID: Int) throws -> Point3D? {
            let key = EdgeKey(first: min(firstID, secondID), second: max(firstID, secondID))
            if let cached = crossings[key] { return cached.point }
            let fraction = try resolvedPlotEdgeRoot(fp, fq) { fraction in
                try evaluate(p * (1 - fraction) + q * fraction)
            }
            let result = fraction.map { p * (1 - $0) + q * $0 }
            if result == nil { rejectedRoots += 1 }
            crossings[key] = EdgeSample(point: result)
            return result
        }
        func validFace(_ a: Point3D, _ b: Point3D, _ c: Point3D) throws -> Bool {
            let centroid = a * (1.0 / 3) + b * (1.0 / 3) + c * (1.0 / 3)
            guard try evaluate(centroid) != nil else { return false }
            for pair in [(a,b), (b,c), (c,a)] {
                for fraction in [0.25, 0.5, 0.75] {
                    if try evaluate(pair.0 * (1 - fraction) + pair.1 * fraction) == nil { return false }
                }
            }
            return true
        }
        for k in 0..<resolution { for j in 0..<resolution { for i in 0..<resolution {
            if i % 16 == 0 { try Task.checkCancellation() }
            let coords = [(i,j,k),(i+1,j,k),(i+1,j+1,k),(i,j+1,k),(i,j,k+1),(i+1,j,k+1),(i+1,j+1,k+1),(i,j+1,k+1)]
            var cubePoints = coords.map { point($0.0, $0.1, $0.2) }
            var cubeValues = coords.map { field[index($0.0, $0.1, $0.2)] }
            var cubeIDs = coords.map { index($0.0, $0.1, $0.2) }
            let center = cubePoints[0] * 0.5 + cubePoints[6] * 0.5
            let centerValue = try evaluate(center)
            if centerValue != 0 { allCentersZero = false }
            guard cubeValues.allSatisfy(\.isFinite), let centerValue else { undefinedCells += 1; continue }
            cubePoints.append(center); cubeValues.append(centerValue)
            cubeIDs.append(gridCount + (k * resolution + j) * resolution + i)
            for tetrahedron in tetrahedra {
                if tetrahedron.allSatisfy({ cubeValues[$0] == 0 }) { zeroTetrahedra += 1; continue }
                var polygon: [Point3D] = []
                func include(_ p: Point3D) {
                    if !polygon.contains(where: { $0 == p || ($0 - p).length < min(dx, min(dy, dz)) * 1e-10 }) { polygon.append(p) }
                }
                for edge in edges {
                    let a = tetrahedron[edge.0], b = tetrahedron[edge.1], fa = cubeValues[a], fb = cubeValues[b]
                    // A sampled tangential zero is independent of whether the
                    // surrounding field is positive or negative (x² / -x²).
                    if fa == 0 { include(cubePoints[a]) }
                    if fb == 0 { include(cubePoints[b]) }
                    if fa != 0, fb != 0, (fa < 0) != (fb < 0),
                       let root = try edgeRoot(cubePoints[a], cubePoints[b], fa, fb, cubeIDs[a], cubeIDs[b]) { include(root) }
                }
                guard polygon.count >= 3 else { continue }
                let inverseCount = 1 / Double(polygon.count)
                let center = polygon.reduce(Point3D(x: 0, y: 0, z: 0)) { $0 + $1 * inverseCount }
                var normal = Point3D(x: 0, y: 0, z: 0)
                for second in 1..<(polygon.count - 1) {
                    normal = plotTriangleNormal(polygon[0], polygon[second], polygon[second + 1])
                    if normal.length > 0 { break }
                }
                if normal.length == 0 { continue }
                let higher = try evaluate(center + normal * step), lower = try evaluate(center - normal * step)
                if let higher, let lower, higher < lower { normal = normal * -1 }
                let u = (polygon[0] - center).normalized(), v = normal.cross(u)
                func angle(_ p: Point3D) -> Double {
                    let difference = p - center
                    let scaled = Point3D(x: difference.x / coordinateScale, y: difference.y / coordinateScale, z: difference.z / coordinateScale)
                    return atan2(scaled.dot(v), scaled.dot(u))
                }
                polygon.sort { angle($0) < angle($1) }
                for t in 1..<(polygon.count - 1) {
                    let a = polygon[0], b = polygon[t], c = polygon[t + 1]
                    guard plotTriangleNormal(a, b, c).length > 0 else { continue }
                    guard try validFace(a, b, c) else { undefinedFaces += 1; continue }
                    let ordered = [a, b, c].sorted { first, second in
                        if first.x != second.x { return first.x < second.x }
                        if first.y != second.y { return first.y < second.y }
                        return first.z < second.z
                    }
                    let key = FaceKey(a: VertexKey(ordered[0]), b: VertexKey(ordered[1]), c: VertexKey(ordered[2]))
                    guard emittedFaces.insert(key).inserted else { continue }
                    let first = vertices.count
                    vertices.append(contentsOf: [a, b, c]); normals.append(contentsOf: [normal, normal, normal])
                    triangles.append(Triangle3D(a: first, b: first + 1, c: first + 2))
                }
            }
        } } }
        var warnings = ["Center-refined marching tetrahedra approximates finite samples of a scalar field; unresolved subcell components and singularities may remain. A triangle is not a proof that every point of its interior belongs to a continuous surface."]
        if rejectedRoots > 0 { warnings.append("Rejected \(rejectedRoots) sign-changing edges that did not demonstrate convergence toward zero; poles and nonzero steps are not returned as level surfaces.") }
        if undefinedCells > 0 || undefinedFaces > 0 { warnings.append("Omitted \(undefinedCells) cells and \(undefinedFaces) faces with detected undefined samples. Their missing area remains unresolved.") }
        if field.allSatisfy({ $0 == 0 }), allCentersZero {
            warnings.append("All grid and center samples are zero. An identically zero field has the whole volume as its solution, not a unique two-dimensional surface; finite samples alone do not prove that it is identically zero.")
        } else if zeroTetrahedra > 0 { warnings.append("\(zeroTetrahedra) all-zero sampled tetrahedra do not identify unique surface faces and were not drawn as a fictitious grid.") }
        if triangles.isEmpty { warnings.append("No surface was resolved by these finite samples. This is not a proof that the equation has no solutions or isolated zeros.") }
        return Mesh3D(vertices: vertices, normals: normals, triangles: triangles, evaluationCount: budget.count - startCount, warnings: warnings)
    }

    /// The supplied residual is negative inside. Strict relations omit
    /// centers on the boundary while retaining the same zero-level mesh.
    public static func inequality(bounds: PlotBounds3D, resolution: Int = 24, maximumEvaluations: Int = 8_000_000,
                                  strict: Bool = false, function: (Double, Double, Double) throws -> Double) throws -> SpatialRegion {
        try bounds.validate(); try validateResolution(resolution, maximum: 96)
        try validatePlotGridAxis(bounds.xMin, bounds.xMax, resolution: resolution)
        try validatePlotGridAxis(bounds.yMin, bounds.yMax, resolution: resolution)
        try validatePlotGridAxis(bounds.zMin, bounds.zMax, resolution: resolution)
        let budget = try PlotEvaluationBudget(maximumEvaluations)
        let cell = Point3D(x: (bounds.xMax - bounds.xMin) / Double(resolution), y: (bounds.yMax - bounds.yMin) / Double(resolution), z: (bounds.zMax - bounds.zMin) / Double(resolution))
        var interior: [Point3D] = []
        for k in 0..<resolution { for j in 0..<resolution { for i in 0..<resolution {
            let p = Point3D(x: bounds.xMin + (Double(i) + 0.5) * cell.x, y: bounds.yMin + (Double(j) + 0.5) * cell.y, z: bounds.zMin + (Double(k) + 0.5) * cell.z)
            if let value = try budget.evaluate({ try function(p.x, p.y, p.z) }), value.isFinite,
               strict ? value < 0 : value <= 0 { interior.append(p) }
        } } }
        let boundary = try implicitMesh(bounds: bounds, resolution: resolution, budget: budget, function: function)
        let factors = [Double(interior.count), cell.x, cell.y, cell.z]
        let volume: Double
        if interior.isEmpty { volume = 0 }
        else {
            let exponent = factors.reduce(0) { $0 + $1.exponent }
            let significand = factors.reduce(1.0) { $0 * $1.significand }
            volume = Double(sign: .plus, exponent: exponent, significand: significand)
            guard volume.isFinite else { throw PlotError.invalidArgument("The sampled region volume exceeds the finite numeric range.") }
        }
        var warnings = ["Interior samples classify cell centers only; the estimated volume is a finite-grid approximation, not a certified volume or a claim that every point in each cell is inside the domain."]
        if !interior.isEmpty, volume == 0 { warnings.append("The positive volume estimate underflows the binary64 range.") }
        return SpatialRegion(interiorSamples: interior, cellSize: cell, estimatedVolume: volume, boundary: boundary,
                             evaluationCount: budget.count, warnings: warnings + boundary.warnings)
    }

    public static func revolution(xRange: ClosedRange<Double>, angleRange: ClosedRange<Double> = 0...(2 * Double.pi), resolution: Int = 64, maximumEvaluations: Int = 4_000_000, radius: (Double) throws -> Double) throws -> Mesh3D {
        var result = try parametric(uRange: xRange, vRange: angleRange, resolution: resolution, maximumEvaluations: maximumEvaluations) { x, angle in
            let r = try radius(x)
            return Point3D(x: x, y: r * cos(angle), z: r * sin(angle))
        }
        // A radius(x) callback has no named u/v variables. Do not expose the
        // reusable mesher's local parameters as a user parameterization.
        result.parameters = nil
        return result
    }

    public static func crossSection(axis: Axis3D, value: Double, bounds: PlotBounds2D, resolution: Int = 128, maximumEvaluations: Int = 4_000_000, function: (Double, Double, Double) throws -> Double) throws -> Curve2D {
        guard value.isFinite else { throw PlotError.invalidArgument("The cross-section coordinate must be finite.") }
        return try PlotSampler2D.implicit(bounds: bounds, resolution: resolution, maximumEvaluations: maximumEvaluations) { u, v in
            switch axis {
            case .x: try function(value, u, v)
            case .y: try function(u, value, v)
            case .z: try function(u, v, value)
            }
        }
    }

    /// A plane from a supplied nonzero gradient. The caller establishes the
    /// source's domain, level-set membership and differentiability.
    public static func tangentPlane(at point: Point3D, gradient: Point3D) throws -> TangentPlane {
        try Task.checkCancellation()
        guard point.isFinite, gradient.isFinite, max(abs(gradient.x), abs(gradient.y), abs(gradient.z)) > 0 else {
            throw PlotError.invalidArgument("A finite point and a finite nonzero gradient are required to construct a tangent plane.")
        }
        let normal = gradient.normalized()
        let reference = abs(normal.x) < 0.8 ? Point3D(x: 1, y: 0, z: 0) : Point3D(x: 0, y: 1, z: 0)
        let u = normal.cross(reference).normalized(), v = normal.cross(u).normalized()
        return TangentPlane(point: point, normal: normal, basisU: u, basisV: v)
    }

    /// Central-difference estimate for the level set through `point`, not a
    /// proof that the callback is differentiable or that its level equals zero.
    /// Use the gradient overload when an independently verified derivative is available.
    public static func tangentPlane(at point: Point3D, step: Double = 1e-5, function: (Double, Double, Double) throws -> Double) throws -> TangentPlane {
        try Task.checkCancellation()
        guard point.isFinite, step > 0, step.isFinite else { throw PlotError.invalidArgument("Tangent-plane point and finite-difference step must be valid.") }
        func evaluate(_ p: Point3D) throws -> Double {
            try Task.checkCancellation()
            let value = try function(p.x, p.y, p.z)
            try Task.checkCancellation()
            guard value.isFinite else { throw PlotError.invalidArgument("The tangent callback is undefined or outside its finite numeric range at a required sample.") }
            return value
        }
        _ = try evaluate(point)
        // Retain a binary exponent separately so even the difference of two
        // large opposite-signed finite samples, or a subnormal sample spacing,
        // does not overflow/underflow before the direction is normalized.
        func difference(_ upper: Double, _ lower: Double) -> (sign: FloatingPointSign, significand: Double, exponent: Int)? {
            let raw = upper - lower
            if raw == 0 { return nil }
            if raw.isFinite { return (raw.sign, abs(raw.significand), raw.exponent) }
            let half = upper * 0.5 - lower * 0.5
            return (half.sign, abs(half.significand), half.exponent + 1)
        }
        var slopes: [(sign: FloatingPointSign, significand: Double, exponent: Int)?] = []
        for axis in 0..<3 {
            let coordinate = [point.x, point.y, point.z][axis]
            let delta = step * max(1, abs(coordinate))
            let upper = coordinate + delta, lower = coordinate - delta
            guard delta.isFinite, upper.isFinite, lower.isFinite, upper > coordinate, lower < coordinate,
                  let span = difference(upper, lower) else {
                throw PlotError.invalidArgument("The finite-difference step does not produce distinct finite sample coordinates.")
            }
            var p = point, q = point
            switch axis {
            case 0: p.x = upper; q.x = lower
            case 1: p.y = upper; q.y = lower
            default: p.z = upper; q.z = lower
            }
            let a = try evaluate(p), b = try evaluate(q)
            if let change = difference(a, b) {
                slopes.append((change.sign, change.significand / span.significand, change.exponent - span.exponent))
            } else { slopes.append(nil) }
        }
        guard let largestExponent = slopes.compactMap({ $0?.exponent }).max() else {
            throw PlotError.invalidArgument("Finite samples did not resolve a nonzero gradient. This does not establish a unique tangent plane or distinguish a singularity from insufficient callback precision.")
        }
        let components = slopes.map { slope -> Double in
            guard let slope else { return 0 }
            return Double(sign: slope.sign, exponent: slope.exponent - largestExponent, significand: slope.significand)
        }
        return try tangentPlane(at: point, gradient: Point3D(x: components[0], y: components[1], z: components[2]))
    }

    private static func vertexNormals(vertices: [Point3D], triangles: [Triangle3D]) throws -> [Point3D] {
        var result = Array(repeating: Point3D(x: 0, y: 0, z: 0), count: vertices.count)
        for (index, triangle) in triangles.enumerated() {
            if index % 256 == 0 { try Task.checkCancellation() }
            let normal = plotTriangleNormal(vertices[triangle.a], vertices[triangle.b], vertices[triangle.c])
            result[triangle.a] = result[triangle.a] + normal; result[triangle.b] = result[triangle.b] + normal; result[triangle.c] = result[triangle.c] + normal
        }
        return try result.enumerated().map { index, normal in
            if index % 1024 == 0 { try Task.checkCancellation() }
            return normal.normalized()
        }
    }
}
