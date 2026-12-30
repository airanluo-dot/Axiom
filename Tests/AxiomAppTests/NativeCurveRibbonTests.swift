import Foundation
import Testing
import AxiomMath
import AxiomPlot
@testable import AxiomApp

private func ribbonColor(_ components: [Double], opacity: Double = 1) throws -> NativePlotColor {
    NativePlotColor(try MathColor(space: .rgb, components: components), opacity: opacity)
}

@Test func spaceCurveWidthRemainsInDisplayPointsAcrossRotationZoomAndWindowSizes() throws {
    let color = try ribbonColor([20, 80, 180])
    let samples = [Point3D(x: -12, y: 0, z: -2), Point3D(x: 12, y: 0, z: -2)]
    for size in [240.0, 640.0] { for zoom in [1.0, 3.0] { for angle in [0.0, Double.pi / 6, Double.pi / 2] {
        func project(_ point: Point3D) -> Point3D {
            Point3D(x: size / 2 + zoom * (point.x * cos(angle) - point.y * sin(angle)),
                    y: size / 2 + zoom * (point.x * sin(angle) + point.y * cos(angle)), z: 0.5)
        }
        let width = 7.25
        let mesh = try NativeCurveRibbons.make(segments: [samples], colors: [[color, color]], lineWidth: width,
            viewport: PlotBounds2D(xMin: 0, xMax: size, yMin: 0, yMax: size), depthRange: 0.1...10,
            orthographic: true, cameraDepth: { -$0.z }, project: project)
        #expect(mesh.screenVertices.count == 4 && mesh.triangles.count == 2)
        for pair in [0, 2] {
            let a = mesh.screenVertices[pair], b = mesh.screenVertices[pair + 1]
            let measuredWidth = hypot(a.x - b.x, a.y - b.y)
            #expect(abs(measuredWidth - width) < 1e-10)
            let expectedCenter = project(samples[pair / 2])
            #expect(abs((a.x + b.x) / 2 - expectedCenter.x) < 1e-10)
            #expect(abs((a.y + b.y) / 2 - expectedCenter.y) < 1e-10)
        }
    } } }
}

@Test func spaceCurveNearPlaneClippingRejectsBehindCameraAndPreservesLinearColorAlpha() throws {
    let red = try ribbonColor([255, 0, 0], opacity: 0.2), blue = try ribbonColor([0, 0, 255], opacity: 0.8)
    let near = 0.25, far = 10.0
    func project(_ point: Point3D) -> Point3D {
        let depth = -point.z
        return Point3D(x: 200 + point.x * 100 / depth, y: 100 + point.y * 100 / depth,
                        z: far / (far - near) - far * near / ((far - near) * depth))
    }
    let mesh = try NativeCurveRibbons.make(segments: [
        [.init(x: -0.5, y: 0, z: 1), .init(x: 0.5, y: 0, z: -3)],
        [.init(x: -1, y: 1, z: 1), .init(x: 1, y: 1, z: 2)],
        [.init(x: -1, y: -1, z: -20), .init(x: 1, y: -1, z: -30)]
    ], colors: [[red, blue], [red, blue], [red, blue]], lineWidth: 6,
    viewport: PlotBounds2D(xMin: 0, xMax: 400, yMin: 0, yMax: 200), depthRange: near...far,
    orthographic: false, cameraDepth: { -$0.z }, project: project)
    #expect(mesh.screenVertices.count == 4 && mesh.triangles.count == 2)
    #expect(mesh.screenVertices.allSatisfy { $0.isFinite && (0...1).contains($0.z) })
    let first = mesh.colors[0].linearRGBA()
    let fraction = (near + 1) / 4
    #expect(abs(Double(first[0]) - (1 - fraction)) < 1e-6)
    #expect(abs(Double(first[2]) - fraction) < 1e-6)
    let expectedAlpha = 0.2 * (1 - fraction) + 0.8 * fraction
    #expect(abs(mesh.colors[0].opacity - expectedAlpha) < 1e-12)
    #expect(mesh.screenVertices[0].x >= 0 && mesh.screenVertices[0].x <= 400)
}

@Test func projectedScreenCroppingUsesPerspectiveCorrectAttributesAndBoundedTriangles() throws {
    let red = try ribbonColor([255, 0, 0]), blue = try ribbonColor([0, 0, 255])
    let mesh = try NativeCurveRibbons.make(segments: [[.init(x: -100, y: 0, z: -1), .init(x: 100, y: 0, z: -10)]],
        colors: [[red, blue]], lineWidth: 2, viewport: PlotBounds2D(xMin: 0, xMax: 100, yMin: 0, yMax: 100),
        depthRange: 0.1...100, orthographic: false, cameraDepth: { -$0.z }, project: { point in
            let depth = -point.z
            return Point3D(x: 50 + point.x * 100 / depth, y: 50, z: 100 / 99.9 - 10 / (99.9 * depth))
        })
    #expect(mesh.screenVertices.count == 4 && mesh.triangles.count == 2)
    #expect(mesh.screenVertices.allSatisfy { (-10...110).contains($0.x) && (0...100).contains($0.y) })
    let screenFraction = (-8.0 - (-9950.0)) / (1050.0 - (-9950.0))
    let attributeFraction = (screenFraction / 10) / ((1 - screenFraction) + screenFraction / 10)
    let first = mesh.colors[0].linearRGBA()
    #expect(abs(Double(first[2]) - attributeFraction) < 1e-6)
    #expect(abs(Double(first[0]) - (1 - attributeFraction)) < 1e-6)
}

@Test func ribbonTrianglesDoNotBridgeCurveBreaksAndIsolatedPointsRemainVisible() throws {
    let color = try ribbonColor([10, 20, 30], opacity: 0.35)
    let segments: [[Point3D]] = [
        [.init(x: 10, y: 50, z: -2), .init(x: 20, y: 50, z: -2)], [],
        [.init(x: 80, y: 50, z: -2), .init(x: 90, y: 50, z: -2)],
        [.init(x: 50, y: 20, z: -2)]
    ]
    let mesh = try NativeCurveRibbons.make(segments: segments, colors: segments.map { Array(repeating: color, count: $0.count) },
        lineWidth: 4, viewport: PlotBounds2D(xMin: 0, xMax: 100, yMin: 0, yMax: 100), depthRange: 0.1...10,
        orthographic: true, cameraDepth: { -$0.z }, project: { .init(x: $0.x, y: $0.y, z: 0.5) })
    #expect(mesh.triangles.count == 24)
    for triangle in mesh.triangles {
        let vertices = [mesh.screenVertices[triangle.a], mesh.screenVertices[triangle.b], mesh.screenVertices[triangle.c]]
        let minX = try #require(vertices.map(\.x).min())
        let maxX = try #require(vertices.map(\.x).max())
        #expect(maxX - minX <= 10.000_001)
    }
    #expect(mesh.colors.allSatisfy { $0.opacity == 0.35 })
    #expect(mesh.screenVertices.contains { $0.x == 50 && $0.y == 20 })
}

@Test func curveAlongTheViewingRayShowsItsNearestVisibleColor() throws {
    let red = try ribbonColor([255, 0, 0]), blue = try ribbonColor([0, 0, 255])
    let mesh = try NativeCurveRibbons.make(segments: [[.init(x: 0, y: 0, z: -8), .init(x: 0, y: 0, z: -2)]],
        colors: [[red, blue]], lineWidth: 3, viewport: PlotBounds2D(xMin: 0, xMax: 100, yMin: 0, yMax: 100),
        depthRange: 0.1...10, orthographic: false, cameraDepth: { -$0.z }, project: { point in
            .init(x: 50, y: 50, z: (-point.z - 0.1) / 9.9)
        })
    #expect(mesh.triangles.count == 20)
    #expect(mesh.colors.allSatisfy { $0.blue == 1 && $0.red == 0 })
}

@Test func acuteCurveTurnsHaveBoundedJoinsAndInvalidWidthsFailExplicitly() throws {
    let color = try ribbonColor([0, 0, 0])
    let points = [Point3D(x: 10, y: 50, z: -2), Point3D(x: 50, y: 50, z: -2), Point3D(x: 10, y: 50.001, z: -2)]
    let palette = Array(repeating: color, count: 3)
    let viewport = PlotBounds2D(xMin: 0, xMax: 100, yMin: 0, yMax: 100)
    let mesh = try NativeCurveRibbons.make(segments: [points], colors: [palette], lineWidth: 8, viewport: viewport,
        depthRange: 0.1...10, orthographic: true, cameraDepth: { -$0.z }, project: { .init(x: $0.x, y: $0.y, z: 0.5) })
    #expect(mesh.screenVertices.allSatisfy { $0.isFinite && abs($0.x) < 100 && abs($0.y) < 100 })
    #expect(throws: (any Error).self) {
        try NativeCurveRibbons.make(segments: [points], colors: [palette], lineWidth: .infinity, viewport: viewport,
            depthRange: 0.1...10, orthographic: true, cameraDepth: { -$0.z }, project: { $0 })
    }
}

#if os(macOS)
import AppKit
import SceneKit
import Metal
import XCTest

final class NativeCurveRibbonRenderingTests: XCTestCase {
    @MainActor func testNativeProjectionKeepsWidthAfterCameraMotionAndResize() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("A Metal device is required for the native ribbon fixture") }
        let color = try ribbonColor([0, 0, 0])
        let source = NativeSpaceCurveSource(id: UUID(), title: "width fixture",
            segments: [[.init(x: -0.75, y: 0, z: 0), .init(x: 0.75, y: 0, z: 0)]],
            colors: [[color, color]], lineWidth: 7)
        for size in [CGSize(width: 240, height: 180), CGSize(width: 640, height: 480)] {
            for position in [SCNVector3(0, 0, 4), SCNVector3(2, 1, 6), SCNVector3(0.2, 0.3, 2)] {
                let (renderer, scene) = makeRenderer(device: device, position: position)
                _ = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .none)
                let projection = try XCTUnwrap(NativeSceneProjection(renderer: renderer, logicalSize: size))
                let mesh = try projection.ribbon(for: source)
                XCTAssertEqual(mesh.screenVertices.count, 4)
                let material = NativeSceneColors.material(colors: mesh.colors)
                material.isDoubleSided = true
                let geometry = try XCTUnwrap(projection.geometry(mesh, material: material))
                scene.rootNode.addChildNode(SCNNode(geometry: geometry))
                let vertexSource = try XCTUnwrap(geometry.sources(for: .vertex).first)
                for index in [0, 2] {
                    let a = projection.project(try geometryVertex(vertexSource, at: index))
                    let b = projection.project(try geometryVertex(vertexSource, at: index + 1))
                    XCTAssertEqual(hypot(a.x - b.x, a.y - b.y), source.lineWidth, accuracy: 0.03)
                }
                let image = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .none)
                let cgImage = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
                XCTAssertGreaterThan(cgImage.width, 0)
                if position.x == 0, position.y == 0 {
                    let bitmap = NSBitmapImageRep(cgImage: cgImage)
                    let column = bitmap.pixelsWide / 2
                    var darkPixels = 0
                    for row in 0..<bitmap.pixelsHigh {
                        if let pixel = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.sRGB), pixel.redComponent < 0.5 { darkPixels += 1 }
                    }
                    let scale = Double(bitmap.pixelsHigh) / Double(size.height)
                    XCTAssertEqual(Double(darkPixels), source.lineWidth * scale, accuracy: 2)
                }
            }
        }
    }

    @MainActor private func geometryVertex(_ source: SCNGeometrySource, at index: Int) throws -> Point3D {
        guard source.usesFloatComponents, source.componentsPerVector >= 3,
              source.vectorCount > index, [4, 8].contains(source.bytesPerComponent) else {
            throw RibbonFixtureError.unexpectedVertexFormat
        }
        let components: [Double] = try source.data.withUnsafeBytes { bytes in
            try (0..<3).map { component in
                let offset = source.dataOffset + index * source.dataStride + component * source.bytesPerComponent
                guard offset >= 0, offset + source.bytesPerComponent <= bytes.count else { throw RibbonFixtureError.unexpectedVertexFormat }
                if source.bytesPerComponent == 4 { return Double(bytes.loadUnaligned(fromByteOffset: offset, as: Float.self)) }
                return bytes.loadUnaligned(fromByteOffset: offset, as: Double.self)
            }
        }
        return Point3D(x: components[0], y: components[1], z: components[2])
    }

    @MainActor func testNativeSceneRefreshesOnlyWhenItsProjectionChanges() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("A Metal device is required for the native ribbon fixture") }
        _ = NSApplication.shared
        let color = try ribbonColor([40, 140, 240], opacity: 0.5)
        let view = NativePlotSceneView(frame: CGRect(x: 0, y: 0, width: 320, height: 240),
            options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        defer { view.stopCurveUpdates() }
        let scene = SCNScene(), camera = SCNNode()
        camera.camera = SCNCamera(); camera.camera?.zNear = 0.01; camera.camera?.zFar = 100
        camera.position = SCNVector3(0, 0, 4); camera.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(camera)
        view.scene = scene; view.pointOfView = camera
        view.setCurves([NativeSpaceCurveSource(id: UUID(), title: "refresh fixture",
            segments: [[.init(x: -0.5, y: 0, z: 0), .init(x: 0.5, y: 0, z: 0)]], colors: [[color, color]], lineWidth: 9)])
        _ = view.snapshot()
        view.refreshCurveGeometry(force: true)
        let first = view.ribbonGeometryUpdates
        XCTAssertGreaterThan(first, 0)
        view.refreshCurveGeometry()
        XCTAssertEqual(view.ribbonGeometryUpdates, first)
        camera.position = SCNVector3(1, 1, 3); camera.look(at: SCNVector3Zero)
        _ = view.snapshot()
        view.refreshCurveGeometry()
        XCTAssertGreaterThan(view.ribbonGeometryUpdates, first)
        let moved = view.ribbonGeometryUpdates
        view.setFrameSize(CGSize(width: 640, height: 360))
        _ = view.snapshot()
        view.refreshCurveGeometry()
        XCTAssertGreaterThan(view.ribbonGeometryUpdates, moved)
    }

    @MainActor private func makeRenderer(device: any MTLDevice, position: SCNVector3) -> (SCNRenderer, SCNScene) {
        let scene = SCNScene()
        scene.background.contents = NSColor.white
        let camera = SCNNode()
        camera.camera = SCNCamera(); camera.camera?.fieldOfView = 48
        camera.camera?.zNear = 0.01; camera.camera?.zFar = 100
        camera.position = position; camera.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene; renderer.pointOfView = camera
        return (renderer, scene)
    }
}
private enum RibbonFixtureError: Error { case unexpectedVertexFormat }
#endif
