import Foundation
import XCTest
import AxiomMath
import AxiomPlot
import AxiomDocument
import AxiomAutomation
@testable import AxiomApp

private func primitiveSeries(_ sources: [String]) throws -> PlotSeries<SpatialPrimitiveRenderResult> {
    let engine = MathEngine()
    let members = try sources.enumerated().map { index, source -> PlotSeriesMember<SpatialPrimitiveRenderResult> in
        let primitive = try XCTUnwrap(engine.evaluate(source).spatialValue)
        let geometry = try SpatialPrimitiveGeometry.render(primitive, options: .init(sphereResolution: 8))
        return .init(path: sources.count == 1 ? [] : [index + 1], geometry: geometry)
    }
    return PlotSeries(isList: sources.count != 1, members: members, evaluationCount: sources.count)
}

final class NativePrimitivePlotTests: XCTestCase {
    func testPlanarPrimitivePaletteKeepsBoundaryFillAndFollowingObjectsInOrder() throws {
        let series = try primitiveSeries(["triangle((0,0),(3,0),(0,3))", "segment((4,0),(5,0))", "segment((8,8),(8,8))"])
        let expression = "[" + (0..<8).map { "rgb(\($0 * 30),0,0)" }.joined(separator: ",") + "]"
        let presentation = try NativePrimitivePlotColors.twoDimensional(series, style: .init(opacity: 0.35, colorExpression: expression), document: .init())
        XCTAssertEqual(presentation.visibleMembers.map(\.path), [[1], [2], [3]])
        let triangle = presentation.visibleMembers[0]
        XCTAssertEqual(triangle.colors.groups.map(\.count), [4])
        XCTAssertEqual(triangle.colors.additional.count, 1)
        XCTAssertEqual(triangle.colors.groups[0][3].red, 90.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(triangle.colors.additional[0].red, 120.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(presentation.visibleMembers[1].colors.groups[0][0].red, 150.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(presentation.visibleMembers[2].colors.groups[0][0].red, 210.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(triangle.colors.additional[0].opacity, 0.35)
        let dot = presentation.visibleMembers[2]
        let drawing = try NativePlotColors.drawing2D(dot.geometry.boundary, colors: dot.colors, bounds: .init())
        XCTAssertEqual(drawing.dots.count, 1)
        XCTAssertTrue(drawing.groups.isEmpty && dot.geometry.polygons.isEmpty)
        XCTAssertNil(dot.geometry.boundary.parameters)
        XCTAssertTrue(presentation.diagnostics.contains { $0.contains("[3]") })
    }

    func testClippingPrimitiveFillDoesNotChangeItsOriginalCenterColor() throws {
        let series = try primitiveSeries(["triangle((0,0),(9,0),(0,9))"])
        let member = try XCTUnwrap(NativePrimitivePlotColors.twoDimensional(series,
            style: .init(colorExpression: "rgb(30*x,40*y,0)"), document: .init()).visibleMembers.first)
        let original = try XCTUnwrap(member.geometry.polygons.first)
        let clipped = try PlotRendering.clipPolygon(original, bounds: .init(xMin: 0, xMax: 1, yMin: 0, yMax: 1))
        XCTAssertEqual(clipped.count, 4)
        XCTAssertTrue(clipped.allSatisfy { $0.isFinite && (0...1).contains($0.x) && (0...1).contains($0.y) })
        // The original triangle centroid is (3,3), not the clipped square's
        // center. Viewport movement must not alter an object's sample palette.
        XCTAssertEqual(member.colors.additional[0].red, 90.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(member.colors.additional[0].green, 120.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(member.geometry.polygons[0], original)
    }

    func testSpatialPrimitivePaletteIsPartitionedOnlyAfterWholeFamilyEvaluation() throws {
        let series = try primitiveSeries(["triangle((0,0,0),(1,0,0),(0,1,0))", "triangle((0,0,1),(1,0,1),(0,1,1))"])
        let expression = "[" + (0..<14).map { "rgb(\($0 * 15),0,0)" }.joined(separator: ",") + "]"
        let presentation = try NativePrimitivePlotColors.threeDimensional(series, style: .init(opacity: 0.6, colorExpression: expression), document: .init())
        XCTAssertEqual(presentation.visibleMembers.map(\.path), [[1], [2]])
        for (index, member) in presentation.visibleMembers.enumerated() {
            let curve = try XCTUnwrap(member.curve), mesh = try XCTUnwrap(member.mesh)
            let curveColors = try XCTUnwrap(member.curveColors), meshColors = try XCTUnwrap(member.meshColors)
            XCTAssertEqual(curveColors.groups.map(\.count), [4])
            XCTAssertEqual(meshColors.groups.map(\.count), [3])
            XCTAssertEqual(mesh.triangles, [Triangle3D(a: 0, b: 1, c: 2)])
            XCTAssertEqual(curve.segments[0], mesh.vertices + [mesh.vertices[0]])
            XCTAssertEqual(curveColors.groups[0][0].red, Double(index * 7 * 15) / 255, accuracy: 1e-14)
            XCTAssertEqual(meshColors.groups[0][0].red, Double((index * 7 + 4) * 15) / 255, accuracy: 1e-14)
            XCTAssertTrue(meshColors.groups[0].allSatisfy { $0.opacity == 0.6 })
            XCTAssertNil(curve.parameters); XCTAssertNil(mesh.parameters)
        }
    }

    func testObjectColorCoversBothTrianglePartsAndSphereDegeneracyStaysAPoint() throws {
        let series = try primitiveSeries(["triangle((0,0,0),(1,0,0),(0,1,0))", "sphere((2,3,4),0)"])
        let presentation = try NativePrimitivePlotColors.threeDimensional(series,
            style: .init(colorExpression: "[rgb(255,0,0),rgb(0,0,255)]", colorScope: .objects), document: .init())
        let triangle = presentation.visibleMembers[0], point = presentation.visibleMembers[1]
        XCTAssertTrue(try XCTUnwrap(triangle.curveColors).groups.flatMap { $0 }.allSatisfy { $0.red == 1 && $0.blue == 0 })
        XCTAssertTrue(try XCTUnwrap(triangle.meshColors).groups.flatMap { $0 }.allSatisfy { $0.red == 1 && $0.blue == 0 })
        XCTAssertEqual(try XCTUnwrap(point.curve).segments, [[Point3D(x: 2, y: 3, z: 4)]])
        XCTAssertNil(point.mesh); XCTAssertNil(point.meshColors)
        XCTAssertEqual(try XCTUnwrap(point.curveColors).groups[0][0].blue, 1)
        XCTAssertNil(point.curve?.parameters)
    }
}

#if os(macOS)
import AppKit
import SceneKit
import Metal

final class NativePrimitiveSceneTests: XCTestCase {
    @MainActor func testOnePrimitiveRetainsItsMeshAndRibbonInARealMetalScene() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("A Metal device is required for the native primitive fixture") }
        _ = NSApplication.shared
        let series = try primitiveSeries(["triangle((-0.6,-0.5,0),(0.6,-0.5,0),(0,0.5,0))"])
        let style = BlockStyle(lineWidth: 7, colorExpression: "[rgb(255,0,0),rgb(255,0,0),rgb(255,0,0),rgb(255,0,0),rgb(0,0,255),rgb(0,0,255),rgb(0,0,255)]")
        let member = try XCTUnwrap(NativePrimitivePlotColors.threeDimensional(series, style: style, document: .init()).visibleMembers.first)
        let mesh = try XCTUnwrap(member.mesh), meshColors = try XCTUnwrap(member.meshColors)
        let curve = try XCTUnwrap(member.curve), curveColors = try XCTUnwrap(member.curveColors)
        let view = NativePlotSceneView(frame: NSRect(x: 0, y: 0, width: 240, height: 240),
            options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        defer { view.stopCurveUpdates() }
        let scene = SCNScene(), camera = SCNNode()
        scene.background.contents = NSColor.white
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.01; camera.camera?.zFar = 100
        camera.position = SCNVector3(0, 2, 3)
        camera.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(camera)
        let light = SCNNode()
        light.light = SCNLight(); light.light?.type = .ambient; light.light?.intensity = 1000
        scene.rootNode.addChildNode(light)
        let surface = SCNNode(geometry: NativeMeshGeometry.make(mesh, colors: meshColors.groups[0]))
        surface.name = "fixture-surface"
        scene.rootNode.addChildNode(surface)
        view.scene = scene; view.pointOfView = camera
        view.setCurves([NativeSpaceCurveSource(id: UUID(), title: "triangle boundary",
            segments: curve.segments.map { $0.map { Point3D(x: $0.x, y: $0.z, z: -$0.y) } },
            colors: curveColors.groups, lineWidth: style.lineWidth, path: member.path)])
        _ = view.snapshot()
        view.refreshCurveGeometry(force: true)
        let ribbons = scene.rootNode.childNodes.filter { $0.name == "curve-ribbon" }
        XCTAssertEqual(ribbons.count, 1)
        XCTAssertEqual(scene.rootNode.childNodes.filter { $0.name == "fixture-surface" }.count, 1)
        let face = try XCTUnwrap(surface.geometry), outline = try XCTUnwrap(ribbons.first?.geometry)
        XCTAssertEqual(face.elements.first?.primitiveCount, 1)
        XCTAssertEqual(face.sources(for: .vertex).first?.vectorCount, 3)
        XCTAssertEqual(face.sources(for: .color).first?.vectorCount, 3)
        XCTAssertGreaterThan(try XCTUnwrap(outline.elements.first).primitiveCount, 0)
        XCTAssertNotEqual(face.sources(for: .color).first?.data, outline.sources(for: .color).first?.data)
        let image = view.snapshot()
        let cgImage = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        var filledPixels = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 3) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 3) {
                if let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                   pixel.blueComponent > pixel.redComponent + 0.05 { filledPixels += 1 }
            }
        }
        XCTAssertGreaterThan(filledPixels, 10, "The primitive's actual blue filled face must be visible, not only its red boundary.")
    }
}
#endif
