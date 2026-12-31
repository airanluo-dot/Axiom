import Foundation
import AxiomMath
import AxiomPlot
import AxiomDocument
import AxiomAutomation

/// Display channels retain the shared resolver's final opacity. Converting the
/// renderer's color space must never apply the document opacity a second time.
struct NativePlotColor: Sendable, Equatable {
    let red: Double
    let green: Double
    let blue: Double
    let opacity: Double

    init(_ color: MathColor, opacity: Double) {
        red = color.red; green = color.green; blue = color.blue
        self.opacity = opacity
    }

    private init(red: Double, green: Double, blue: Double, opacity: Double) {
        self.red = red; self.green = green; self.blue = blue; self.opacity = opacity
    }

    func interpolated(to other: NativePlotColor, fraction: Double) -> NativePlotColor {
        let t = max(0, min(1, fraction))
        return NativePlotColor(red: red * (1 - t) + other.red * t,
                               green: green * (1 - t) + other.green * t,
                               blue: blue * (1 - t) + other.blue * t,
                               opacity: opacity * (1 - t) + other.opacity * t)
    }

    /// Spatial vertex attributes interpolate in the renderer's linear-light
    /// space. Cropping a ribbon must preserve that same gradient and alpha.
    func interpolatedLinear(to other: NativePlotColor, fraction: Double) -> NativePlotColor {
        let t = max(0, min(1, fraction))
        if t == 0 { return self }
        if t == 1 { return other }
        func linear(_ channel: Double) -> Double { channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4) }
        func encoded(_ channel: Double) -> Double { channel <= 0.0031308 ? 12.92 * channel : 1.055 * pow(channel, 1 / 2.4) - 0.055 }
        func mixed(_ first: Double, _ last: Double) -> Double { encoded(linear(first) * (1 - t) + linear(last) * t) }
        return NativePlotColor(red: mixed(red, other.red), green: mixed(green, other.green), blue: mixed(blue, other.blue),
                               opacity: opacity * (1 - t) + other.opacity * t)
    }

    /// SceneKit's floating-point vertex attributes participate in linear-light
    /// shading. Unlike NSColor material properties, a raw buffer has no profile.
    func linearRGBA(opacityScale: Double = 1) -> [Float] {
        func linear(_ channel: Double) -> Float {
            Float(channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4))
        }
        return [linear(red), linear(green), linear(blue), Float(opacity * opacityScale)]
    }
}

struct NativePlotColorMapping: Sendable {
    /// One group per curve segment, or one group containing the mesh vertices.
    let groups: [[NativePlotColor]]
    /// Polygon center colors in 2D; interior sample colors in 3D.
    let additional: [NativePlotColor]
    let diagnostics: [String]
}

struct NativePlotEdge2D: Sendable {
    let start: Point2D
    let end: Point2D
    let first: NativePlotColor
    let second: NativePlotColor
}

struct NativePlotDot2D: Sendable {
    let point: Point2D
    let color: NativePlotColor
}

struct NativePlotDrawing2D: Sendable {
    /// Each group is continuous after clipping. No edge joins across a gap.
    let groups: [[NativePlotEdge2D]]
    let dots: [NativePlotDot2D]
}

/// Keeps the order used for drawing identical to the order presented to the
/// shared engine, including empty segments and isolated points at a graph gap.
enum NativePlotColors {
    static func drawing2D(_ curve: Curve2D, colors: NativePlotColorMapping,
                          bounds: PlotBounds2D, singleVertexDotsOnly: Bool = false) throws -> NativePlotDrawing2D {
        try bounds.validate()
        guard curve.segments.count == colors.groups.count else {
            throw PlotError.invalidArgument("Curve colors no longer match the sampled segments")
        }
        var groups: [[NativePlotEdge2D]] = [], dots: [NativePlotDot2D] = []
        for (segmentIndex, segment) in curve.segments.enumerated() {
            try Task.checkCancellation()
            let palette = colors.groups[segmentIndex]
            guard segment.count == palette.count else { throw PlotError.invalidArgument("Curve colors no longer match the sampled points") }
            guard let first = segment.first else { continue }
            if segment.allSatisfy({ $0 == first }) {
                // Statistical whiskers with zero extent are lines, not observations.
                if singleVertexDotsOnly && segment.count > 1 { continue }
                if first.isFinite, (bounds.xMin...bounds.xMax).contains(first.x), (bounds.yMin...bounds.yMax).contains(first.y) {
                    // A constant-position parametric path can still carry a
                    // changing t/color. Preserve its original painting order.
                    let samples = palette.contains(where: { $0 != palette[0] }) ? palette : [palette[0]]
                    dots += samples.map { NativePlotDot2D(point: first, color: $0) }
                }
                continue
            }
            var current: [NativePlotEdge2D] = []
            for index in 1..<segment.count {
                if index % 256 == 0 { try Task.checkCancellation() }
                guard let clipped = try PlotRendering.clipSegment(from: segment[index - 1], to: segment[index], bounds: bounds),
                      clipped.start != clipped.end else {
                    if !current.isEmpty { groups.append(current); current.removeAll(keepingCapacity: true) }
                    continue
                }
                if let previous = current.last, previous.end != clipped.start {
                    groups.append(current); current.removeAll(keepingCapacity: true)
                }
                current.append(NativePlotEdge2D(start: clipped.start, end: clipped.end,
                    first: palette[index - 1].interpolated(to: palette[index], fraction: clipped.startFraction),
                    second: palette[index - 1].interpolated(to: palette[index], fraction: clipped.endFraction)))
            }
            if !current.isEmpty { groups.append(current) }
        }
        return NativePlotDrawing2D(groups: groups, dots: dots)
    }

    static func curve2D(_ curve: Curve2D, polygons: [[Point2D]] = [],
                        style: BlockStyle, document: WorkspaceDocument) throws -> NativePlotColorMapping {
        let positions = try PlotColorResolver.coordinates(for: curve)
        let centers = try polygons.map { polygon -> [String: Double] in
            try Task.checkCancellation()
            guard polygon.count >= 3 else { throw PlotError.invalidArgument("A filled region requires polygons with at least three vertices") }
            // The sampler clips triangles into convex polygons; their vertex
            // mean is an actual interior position, not an invented parameter.
            return ["x": try mean(polygon.map(\.x)), "y": try mean(polygon.map(\.y))]
        }
        return try resolve(positions: positions, groupCounts: curve.segments.map(\.count), additional: centers, style: style, document: document)
    }

    static func curve3D(_ curve: Curve3D, style: BlockStyle,
                        document: WorkspaceDocument) throws -> NativePlotColorMapping {
        try resolve(positions: PlotColorResolver.coordinates(for: curve), groupCounts: curve.segments.map(\.count), additional: [], style: style, document: document)
    }

    static func mesh3D(_ mesh: Mesh3D, interior: [Point3D] = [], style: BlockStyle,
                       document: WorkspaceDocument) throws -> NativePlotColorMapping {
        try resolve(positions: PlotColorResolver.coordinates(for: mesh), groupCounts: [mesh.vertices.count], additional: interior.map(coordinates), style: style, document: document)
    }

    private static func coordinates(_ point: Point3D) -> [String: Double] {
        ["x": point.x, "y": point.y, "z": point.z]
    }

    private static func resolve(positions: [[String: Double]], groupCounts: [Int], additional: [[String: Double]],
                                style: BlockStyle, document: WorkspaceDocument) throws -> NativePlotColorMapping {
        try Task.checkCancellation()
        guard groupCounts.allSatisfy({ $0 >= 0 }), groupCounts.reduce(0, +) == positions.count else {
            throw PlotError.invalidArgument("Sampled color bindings no longer match their original topology")
        }
        let allPositions = positions + additional
        let result = try PlotColorResolver.resolve(style: style, document: document, coordinates: allPositions)
        return try mapping(colors: result.colors, opacities: result.opacities, groupCounts: groupCounts,
                           additionalCount: additional.count, diagnostics: result.diagnostics)
    }

    static func mapping(colors: [MathColor], opacities: [Double], groupCounts: [Int],
                        additionalCount: Int, diagnostics: [String]) throws -> NativePlotColorMapping {
        guard additionalCount >= 0, groupCounts.allSatisfy({ $0 >= 0 }),
              groupCounts.reduce(0, +) + additionalCount == colors.count, opacities.count == colors.count,
              opacities.allSatisfy({ $0.isFinite && (0...1).contains($0) }) else {
            throw PlotError.invalidArgument("The color evaluator returned a different number of colors than sampled coordinates")
        }
        var mapped: [NativePlotColor] = []
        mapped.reserveCapacity(colors.count)
        for index in colors.indices {
            if index % 1024 == 0 { try Task.checkCancellation() }
            mapped.append(NativePlotColor(colors[index], opacity: opacities[index]))
        }
        var offset = 0
        let grouped = groupCounts.map { count -> [NativePlotColor] in
            let end = offset + count
            defer { offset = end }
            return Array(mapped[offset..<end])
        }
        return NativePlotColorMapping(groups: grouped, additional: Array(mapped[offset...]), diagnostics: diagnostics)
    }

    private static func mean(_ values: [Double]) throws -> Double {
        guard !values.isEmpty, values.allSatisfy(\.isFinite) else {
            throw PlotError.invalidArgument("Region colors require finite polygon coordinates")
        }
        let scale = values.map { abs($0) }.max() ?? 0
        guard scale > 0 else { return 0 }
        let normalized = values.reduce(0) { $0 + ($1 / scale) / Double(values.count) }
        // Rounding can move the normalized mean a few ulps past a finite
        // endpoint. A convex mean always lies inside the original range.
        return min(values.max()!, max(values.min()!, max(-1, min(1, normalized)) * scale))
    }
}

#if os(macOS)
import SwiftUI
import SceneKit

extension NativePlotColor {
    func color(opacityScale: Double = 1) -> Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: opacity * opacityScale)
    }
}

@MainActor enum NativeSceneColors {
    static func source(_ colors: [NativePlotColor], opacityScale: Double = 1) -> SCNGeometrySource {
        let components = colors.flatMap { $0.linearRGBA(opacityScale: opacityScale) }
        return SCNGeometrySource(data: components.withUnsafeBytes { Data($0) }, semantic: .color,
                                 vectorCount: colors.count, usesFloatComponents: true, componentsPerVector: 4,
                                 bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0,
                                 dataStride: 4 * MemoryLayout<Float>.size)
    }

    static func material(colors: [NativePlotColor], opacityScale: Double = 1,
                         lightingModel: SCNMaterial.LightingModel = .constant) -> SCNMaterial {
        let material = SCNMaterial()
        material.diffuse.contents = NSColor.white
        material.lightingModel = lightingModel
        material.transparencyMode = .aOne
        material.blendMode = .alpha
        // Alpha is already in the vertex source. A transparent pragma ensures
        // SceneKit does not infer an opaque pass from the white material alone.
        if colors.contains(where: { $0.opacity * opacityScale < 1 }) {
            material.shaderModifiers = [.fragment: "#pragma transparent\n#pragma body\n"]
            material.writesToDepthBuffer = false
        }
        return material
    }
}
#endif
