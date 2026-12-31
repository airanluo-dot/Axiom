import Foundation
import AxiomMath
import AxiomPlot
import AxiomDocument
import AxiomAutomation

struct NativePrimitiveMember3D: Sendable {
    let path: [Int]
    let curve: Curve3D?
    let curveColors: NativePlotColorMapping?
    let mesh: Mesh3D?
    let meshColors: NativePlotColorMapping?
}

#if os(macOS)
import SceneKit
import AppKit

/// The app and its Metal fixture use the same mesh buffers and material.
/// Coordinates have already been normalized uniformly by PlotCoordinateSpace3D.
@MainActor enum NativeMeshGeometry {
    static func make(_ mesh: Mesh3D, colors: [NativePlotColor], opacityScale: Double = 1,
                     wireframe: Bool = false) -> SCNGeometry {
        let vertices = mesh.vertices.map { SCNVector3(Float($0.x), Float($0.z), Float(-$0.y)) }
        let normals = mesh.normals.map { SCNVector3(Float($0.x), Float($0.z), Float(-$0.y)) }
        let indices = mesh.triangles.flatMap { [UInt32($0.a), UInt32($0.b), UInt32($0.c)] }
        let element = SCNGeometryElement(data: indices.withUnsafeBytes { Data($0) }, primitiveType: .triangles,
                                        primitiveCount: mesh.triangles.count, bytesPerIndex: MemoryLayout<UInt32>.size)
        var sources = [SCNGeometrySource(vertices: vertices)]
        if normals.count == vertices.count { sources.append(SCNGeometrySource(normals: normals)) }
        sources.append(NativeSceneColors.source(colors, opacityScale: opacityScale))
        let geometry = SCNGeometry(sources: sources, elements: [element])
        let material = NativeSceneColors.material(colors: colors, opacityScale: opacityScale, lightingModel: .physicallyBased)
        material.isDoubleSided = true
        material.fillMode = wireframe ? .lines : .fill
        material.roughness.contents = 0.75
        material.metalness.contents = 0.0
        geometry.materials = [material]
        return geometry
    }
}
#endif

struct NativePrimitiveSeries3D: Sendable {
    let isList: Bool
    let visibleMembers: [NativePrimitiveMember3D]
    let diagnostics: [String]
}

/// A primitive's line and fill share one mathematical object and one color
/// allocation. Only after the entire family has been resolved do we partition
/// its palette into the existing native display buffers.
enum NativePrimitivePlotColors {
    static func twoDimensional(_ series: PlotSeries<SpatialPrimitiveRenderResult>, style: BlockStyle,
                               document: WorkspaceDocument, preparedEngine: MathEngine? = nil) throws -> NativeColoredPlotSeries<Region2D> {
        let palette = try PlotSeriesColorResolver.resolve(series: series, style: style, document: document, preparedEngine: preparedEngine)
        let colored = try NativePlotSeriesColors.assemble(series, colors: palette, layout: { geometry in
            guard geometry.dimension == 2 else { throw PlotError.invalidArgument("A 2D viewport cannot project a 3D primitive without an explicit transformation") }
            let layout = try PrimitivePlotLayout(geometry)
            return (layout.curve2D?.segments.map(\.count) ?? [], layout.polygons2D.count)
        }, warnings: warnings)
        let members = try colored.visibleMembers.map { member in
            try Task.checkCancellation()
            let layout = try PrimitivePlotLayout(member.geometry)
            let boundary = layout.curve2D ?? Curve2D(segments: [], evaluationCount: 0)
            let region = Region2D(polygons: layout.polygons2D, boundary: boundary,
                                  evaluationCount: boundary.evaluationCount, warnings: warnings(member.geometry))
            return NativeColoredPlotMember(path: member.path, geometry: region, colors: member.colors)
        }
        return NativeColoredPlotSeries(isList: colored.isList, visibleMembers: members, diagnostics: colored.diagnostics)
    }

    static func threeDimensional(_ series: PlotSeries<SpatialPrimitiveRenderResult>, style: BlockStyle,
                                 document: WorkspaceDocument, preparedEngine: MathEngine? = nil) throws -> NativePrimitiveSeries3D {
        let palette = try PlotSeriesColorResolver.resolve(series: series, style: style, document: document, preparedEngine: preparedEngine)
        let colored = try NativePlotSeriesColors.assemble(series, colors: palette, layout: { geometry in
            guard geometry.dimension == 3 else { throw PlotError.invalidArgument("A 3D viewport requires a spatial primitive; embed 2D coordinates explicitly") }
            let layout = try PrimitivePlotLayout(geometry)
            var counts = layout.curve3D?.segments.map(\.count) ?? []
            if let mesh = layout.mesh3D { counts.append(mesh.vertices.count) }
            return (counts, 0)
        }, warnings: warnings)
        let members = try colored.visibleMembers.map { member -> NativePrimitiveMember3D in
            try Task.checkCancellation()
            let layout = try PrimitivePlotLayout(member.geometry)
            let curveCount = layout.curve3D?.segments.count ?? 0
            let expectedCount = curveCount + (layout.mesh3D == nil ? 0 : 1)
            guard member.colors.groups.count == expectedCount, member.colors.additional.isEmpty else {
                throw PlotError.invalidArgument("A primitive's curve and surface palette no longer matches its original topology")
            }
            let curveColors: NativePlotColorMapping? = layout.curve3D.map { _ in
                NativePlotColorMapping(groups: Array(member.colors.groups.prefix(curveCount)), additional: [], diagnostics: member.colors.diagnostics)
            }
            let meshColors: NativePlotColorMapping? = layout.mesh3D.map { _ in
                NativePlotColorMapping(groups: [member.colors.groups[curveCount]], additional: [], diagnostics: member.colors.diagnostics)
            }
            return NativePrimitiveMember3D(path: member.path, curve: layout.curve3D, curveColors: curveColors,
                                           mesh: layout.mesh3D, meshColors: meshColors)
        }
        return NativePrimitiveSeries3D(isList: colored.isList, visibleMembers: members, diagnostics: colored.diagnostics)
    }

    private static func warnings(_ geometry: SpatialPrimitiveRenderResult) -> [String] {
        var result = geometry.warnings
        result.append(contentsOf: geometry.curve2D?.warnings ?? [])
        result.append(contentsOf: geometry.region2D?.warnings ?? [])
        result.append(contentsOf: geometry.region2D?.boundary.warnings ?? [])
        result.append(contentsOf: geometry.curve3D?.warnings ?? [])
        result.append(contentsOf: geometry.mesh3D?.warnings ?? [])
        return result
    }
}
