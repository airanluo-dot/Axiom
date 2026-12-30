import Foundation

public struct Point3D: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double
    public init(x: Double, y: Double, z: Double) { self.x = x; self.y = y; self.z = z }
    public var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }
    public var length: Double { hypot(hypot(x, y), z) }
    public func normalized() -> Point3D { let n = length; return n > 0 && n.isFinite ? self * (1 / n) : Point3D(x: 0, y: 0, z: 0) }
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
    public init(vertices: [Point3D], normals: [Point3D], triangles: [Triangle3D], evaluationCount: Int = 0, warnings: [String] = []) {
        self.vertices = vertices; self.normals = normals; self.triangles = triangles; self.evaluationCount = evaluationCount; self.warnings = warnings
    }
}
public struct Curve3D: Codable, Sendable {
    public let segments: [[Point3D]]
    public let evaluationCount: Int
}
public struct SpatialRegion: Codable, Sendable {
    public let interiorSamples: [Point3D]
    public let cellSize: Point3D
    public let estimatedVolume: Double
    public let boundary: Mesh3D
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
    public static func explicit(xRange: ClosedRange<Double>, yRange: ClosedRange<Double>, resolution: Int = 48, function: (Double, Double) throws -> Double) throws -> Mesh3D {
        try parametric(uRange: xRange, vRange: yRange, resolution: resolution) { x, y in
            Point3D(x: x, y: y, z: try function(x, y))
        }
    }
    public static func parametric(uRange: ClosedRange<Double>, vRange: ClosedRange<Double>, resolution: Int = 48, function: (Double, Double) throws -> Point3D) throws -> Mesh3D {
        try validateRange(uRange); try validateRange(vRange); try validateResolution(resolution, maximum: 512)
        var indices = Array(repeating: Array(repeating: -1, count: resolution + 1), count: resolution + 1)
        var vertices: [Point3D] = [], triangles: [Triangle3D] = []
        for j in 0...resolution {
            let v = vRange.lowerBound + (vRange.upperBound - vRange.lowerBound) * Double(j) / Double(resolution)
            for i in 0...resolution {
                let u = uRange.lowerBound + (uRange.upperBound - uRange.lowerBound) * Double(i) / Double(resolution)
                if let point = try evaluatedPlotSample({ try function(u, v) }), point.isFinite {
                    indices[j][i] = vertices.count; vertices.append(point)
                }
            }
        }
        guard !vertices.isEmpty else { throw PlotError.noFiniteSamples }
        for j in 0..<resolution { for i in 0..<resolution {
            if i % 128 == 0 { try Task.checkCancellation() }
            let a = indices[j][i], b = indices[j][i + 1], c = indices[j + 1][i + 1], d = indices[j + 1][i]
            if a >= 0 && b >= 0 && c >= 0 { triangles.append(Triangle3D(a: a, b: b, c: c)) }
            if a >= 0 && c >= 0 && d >= 0 { triangles.append(Triangle3D(a: a, b: c, c: d)) }
        } }
        return Mesh3D(vertices: vertices, normals: try vertexNormals(vertices: vertices, triangles: triangles), triangles: triangles, evaluationCount: (resolution + 1) * (resolution + 1), warnings: ["Uniform parameter mesh; finite sampling does not prove continuity."])
    }

    public static func curve(range: ClosedRange<Double>, samples: Int = 512, function: (Double) throws -> Point3D) throws -> Curve3D {
        try validateRange(range); try validateSamples(samples)
        var segments: [[Point3D]] = [], current: [Point3D] = []
        for i in 0...samples {
            let t = range.lowerBound + (range.upperBound - range.lowerBound) * Double(i) / Double(samples)
            if let point = try evaluatedPlotSample({ try function(t) }), point.isFinite { current.append(point) }
            else if !current.isEmpty { segments.append(current); current = [] }
        }
        if !current.isEmpty { segments.append(current) }
        guard !segments.isEmpty else { throw PlotError.noFiniteSamples }
        return Curve3D(segments: segments, evaluationCount: samples + 1)
    }

    /// Six tetrahedra per cube share consistent face diagonals. Vertices are duplicated per face.
    public static func implicit(bounds: PlotBounds3D, resolution: Int = 24, function: (Double, Double, Double) throws -> Double) throws -> Mesh3D {
        try bounds.validate(); try validateResolution(resolution, maximum: 96)
        let side = resolution + 1
        let dx = (bounds.xMax - bounds.xMin) / Double(resolution), dy = (bounds.yMax - bounds.yMin) / Double(resolution), dz = (bounds.zMax - bounds.zMin) / Double(resolution)
        func index(_ i: Int, _ j: Int, _ k: Int) -> Int { (k * side + j) * side + i }
        func point(_ i: Int, _ j: Int, _ k: Int) -> Point3D { Point3D(x: bounds.xMin + Double(i) * dx, y: bounds.yMin + Double(j) * dy, z: bounds.zMin + Double(k) * dz) }
        var field = Array(repeating: Double.nan, count: side * side * side), finiteCount = 0
        for k in 0...resolution { for j in 0...resolution { for i in 0...resolution {
            let p = point(i, j, k), f = try evaluatedPlotSample { try function(p.x, p.y, p.z) } ?? .nan
            if f.isFinite { field[index(i, j, k)] = f; finiteCount += 1 }
        } } }
        guard finiteCount > 0 else { throw PlotError.noFiniteSamples }
        let tetrahedra = [[0, 5, 1, 6], [0, 1, 2, 6], [0, 2, 3, 6], [0, 3, 7, 6], [0, 7, 4, 6], [0, 4, 5, 6]]
        let edges = [(0, 1), (0, 2), (0, 3), (1, 2), (1, 3), (2, 3)]
        var vertices: [Point3D] = [], normals: [Point3D] = [], triangles: [Triangle3D] = [], evaluations = side * side * side
        let step = min(dx, min(dy, dz)) * 1e-3
        struct EdgeKey: Hashable { let first: Int; let second: Int }
        struct EdgeSample { let point: Point3D? }
        var crossings: [EdgeKey: EdgeSample] = [:]
        func edgeRoot(_ p: Point3D, _ q: Point3D, _ fp: Double, _ fq: Double, _ firstID: Int, _ secondID: Int) throws -> Point3D? {
            let key = EdgeKey(first: min(firstID, secondID), second: max(firstID, secondID))
            if let cached = crossings[key] { return cached.point }
            if fp == 0 { crossings[key] = EdgeSample(point: p); return p }
            if fq == 0 { crossings[key] = EdgeSample(point: q); return q }
            var left = p, right = q, fl = fp
            let scale = max(abs(fp), abs(fq))
            var best = abs(fp) < abs(fq) ? p : q, residual = min(abs(fp), abs(fq))
            for _ in 0..<18 {
                let middle = left * 0.5 + right * 0.5
                let value = try evaluatedPlotSample { try function(middle.x, middle.y, middle.z) } ?? .nan; evaluations += 1
                if !value.isFinite { crossings[key] = EdgeSample(point: nil); return nil }
                if abs(value) < residual { best = middle; residual = abs(value) }
                if value == 0 { crossings[key] = EdgeSample(point: middle); return middle }
                if (value < 0) == (fl < 0) { left = middle; fl = value } else { right = middle }
            }
            let point = residual <= scale * 1e-4 ? best : nil
            crossings[key] = EdgeSample(point: point); return point
        }
        for k in 0..<resolution { for j in 0..<resolution { for i in 0..<resolution {
            if i % 32 == 0 { try Task.checkCancellation() }
            let coords = [(i,j,k),(i+1,j,k),(i+1,j+1,k),(i,j+1,k),(i,j,k+1),(i+1,j,k+1),(i+1,j+1,k+1),(i,j+1,k+1)]
            let cubePoints = coords.map { point($0.0, $0.1, $0.2) }, cubeValues = coords.map { field[index($0.0, $0.1, $0.2)] }
            let cubeIDs = coords.map { index($0.0, $0.1, $0.2) }
            guard cubeValues.allSatisfy(\.isFinite) else { continue }
            for tetrahedron in tetrahedra {
                var polygon: [Point3D] = []
                for edge in edges {
                    let a = tetrahedron[edge.0], b = tetrahedron[edge.1], fa = cubeValues[a], fb = cubeValues[b]
                    if (fa <= 0) != (fb <= 0), let p = try edgeRoot(cubePoints[a], cubePoints[b], fa, fb, cubeIDs[a], cubeIDs[b]) {
                        if !polygon.contains(where: { ($0 - p).length < min(dx, min(dy, dz)) * 1e-10 }) { polygon.append(p) }
                    }
                }
                guard polygon.count >= 3 else { continue }
                let center = polygon.reduce(Point3D(x: 0, y: 0, z: 0), +) * (1 / Double(polygon.count))
                var normal = (polygon[1] - polygon[0]).cross(polygon[2] - polygon[0]).normalized()
                if normal.length == 0 { continue }
                let plus = center + normal * step, minus = center - normal * step
                let higher = try evaluatedPlotSample { try function(plus.x, plus.y, plus.z) } ?? .nan
                let lower = try evaluatedPlotSample { try function(minus.x, minus.y, minus.z) } ?? .nan
                evaluations += 2
                if higher.isFinite && lower.isFinite && higher < lower { normal = normal * -1 }
                let u = (polygon[0] - center).normalized(), v = normal.cross(u)
                polygon.sort { atan2(($0 - center).dot(v), ($0 - center).dot(u)) < atan2(($1 - center).dot(v), ($1 - center).dot(u)) }
                let first = vertices.count
                vertices.append(contentsOf: polygon); normals.append(contentsOf: Array(repeating: normal, count: polygon.count))
                for t in 1..<(polygon.count - 1) { triangles.append(Triangle3D(a: first, b: first + t, c: first + t + 1)) }
            }
        } } }
        var warnings = ["Marching tetrahedra approximates sampled continuous scalar fields; grid-scale features may be unresolved."]
        if field.allSatisfy({ $0 == 0 }) { warnings.append("The field is zero throughout the sampled volume; its solution is not a unique two-dimensional surface.") }
        return Mesh3D(vertices: vertices, normals: normals, triangles: triangles, evaluationCount: evaluations, warnings: warnings)
    }

    public static func inequality(bounds: PlotBounds3D, resolution: Int = 24, function: (Double, Double, Double) throws -> Double) throws -> SpatialRegion {
        try bounds.validate(); try validateResolution(resolution, maximum: 96)
        let cell = Point3D(x: (bounds.xMax - bounds.xMin) / Double(resolution), y: (bounds.yMax - bounds.yMin) / Double(resolution), z: (bounds.zMax - bounds.zMin) / Double(resolution))
        var interior: [Point3D] = []
        for k in 0..<resolution { for j in 0..<resolution { for i in 0..<resolution {
            let p = Point3D(x: bounds.xMin + (Double(i) + 0.5) * cell.x, y: bounds.yMin + (Double(j) + 0.5) * cell.y, z: bounds.zMin + (Double(k) + 0.5) * cell.z)
            if let value = try evaluatedPlotSample({ try function(p.x, p.y, p.z) }), value.isFinite, value <= 0 { interior.append(p) }
        } } }
        return SpatialRegion(interiorSamples: interior, cellSize: cell, estimatedVolume: Double(interior.count) * cell.x * cell.y * cell.z, boundary: try implicit(bounds: bounds, resolution: resolution, function: function))
    }

    public static func revolution(xRange: ClosedRange<Double>, angleRange: ClosedRange<Double> = 0...(2 * Double.pi), resolution: Int = 64, radius: (Double) throws -> Double) throws -> Mesh3D {
        try parametric(uRange: xRange, vRange: angleRange, resolution: resolution) { x, angle in
            let r = try radius(x)
            return Point3D(x: x, y: r * cos(angle), z: r * sin(angle))
        }
    }

    public static func crossSection(axis: Axis3D, value: Double, bounds: PlotBounds2D, resolution: Int = 128, function: (Double, Double, Double) throws -> Double) throws -> Curve2D {
        guard value.isFinite else { throw PlotError.invalidArgument("The cross-section coordinate must be finite.") }
        return try PlotSampler2D.implicit(bounds: bounds, resolution: resolution) { u, v in
            switch axis {
            case .x: try function(value, u, v)
            case .y: try function(u, value, v)
            case .z: try function(u, v, value)
            }
        }
    }

    /// Tangent to the level set through `point`; gradient computed with central differences.
    public static func tangentPlane(at point: Point3D, step: Double = 1e-5, function: (Double, Double, Double) throws -> Double) throws -> TangentPlane {
        try Task.checkCancellation()
        guard point.isFinite, step > 0, step.isFinite else { throw PlotError.invalidArgument("Tangent-plane point and finite-difference step must be valid.") }
        let dx = step * max(1, abs(point.x)), dy = step * max(1, abs(point.y)), dz = step * max(1, abs(point.z))
        let gx = try (function(point.x + dx, point.y, point.z) - function(point.x - dx, point.y, point.z)) / (2 * dx)
        let gy = try (function(point.x, point.y + dy, point.z) - function(point.x, point.y - dy, point.z)) / (2 * dy)
        let gz = try (function(point.x, point.y, point.z + dz) - function(point.x, point.y, point.z - dz)) / (2 * dz)
        let gradient = Point3D(x: gx, y: gy, z: gz)
        guard gradient.isFinite, gradient.length > 1e-14 else { throw PlotError.invalidArgument("The gradient is zero or undefined; this method cannot determine a unique tangent plane.") }
        let normal = gradient.normalized()
        let reference = abs(normal.x) < 0.8 ? Point3D(x: 1, y: 0, z: 0) : Point3D(x: 0, y: 1, z: 0)
        let u = normal.cross(reference).normalized(), v = normal.cross(u).normalized()
        return TangentPlane(point: point, normal: normal, basisU: u, basisV: v)
    }

    private static func vertexNormals(vertices: [Point3D], triangles: [Triangle3D]) throws -> [Point3D] {
        var result = Array(repeating: Point3D(x: 0, y: 0, z: 0), count: vertices.count)
        for (index, triangle) in triangles.enumerated() {
            if index % 256 == 0 { try Task.checkCancellation() }
            let normal = (vertices[triangle.b] - vertices[triangle.a]).cross(vertices[triangle.c] - vertices[triangle.a])
            result[triangle.a] = result[triangle.a] + normal; result[triangle.b] = result[triangle.b] + normal; result[triangle.c] = result[triangle.c] + normal
        }
        return try result.enumerated().map { index, normal in
            if index % 1024 == 0 { try Task.checkCancellation() }
            return normal.normalized()
        }
    }
}
