import Foundation
import Testing
import AxiomMath
import AxiomPlot
import AxiomDocument
@testable import AxiomApp

@Test func plotColorListsKeepEmptySegmentsIsolatedPointsAndPolygonOrder() throws {
    let curve = Curve2D(segments: [[.init(x: 0, y: 0), .init(x: 1, y: 1)], [], [.init(x: 2, y: 2)]])
    let polygon = [Point2D(x: 0, y: 0), Point2D(x: 3, y: 0), Point2D(x: 0, y: 3)]
    let style = BlockStyle(opacity: 0.4, colorExpression: "[rgb(255,0,0),rgb(0,255,0),rgb(0,0,255),rgb(255,255,0)]")
    let mapping = try NativePlotColors.curve2D(curve, polygons: [polygon], style: style, document: WorkspaceDocument())
    #expect(mapping.groups.map(\.count) == [2, 0, 1])
    #expect(mapping.groups[0][0].red == 1 && mapping.groups[0][1].green == 1)
    #expect(mapping.groups[2][0].blue == 1 && mapping.groups[2][0].opacity == 0.4)
    #expect(mapping.additional.count == 1)
    #expect(mapping.additional[0].red == 1 && mapping.additional[0].green == 1 && mapping.additional[0].blue == 0)
    let drawing = try NativePlotColors.drawing2D(curve, colors: mapping, bounds: PlotBounds2D())
    #expect(drawing.groups.count == 1 && drawing.groups[0].count == 1)
    #expect(drawing.dots.count == 1 && drawing.dots[0].point == Point2D(x: 2, y: 2))
    #expect(drawing.dots[0].color.blue == 1)
}

@Test func plotColorEvaluationUsesMathematicalCoordinatesBeforeSceneNormalization() throws {
    let mesh = Mesh3D(vertices: [.init(x: 200, y: 100, z: 50), .init(x: 80, y: 60, z: 40)], normals: [], triangles: [])
    let interior = [Point3D(x: 120, y: 90, z: 30)]
    let style = BlockStyle(colorExpression: "rgb(x,y,z)")
    let mapping = try NativePlotColors.mesh3D(mesh, interior: interior, style: style, document: WorkspaceDocument())
    #expect(abs(mapping.groups[0][0].red - 200.0 / 255) < 1e-14)
    #expect(abs(mapping.groups[0][1].blue - 40.0 / 255) < 1e-14)
    #expect(abs(mapping.additional[0].green - 90.0 / 255) < 1e-14)
    let curve = Curve3D(segments: [[.init(x: 1, y: 2, z: 3)]], evaluationCount: 1)
    #expect(throws: (any Error).self) {
        try NativePlotColors.curve3D(curve, style: BlockStyle(colorExpression: "rgb(t,0,0)"), document: WorkspaceDocument())
    }
}

@Test func regionColorUsesFiniteInteriorCentersForVeryLargeCoordinates() throws {
    let value = Double.greatestFiniteMagnitude
    let polygon = [Point2D(x: value, y: 0), Point2D(x: value * 0.75, y: 2), Point2D(x: value, y: 4)]
    let mapping = try NativePlotColors.curve2D(Curve2D(segments: []), polygons: [polygon],
        style: BlockStyle(colorExpression: "rgb(x/1e307,y,0)"), document: WorkspaceDocument())
    let expectedRed = ((value / 1e307) * (2.75 / 3)) / 255
    #expect(mapping.groups.isEmpty && mapping.additional.count == 1)
    #expect(abs(mapping.additional[0].red - expectedRed) < 1e-14)
    #expect(abs(mapping.additional[0].green - 2.0 / 255) < 1e-14)
}

@Test func plotOpacityIsAppliedOnceAndColorClippingKeepsTheOriginalGradient() throws {
    let curve = Curve2D(segments: [[.init(x: -2, y: 0), .init(x: 2, y: 0)]])
    let fixed = try NativePlotColors.curve2D(curve, style: BlockStyle(color: "#33669980", opacity: 0.5), document: WorkspaceDocument())
    let expectedOpacity = (128.0 / 255) * 0.5
    #expect(abs(fixed.groups[0][0].opacity - expectedOpacity) < 1e-14)
    #expect(abs(Double(fixed.groups[0][0].linearRGBA()[3]) - expectedOpacity) < 1e-7)
    let mapping = try NativePlotColors.curve2D(curve,
        style: BlockStyle(opacity: 0.4, colorExpression: "[rgb(255,0,0),rgb(0,0,255)]"), document: WorkspaceDocument())
    let clipped = try NativePlotColors.drawing2D(curve, colors: mapping, bounds: PlotBounds2D(xMin: -1, xMax: 1, yMin: -1, yMax: 1))
    let edge = try #require(clipped.groups.first?.first)
    #expect(edge.start == Point2D(x: -1, y: 0) && edge.end == Point2D(x: 1, y: 0))
    #expect(abs(edge.first.red - 0.75) < 1e-14 && abs(edge.first.blue - 0.25) < 1e-14)
    #expect(abs(edge.second.red - 0.25) < 1e-14 && abs(edge.second.blue - 0.75) < 1e-14)
    #expect(edge.first.opacity == 0.4 && edge.second.opacity == 0.4)
}

@Test func enormousFinitePlotEdgesAreClippedWithoutChangingTheirGeometryOrJoiningGaps() throws {
    let curve = Curve2D(segments: [
        [.init(x: -1e308, y: 0), .init(x: 1e308, y: 0)],
        [], [.init(x: -1e308, y: -1e308), .init(x: 1e308, y: 1e308)],
        [.init(x: -100, y: 100), .init(x: 100, y: 100)]
    ])
    let mapping = try NativePlotColors.curve2D(curve, style: BlockStyle(), document: WorkspaceDocument())
    let drawing = try NativePlotColors.drawing2D(curve, colors: mapping, bounds: PlotBounds2D())
    #expect(drawing.groups.count == 2 && drawing.dots.isEmpty)
    let horizontal = try #require(drawing.groups.first?.first)
    #expect(horizontal.start == Point2D(x: -10, y: 0) && horizontal.end == Point2D(x: 10, y: 0))
    let diagonal = try #require(drawing.groups.last?.first)
    #expect(abs(diagonal.start.x + 10) < 1e-10 && abs(diagonal.start.y + 10) < 1e-10)
    #expect(abs(diagonal.end.x - 10) < 1e-10 && abs(diagonal.end.y - 10) < 1e-10)
}

#if os(macOS)
import AppKit
import SceneKit
import Metal
import XCTest

final class NativeSceneColorRenderingTests: XCTestCase {
    /// This exercises real SceneKit/Metal color and alpha handling. It does not
    /// replace manual display, camera, accessibility or gesture acceptance.
    @MainActor func testVertexColorMatchesSystemSRGBMaterialWithAndWithoutAlpha() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("A Metal device is required for the native color render fixture") }
        let input = try MathColor(space: .rgb, components: [128, 224, 64])
        for opacity in [1.0, 0.4] {
            let color = NativePlotColor(input, opacity: opacity)
            let colors = Array(repeating: color, count: 4)
            let source = NativeSceneColors.source(colors)
            XCTAssertEqual(source.semantic, .color)
            XCTAssertEqual(source.vectorCount, 4)
            XCTAssertEqual(source.componentsPerVector, 4)
            XCTAssertEqual(source.dataStride, 4 * MemoryLayout<Float>.size)
            let material = NativeSceneColors.material(colors: colors)
            let actual = try renderedPixel(device: device, material: material, colorSource: source)
            let reference = SCNMaterial()
            reference.diffuse.contents = NSColor(srgbRed: input.red, green: input.green, blue: input.blue, alpha: 1)
            reference.lightingModel = .constant
            reference.transparency = opacity
            reference.transparencyMode = .aOne
            reference.blendMode = .alpha
            reference.writesToDepthBuffer = opacity == 1
            let expected = try renderedPixel(device: device, material: reference, colorSource: nil)
            XCTAssertEqual(actual.redComponent, expected.redComponent, accuracy: 0.025)
            XCTAssertEqual(actual.greenComponent, expected.greenComponent, accuracy: 0.025)
            XCTAssertEqual(actual.blueComponent, expected.blueComponent, accuracy: 0.025)
            // Reject a fixture that only rendered the clear background.
            XCTAssertLessThan(expected.blueComponent, 0.95)
        }
    }

    @MainActor private func renderedPixel(device: any MTLDevice, material: SCNMaterial,
                                         colorSource: SCNGeometrySource?) throws -> NSColor {
        let vertices = [SCNVector3(-1, -1, 0), SCNVector3(1, -1, 0), SCNVector3(1, 1, 0), SCNVector3(-1, 1, 0)]
        var sources = [SCNGeometrySource(vertices: vertices)]
        if let colorSource { sources.append(colorSource) }
        let indices: [UInt32] = [0, 1, 2, 0, 2, 3]
        let element = SCNGeometryElement(data: indices.withUnsafeBytes { Data($0) }, primitiveType: .triangles,
                                        primitiveCount: 2, bytesPerIndex: MemoryLayout<UInt32>.size)
        let geometry = SCNGeometry(sources: sources, elements: [element])
        geometry.materials = [material]
        let scene = SCNScene()
        scene.background.contents = NSColor.white
        scene.rootNode.addChildNode(SCNNode(geometry: geometry))
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = 1.5
        camera.camera?.zNear = 0.01
        camera.camera?.zFar = 100
        camera.position = SCNVector3(0, 0, 5)
        camera.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let image = renderer.snapshot(atTime: 0, with: CGSize(width: 64, height: 64), antialiasingMode: .none)
        let cgImage = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        return try XCTUnwrap(bitmap.colorAt(x: 32, y: 32)?.usingColorSpace(.sRGB))
    }
}
#endif
