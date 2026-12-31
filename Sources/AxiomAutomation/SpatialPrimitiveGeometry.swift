import Foundation
import AxiomMath
import AxiomPlot

public struct SpatialPrimitiveRenderOptions: Codable, Sendable, Equatable {
    public var sphereResolution: Int
    public var arrowheadFraction: Double
    public var arrowheadWidthRatio: Double
    /// Optional world-coordinate length. Nil uses arrowheadFraction of the
    /// actual anchored displacement length, computed before range conversion.
    public var arrowheadLength: Double?
    public init(sphereResolution: Int = 32, arrowheadFraction: Double = 0.15, arrowheadWidthRatio: Double = 0.45, arrowheadLength: Double? = nil) {
        self.sphereResolution = sphereResolution
        self.arrowheadFraction = arrowheadFraction
        self.arrowheadWidthRatio = arrowheadWidthRatio
        self.arrowheadLength = arrowheadLength
    }
    private enum CodingKeys: String, CodingKey { case sphereResolution, arrowheadFraction, arrowheadWidthRatio, arrowheadLength }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(sphereResolution: values.decodeIfPresent(Int.self, forKey: .sphereResolution) ?? 32,
                      arrowheadFraction: values.decodeIfPresent(Double.self, forKey: .arrowheadFraction) ?? 0.15,
                      arrowheadWidthRatio: values.decodeIfPresent(Double.self, forKey: .arrowheadWidthRatio) ?? 0.45,
                      arrowheadLength: values.decodeIfPresent(Double.self, forKey: .arrowheadLength))
        try validate()
    }
    public func validate() throws {
        guard (8...256).contains(sphereResolution) else { throw PlotError.invalidArgument("Sphere resolution must be in 8...256") }
        guard arrowheadFraction.isFinite, arrowheadFraction > 0, arrowheadFraction <= 0.25 else { throw PlotError.invalidArgument("Arrowhead fraction must be finite, positive and at most 0.25") }
        guard arrowheadWidthRatio.isFinite, arrowheadWidthRatio > 0, arrowheadWidthRatio <= 1 else { throw PlotError.invalidArgument("Arrowhead width ratio must be finite, positive and at most 1") }
        if let length = arrowheadLength, !length.isFinite || length <= 0 { throw PlotError.invalidArgument("Arrowhead length must be finite and positive") }
    }
}

/// A single mathematical primitive can have both a filled surface and its
/// boundary. Point fields represent actual degenerate objects, not a fallback
/// fabricated after a failed surface computation. Separate primitives stay
/// separate results and must never be joined by an implicit connecting edge.
public struct SpatialPrimitiveRenderResult: Codable, Sendable {
    public let dimension: Int
    public let curve2D: Curve2D?
    public let region2D: Region2D?
    public let curve3D: Curve3D?
    public let mesh3D: Mesh3D?
    public let point2D: Point2D?
    public let point3D: Point3D?
    public let warnings: [String]
    /// Present only for a genuinely viewport-clipped unbounded object/contour.
    public let viewportBounds2D: PlotBounds2D?

    init(dimension: Int, curve2D: Curve2D? = nil, region2D: Region2D? = nil, curve3D: Curve3D? = nil, mesh3D: Mesh3D? = nil, point2D: Point2D? = nil, point3D: Point3D? = nil, viewportBounds2D: PlotBounds2D? = nil, warnings: [String] = []) {
        self.dimension = dimension; self.curve2D = curve2D; self.region2D = region2D
        self.curve3D = curve3D; self.mesh3D = mesh3D; self.point2D = point2D; self.point3D = point3D
        self.warnings = warnings
        self.viewportBounds2D = viewportBounds2D
    }
}

/// Converts already evaluated, validated mathematical primitives into native
/// renderer geometry. Static construction never resamples the document expression;
/// all t/u/v provenance is nil, including the internal sphere tessellation.
public enum SpatialPrimitiveGeometry {
    public static func render(_ primitive: MathSpatialPrimitive, options: SpatialPrimitiveRenderOptions = .init()) throws -> SpatialPrimitiveRenderResult {
        try Task.checkCancellation(); try options.validate()
        switch primitive {
        case .segment(let value): return try segment(value)
        case .vector(let value): return try vector(value, options: options)
        case .triangle(let value): return try triangle(value)
        case .sphere(let value): return try sphere(value, resolution: options.sphereResolution)
        }
    }

    private static func coordinate(_ value: MathValue) throws -> Double {
        do { return try value.requireReal() }
        catch is CancellationError { throw CancellationError() }
        catch { throw PlotError.invalidArgument("A geometric coordinate is not representable in the plotting number range: \(error)") }
    }
    private static func point2(_ point: MathPoint) throws -> Point2D {
        guard point.dimension == 2 else { throw PlotError.invalidArgument("This geometry requires 2D points") }
        return try Point2D(x: coordinate(point.x), y: coordinate(point.y))
    }
    private static func point3(_ point: MathPoint) throws -> Point3D {
        guard point.dimension == 3, let z = point.z else { throw PlotError.invalidArgument("This geometry requires 3D points") }
        return try Point3D(x: coordinate(point.x), y: coordinate(point.y), z: coordinate(z))
    }
    private static func pointResult(_ point: MathPoint, warnings: [String]) throws -> SpatialPrimitiveRenderResult {
        if point.dimension == 2 { return try .init(dimension: 2, point2D: point2(point), warnings: warnings) }
        return try .init(dimension: 3, point3D: point3(point), warnings: warnings)
    }
    private static func segment(_ value: MathSegment) throws -> SpatialPrimitiveRenderResult {
        if try value.isDegenerate { return try pointResult(value.start, warnings: ["The segment has coincident endpoints and is shown as a point."]) }
        if value.dimension == 2 {
            let a = try point2(value.start), b = try point2(value.end)
            guard a != b else { throw PlotError.invalidArgument("Distinct segment endpoints collapse at plotting precision") }
            return .init(dimension: 2, curve2D: Curve2D(segments: [[a,b]], evaluationCount: 0))
        }
        let a = try point3(value.start), b = try point3(value.end)
        guard a != b else { throw PlotError.invalidArgument("Distinct segment endpoints collapse at plotting precision") }
        return .init(dimension: 3, curve3D: Curve3D(segments: [[a,b]], evaluationCount: 0))
    }

    private static func vector(_ value: MathVector, options: SpatialPrimitiveRenderOptions) throws -> SpatialPrimitiveRenderResult {
        if try value.isDegenerate { return try pointResult(value.start, warnings: ["The zero vector has no direction or arrowhead and is shown at its anchor."]) }
        let direction = try value.unitDisplacement
        let length = try options.arrowheadLength ?? coordinate(value.scaledLength(by: .real(options.arrowheadFraction)))
        let width = length * options.arrowheadWidthRatio
        guard length.isFinite, width.isFinite, length > 0, width > 0 else { throw PlotError.invalidArgument("The arrowhead cannot be resolved at plotting precision; choose a representable arrowheadLength") }
        let base = try value.end.translated(by: direction.scaled(by: .real(-length)))
        let perpendiculars: [MathPoint]
        if value.dimension == 2 {
            perpendiculars = [try direction.transformed(by: MathMatrix([[.integer(0),.integer(-1)],[.integer(1),.integer(0)]]))]
        } else {
            let numbers = try direction.coordinates.map(coordinate)
            let leastAligned = (0..<3).min { abs(numbers[$0]) < abs(numbers[$1]) }!
            let axis = try MathPoint((0..<3).map { .integer($0 == leastAligned ? 1 : 0) })
            // Basis construction goes through the same mathematical kernel
            // as dot/cross/normalize in documents, never a second algorithm.
            let engine = MathEngine()
            let first = try engine.evaluate("normalize(cross(d,a))", bindings: ["d": .point(direction), "a": .point(axis)])
            guard let p = first.pointValue else { throw PlotError.invalidArgument("The arrowhead basis must be a point direction") }
            let second = try engine.evaluate("normalize(cross(d,p))", bindings: ["d": .point(direction), "p": .point(p)])
            guard let q = second.pointValue else { throw PlotError.invalidArgument("The arrowhead basis must be a point direction") }
            perpendiculars = [p,q]
        }
        var wings = [MathPoint]()
        for perpendicular in perpendiculars {
            wings.append(try base.translated(by: perpendicular.scaled(by: .real(width))))
            wings.append(try base.translated(by: perpendicular.scaled(by: .real(-width))))
        }
        if value.dimension == 2 {
            let start = try point2(value.start), end = try point2(value.end), center = try point2(base), heads = try wings.map(point2)
            try validateArrow(start: start, end: end, base: center, wings: heads)
            let segments = [[start,end]] + heads.map { [end,$0] }
            return .init(dimension: 2, curve2D: Curve2D(segments: segments, evaluationCount: 0))
        }
        let start = try point3(value.start), end = try point3(value.end), center = try point3(base), heads = try wings.map(point3)
        try validateArrow(start: start, end: end, base: center, wings: heads)
        let segments = [[start,end]] + heads.map { [end,$0] }
        return .init(dimension: 3, curve3D: Curve3D(segments: segments, evaluationCount: 0))
    }
    private static func validateArrow<P: Equatable>(start: P, end: P, base: P, wings: [P]) throws {
        guard start != end, base != end, wings.allSatisfy({ $0 != end && $0 != base }) else {
            throw PlotError.invalidArgument("The vector or its arrowhead collapses at plotting precision; choose a different scale")
        }
        for i in wings.indices { for j in wings.indices where j > i {
            guard wings[i] != wings[j] else { throw PlotError.invalidArgument("Arrowhead width is unresolved at the current coordinate magnitude") }
        } }
    }

    private static func embedded3(_ point: MathPoint) throws -> MathPoint {
        if point.dimension == 3 { return point }
        return try MathPoint(point.coordinates + [.integer(0)])
    }
    private static func triangle(_ value: MathTriangle) throws -> SpatialPrimitiveRenderResult {
        let degenerate = try value.isDegenerate
        let singleton = try value.vertices.dropFirst().allSatisfy { try MathSegment(start: value.vertices[0], end: $0).isDegenerate }
        if singleton { return try pointResult(value.vertices[0], warnings: ["The triangle's vertices coincide and are shown as a point."]) }
        let warnings = degenerate ? ["The triangle has zero area. Its closed boundary is retained without a filled face or invented normal."] : []
        if value.dimension == 2 {
            let vertices = try value.vertices.map(point2)
            guard vertices.dropFirst().contains(where: { $0 != vertices[0] }) else { throw PlotError.invalidArgument("The triangle boundary collapses at plotting precision") }
            let boundary = Curve2D(segments: [vertices + [vertices[0]]], evaluationCount: 0, warnings: warnings)
            if degenerate { return .init(dimension: 2, curve2D: boundary, warnings: warnings) }
            let rounded = try MathTriangle(vertices: vertices.map { try MathPoint([.real($0.x),.real($0.y),.integer(0)]) })
            let original = try MathTriangle(vertices: value.vertices.map(embedded3))
            try validateTriangleOrientation(original: original, rounded: rounded)
            let region = Region2D(polygons: [vertices], boundary: boundary, evaluationCount: 0)
            return .init(dimension: 2, curve2D: boundary, region2D: region)
        }
        let vertices = try value.vertices.map(point3)
        guard vertices.dropFirst().contains(where: { $0 != vertices[0] }) else { throw PlotError.invalidArgument("The triangle boundary collapses at plotting precision") }
        let boundary = Curve3D(segments: [vertices + [vertices[0]]], evaluationCount: 0, warnings: warnings)
        if degenerate { return .init(dimension: 3, curve3D: boundary, warnings: warnings) }
        let rounded = try MathTriangle(vertices: vertices.map { try MathPoint([.real($0.x),.real($0.y),.real($0.z)]) })
        try validateTriangleOrientation(original: value, rounded: rounded)
        let normal = try point3(rounded.unitNormal)
        let mesh = Mesh3D(vertices: vertices, normals: Array(repeating: normal, count: 3), triangles: [Triangle3D(a: 0,b: 1,c: 2)], evaluationCount: 0)
        return .init(dimension: 3, curve3D: boundary, mesh3D: mesh)
    }
    private static func validateTriangleOrientation(original: MathTriangle, rounded: MathTriangle) throws {
        guard try !rounded.isDegenerate else { throw PlotError.invalidArgument("A nondegenerate triangle collapses at plotting precision") }
        let originalNormal = try point3(original.unitNormal), roundedNormal = try point3(rounded.unitNormal)
        guard originalNormal.dot(roundedNormal) >= 1 - 1e-8 else { throw PlotError.invalidArgument("The triangle's plane or orientation is unresolved at plotting precision") }
    }

    private static func sphere(_ value: MathSphere, resolution: Int) throws -> SpatialPrimitiveRenderResult {
        let center = try point3(value.center)
        let zeroRadius: Bool
        if case .exact(let radius) = value.radius { zeroRadius = radius.isZero }
        else { zeroRadius = try coordinate(value.radius) == 0 }
        if zeroRadius { return .init(dimension: 3, point3D: center, warnings: ["A zero-radius sphere is its center point."]) }
        let radius = try coordinate(value.radius)
        for coordinate in [center.x,center.y,center.z] {
            let high = coordinate + radius, low = coordinate - radius
            guard high.isFinite, low.isFinite, high != coordinate, low != coordinate else {
                throw PlotError.invalidArgument("The sphere radius or extrema cannot be represented at its center's coordinate magnitude")
            }
        }
        let longitudeCount = 2 * resolution
        let radialRoundingBudget = max(512 * Double.ulpOfOne, (1 - cos(Double.pi / Double(resolution))) / 4)
        var vertices = [Point3D(x: center.x,y: center.y,z: center.z + radius)]
        var normals = [Point3D(x: 0,y: 0,z: 1)]
        var triangles = [Triangle3D]()
        vertices.reserveCapacity(2 + (resolution - 1) * longitudeCount)
        normals.reserveCapacity(2 + (resolution - 1) * longitudeCount)
        triangles.reserveCapacity(2 * longitudeCount * (resolution - 1))
        // Integer lattice indices determine the quadrants exactly. A libm
        // cos(π/2) residual multiplied by a large radius can otherwise move
        // the equator many orders of magnitude away from its actual plane.
        let directions: [(sine: Double, cosine: Double)] = (0..<longitudeCount).map { index in
            let phase = (4 * index).quotientAndRemainder(dividingBy: longitudeCount)
            if phase.remainder == 0 {
                let cardinal: [(Double, Double)] = [(0,1), (1,0), (0,-1), (-1,0)]
                return cardinal[phase.quotient]
            }
            let angle = 2 * Double.pi * Double(index) / Double(longitudeCount)
            return (sin(angle), cos(angle))
        }
        for latitude in 1..<resolution {
            try Task.checkCancellation()
            let vertical = directions[latitude]
            for longitude in 0..<longitudeCount {
                let horizontal = directions[longitude]
                let normal = Point3D(x: vertical.sine * horizontal.cosine, y: vertical.sine * horizontal.sine, z: vertical.cosine)
                let vertex = Point3D(x: center.x + radius * normal.x, y: center.y + radius * normal.y, z: center.z + radius * normal.z)
                guard vertex.isFinite else { throw PlotError.invalidArgument("A sphere vertex exceeds the plotting number range") }
                let radial = Point3D(x: (vertex.x-center.x)/radius, y: (vertex.y-center.y)/radius, z: (vertex.z-center.z)/radius)
                guard abs(radial.length - 1) <= radialRoundingBudget else {
                    throw PlotError.invalidArgument("Coordinate rounding distorts the sphere more than its tessellation permits; change coordinate scale or reduce resolution")
                }
                vertices.append(vertex); normals.append(normal)
            }
        }
        let south = vertices.count
        vertices.append(Point3D(x: center.x,y: center.y,z: center.z - radius)); normals.append(Point3D(x: 0,y: 0,z: -1))
        func ring(_ latitude: Int, _ longitude: Int) -> Int { 1 + latitude * longitudeCount + longitude % longitudeCount }
        for j in 0..<longitudeCount { triangles.append(Triangle3D(a: 0,b: ring(0,j),c: ring(0,j+1))) }
        for latitude in 0..<(resolution - 2) {
            for j in 0..<longitudeCount {
                let a = ring(latitude,j), b = ring(latitude+1,j), c = ring(latitude+1,j+1), d = ring(latitude,j+1)
                triangles.append(Triangle3D(a: a,b: b,c: c)); triangles.append(Triangle3D(a: a,b: c,c: d))
            }
        }
        for j in 0..<longitudeCount { triangles.append(Triangle3D(a: ring(resolution-2,j),b: south,c: ring(resolution-2,j+1))) }
        for (index, triangle) in triangles.enumerated() {
            if index & 1023 == 0 { try Task.checkCancellation() }
            let a = vertices[triangle.a], b = vertices[triangle.b], c = vertices[triangle.c]
            guard a != b, b != c, a != c else { throw PlotError.invalidArgument("Sphere tessellation vertices collapse at plotting precision; reduce resolution or change coordinate scale") }
            let faceNormal = (b-a).normalized().cross((c-a).normalized())
            let radial = normals[triangle.a] + normals[triangle.b] + normals[triangle.c]
            guard faceNormal.isFinite, faceNormal.dot(radial) > 0 else { throw PlotError.invalidArgument("A spherical face is degenerate or reverses orientation at plotting precision") }
        }
        let warnings = ["The spherical surface is approximated by \(triangles.count) planar triangles."]
        let mesh = Mesh3D(vertices: vertices, normals: normals, triangles: triangles, evaluationCount: 0, warnings: warnings, parameters: nil)
        return .init(dimension: 3, mesh3D: mesh, warnings: warnings)
    }
}
