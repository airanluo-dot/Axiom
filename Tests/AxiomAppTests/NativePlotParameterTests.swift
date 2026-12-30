import Foundation
import XCTest
import AxiomMath
import AxiomPlot
import AxiomDocument
@testable import AxiomApp

final class NativePlotParameterTests: XCTestCase {
    func testParametricColorsKeepRepeatedPositionsAndSegmentTopology() throws {
        let point = Point2D(x: 1, y: 2)
        let parameters: [[PlotSampleParameters]] = [[.curve(t: 0), .curve(t: 1)], [], [.curve(t: 10)]]
        let curve = Curve2D(segments: [[point, point], [], [point]], parameters: parameters)
        var document = WorkspaceDocument()
        document.variables["t"] = 999
        let colors = try NativePlotColors.curve2D(curve,
            style: BlockStyle(opacity: 0.4, colorExpression: "rgb(10*t+x,y,0)"), document: document)
        XCTAssertEqual(colors.groups.map(\.count), [2, 0, 1])
        let palette = colors.groups.flatMap { $0 }
        for (index, component) in [1.0, 11, 101].enumerated() {
            XCTAssertEqual(palette[index].red, component / 255, accuracy: 1e-14)
            XCTAssertEqual(palette[index].green, 2.0 / 255, accuracy: 1e-14)
            XCTAssertEqual(palette[index].opacity, 0.4)
        }
        let drawing = try NativePlotColors.drawing2D(curve, colors: colors, bounds: .init())
        XCTAssertTrue(drawing.groups.isEmpty)
        XCTAssertEqual(drawing.dots.map(\.point), [point, point, point])
        XCTAssertEqual(drawing.dots.map(\.color), palette)
        XCTAssertEqual(curve.parameters, parameters)
    }

    func testClippingInterpolatesOriginalParameterColors() throws {
        let curve = Curve2D(segments: [[.init(x: -2, y: 0), .init(x: 2, y: 0)]],
                            parameters: [[.curve(t: 10), .curve(t: 20)]])
        let colors = try NativePlotColors.curve2D(curve,
            style: BlockStyle(opacity: 0.35, colorExpression: "rgb(t,0,0)"), document: .init())
        let bounds = PlotBounds2D(xMin: -1, xMax: 1, yMin: -1, yMax: 1)
        let drawing = try NativePlotColors.drawing2D(curve, colors: colors, bounds: bounds)
        let edge = try XCTUnwrap(drawing.groups.first?.first)
        XCTAssertEqual(edge.start, Point2D(x: -1, y: 0))
        XCTAssertEqual(edge.end, Point2D(x: 1, y: 0))
        XCTAssertEqual(edge.first.red, 12.5 / 255, accuracy: 1e-14)
        XCTAssertEqual(edge.second.red, 17.5 / 255, accuracy: 1e-14)
        XCTAssertEqual(edge.first.opacity, 0.35)
        XCTAssertEqual(edge.second.opacity, 0.35)
    }

    func testPolarColorRetainsAngleUnitAndSignedRadius() throws {
        let inputs: [(PlotAngleUnit, Double)] = [(.degrees, 180), (.radians, .pi)]
        for (unit, theta) in inputs {
            var document = WorkspaceDocument()
            document.settings.angleMode = unit.rawValue
            let curve = Curve2D(segments: [[.init(x: 2, y: 0)]],
                parameters: [[.polar(theta: theta, radius: -2, angleUnit: unit)]])
            let result = try NativePlotColors.curve2D(curve,
                style: BlockStyle(colorExpression: "rgb(theta,100+20*r,x+20)"), document: document)
            let color = try XCTUnwrap(result.groups.first?.first)
            XCTAssertEqual(color.red, theta / 255, accuracy: 1e-14)
            XCTAssertEqual(color.green, 60.0 / 255, accuracy: 1e-14)
            XCTAssertEqual(color.blue, 22.0 / 255, accuracy: 1e-14)
        }
    }

    func testSurfaceColorsUseTrueUVAlongsideOriginalXYZ() throws {
        let points = [Point3D(x: 200, y: 100, z: 50), .init(x: 80, y: 60, z: 40), .init(x: 30, y: 50, z: 20)]
        let mesh = Mesh3D(vertices: points, normals: [], triangles: [.init(a: 0, b: 1, c: 2)],
            parameters: [.surface(u: 1, v: 2), .surface(u: 3, v: 4), .surface(u: 5, v: 6)])
        let style = BlockStyle(colorExpression: "rgb(x+10*u,y+5*v,z)")
        let colors = try NativePlotColors.mesh3D(mesh, style: style, document: .init())
        XCTAssertEqual(colors.groups[0].map(\.red), [210.0 / 255, 110.0 / 255, 80.0 / 255])
        XCTAssertEqual(colors.groups[0].map(\.green), [110.0 / 255, 80.0 / 255, 80.0 / 255])
        XCTAssertEqual(colors.groups[0].map(\.blue), [50.0 / 255, 40.0 / 255, 20.0 / 255])
        // An interior volume sample is not a sample of the boundary's u/v map.
        XCTAssertThrowsError(try NativePlotColors.mesh3D(mesh, interior: [.init(x: 0, y: 0, z: 0)],
            style: style, document: .init()))
    }

    func testMissingAndMalformedProvenanceNeverCreatesBindings() throws {
        let curve = Curve3D(segments: [[.init(x: 0, y: 0, z: 0)]], evaluationCount: 1)
        let style = BlockStyle(colorExpression: "rgb(t,0,0)")
        XCTAssertThrowsError(try NativePlotColors.curve3D(curve, style: style, document: .init()))
        var document = WorkspaceDocument()
        document.variables["t"] = 10
        let global = try NativePlotColors.curve3D(curve, style: style, document: document)
        XCTAssertEqual(global.groups[0][0].red, 10.0 / 255, accuracy: 1e-14)
        let malformed = Curve2D(segments: [[.init(x: 0, y: 0)]], parameters: [[]])
        XCTAssertThrowsError(try NativePlotColors.curve2D(malformed, style: .init(), document: .init()))
        let nonfinite = Curve2D(segments: [[.init(x: 0, y: 0)]], parameters: [[.curve(t: .nan)]])
        XCTAssertThrowsError(try NativePlotColors.curve2D(nonfinite, style: .init(), document: .init()))
    }

    func testConstantSpaceCurveKeepsDistinctColorsInParameterOrder() throws {
        let points = Array(repeating: Point3D(x: 0, y: 0, z: -2), count: 3)
        let curve = Curve3D(segments: [points], evaluationCount: 3,
                           parameters: [[.curve(t: 0), .curve(t: 0.5), .curve(t: 1)]])
        let colors = try NativePlotColors.curve3D(curve,
            style: BlockStyle(opacity: 0.4, colorExpression: "rgb(255*t,0,0)"), document: .init())
        let mesh = try NativeCurveRibbons.make(segments: curve.segments, colors: colors.groups, lineWidth: 4,
            viewport: .init(xMin: 0, xMax: 100, yMin: 0, yMax: 100), depthRange: 0.1...10,
            orthographic: true, cameraDepth: { -$0.z }, project: { _ in .init(x: 50, y: 50, z: 0.5) })
        XCTAssertEqual(mesh.triangles.count, 60)
        XCTAssertEqual(mesh.screenVertices.count, 63)
        for sample in 0..<3 {
            let slice = mesh.colors[(sample * 21)..<((sample + 1) * 21)]
            XCTAssertTrue(slice.allSatisfy { $0 == colors.groups[0][sample] })
        }
    }
}

#if os(macOS)
import AppKit
import SceneKit
import Metal
import ImageIO
import UniformTypeIdentifiers

final class NativeParameterRenderingTests: XCTestCase {
    @MainActor func testDisplayNormalizationRetainsSurfaceParameters() throws {
        let points = [Point3D(x: 200, y: 100, z: 50), .init(x: 80, y: 60, z: 40), .init(x: 30, y: 50, z: 20)]
        let parameters: [PlotSampleParameters] = [.surface(u: 1, v: 2), .surface(u: 3, v: 4), .surface(u: 5, v: 6)]
        let mesh = Mesh3D(vertices: points, normals: [], triangles: [.init(a: 0, b: 1, c: 2)], parameters: parameters)
        let space = try PlotCoordinateSpace3D(settings: WorkspaceSettings())
        let transformed = try space.mesh(mesh)
        XCTAssertNotEqual(transformed.vertices, points)
        XCTAssertEqual(transformed.parameters, parameters)
        XCTAssertEqual(mesh.vertices, points)
        try transformed.validateParameters()
    }

    /// Uses the real SceneKit/Metal renderer, including equal-depth primitives.
    /// Ordered parametric samples must not collapse to their first color.
    @MainActor func testCoincidentPointsPaintTheirColorsInParameterOrder() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("A Metal device is required for the native parameter color fixture")
        }
        let points = Array(repeating: Point3D(x: 0, y: 0, z: 0), count: 3)
        let curve = Curve3D(segments: [points], evaluationCount: 3,
            parameters: [[.curve(t: 0), .curve(t: 0.5), .curve(t: 1)]])
        for opacity in [1.0, 0.5] {
            let mapping = try NativePlotColors.curve3D(curve,
                style: BlockStyle(opacity: opacity, colorExpression: "rgb(255*(1-t),0,255*t)"), document: .init())
            let scene = SCNScene()
            scene.background.contents = NSColor.white
            let camera = SCNNode()
            camera.camera = SCNCamera()
            camera.camera?.usesOrthographicProjection = true
            camera.camera?.orthographicScale = 1
            camera.camera?.zNear = 0.1
            camera.camera?.zFar = 10
            camera.position = SCNVector3(0, 0, 3)
            camera.look(at: SCNVector3Zero)
            scene.rootNode.addChildNode(camera)
            let renderer = SCNRenderer(device: device, options: nil)
            renderer.scene = scene
            renderer.pointOfView = camera
            let size = CGSize(width: 64, height: 64)
            _ = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .none)
            let projection = try XCTUnwrap(NativeSceneProjection(renderer: renderer, logicalSize: size))
            let source = NativeSpaceCurveSource(id: UUID(), title: "parameter colors", segments: [points],
                colors: mapping.groups, lineWidth: 6)
            let ribbons = try projection.ribbon(for: source)
            let material = NativeSceneColors.material(colors: ribbons.colors)
            material.isDoubleSided = true
            let geometry = try XCTUnwrap(projection.geometry(ribbons, material: material))
            scene.rootNode.addChildNode(SCNNode(geometry: geometry))
            let image = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .none)
            let cgImage = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
            // Read in an explicitly tagged sRGB destination. AppKit's
            // colorAt/NSColor bridge can reinterpret a snapshot's samples as
            // Generic RGB; doing another .usingColorSpace(.sRGB) then measures
            // that reinterpretation instead of the renderer's actual pixels.
            let rgba = try parameterFixtureSRGBPixel(cgImage)
            var linear = [1.0, 1.0, 1.0]
            for color in mapping.groups[0] {
                let channels = color.linearRGBA()
                for component in 0..<3 {
                    linear[component] = Double(channels[component]) * color.opacity + linear[component] * (1 - color.opacity)
                }
            }
            let expected = linear.map { channel in
                channel <= 0.0031308 ? channel * 12.92 : 1.055 * pow(channel, 1 / 2.4) - 0.055
            }
            try retainParameterFixture(image: cgImage, renderer: renderer, opacity: opacity,
                                       expected: expected, sRGBPixel: rgba)
            XCTAssertEqual(Double(rgba[0]) / 255, expected[0], accuracy: 0.035)
            XCTAssertEqual(Double(rgba[1]) / 255, expected[1], accuracy: 0.035)
            XCTAssertEqual(Double(rgba[2]) / 255, expected[2], accuracy: 0.035)
        }
    }
}

private func parameterFixtureSRGBPixel(_ image: CGImage) throws -> [UInt8] {
    let width = image.width, height = image.height
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    try bytes.withUnsafeMutableBytes { buffer in
        let flags = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: flags))
        context.interpolationQuality = .none
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
    }
    let offset = ((height / 2) * width + width / 2) * 4
    return Array(bytes[offset..<(offset + 4)])
}

@MainActor private func retainParameterFixture(image: CGImage, renderer: SCNRenderer, opacity: Double,
                                               expected: [Double], sRGBPixel: [UInt8]) throws {
    guard let path = ProcessInfo.processInfo.environment["AXIOM_RENDER_FIXTURE_OUTPUT"], !path.isEmpty else { return }
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let name = opacity == 1 ? "coincident-parameter-opaque" : "coincident-parameter-translucent"
    let bitmap = NSBitmapImageRep(cgImage: image)
    let color = bitmap.colorAt(x: image.width / 2, y: image.height / 2)?.usingColorSpace(.sRGB)
    var originalSamples = [Int](repeating: 0, count: bitmap.samplesPerPixel)
    originalSamples.withUnsafeMutableBufferPointer { buffer in
        if let address = buffer.baseAddress { bitmap.getPixel(address, atX: image.width / 2, y: image.height / 2) }
    }
    struct Evidence: Encodable {
        let opacity: Double
        let expectedSRGB: [Double]
        let convertedSRGBRGBA8: [UInt8]
        let originalBitmapSamples: [Int]
        let legacyAppKitSRGB: [Double]?
        let imageColorSpace: String
        let bitmapColorSpace: String
        let rendererWorkingColorSpace: String
        let imageWidth: Int
        let imageHeight: Int
        let sourceBitsPerComponent: Int
        let sourceBitsPerPixel: Int
    }
    let evidence = Evidence(opacity: opacity, expectedSRGB: expected, convertedSRGBRGBA8: sRGBPixel,
        originalBitmapSamples: originalSamples,
        legacyAppKitSRGB: color.map { [Double($0.redComponent), Double($0.greenComponent), Double($0.blueComponent), Double($0.alphaComponent)] },
        imageColorSpace: String(describing: image.colorSpace?.name),
        bitmapColorSpace: String(describing: bitmap.colorSpace),
        rendererWorkingColorSpace: String(describing: renderer.workingColorSpace.name),
        imageWidth: image.width, imageHeight: image.height,
        sourceBitsPerComponent: image.bitsPerComponent, sourceBitsPerPixel: image.bitsPerPixel)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(evidence).write(to: directory.appendingPathComponent(name + ".json"), options: .atomic)
    let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(directory.appendingPathComponent(name + ".png") as CFURL,
        UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
}
#endif
