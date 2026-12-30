import Foundation
import XCTest
import AxiomMath
import AxiomPlot
import AxiomDocument
@testable import AxiomApp

final class NativePlotSeriesTests: XCTestCase {
    private func twoCurves() -> PlotSeries<Curve2D> {
        let first = Curve2D(segments: [[.init(x: 0, y: 0), .init(x: 1, y: 1)]])
        let second = Curve2D(segments: [[.init(x: 0, y: 0), .init(x: 1, y: 2)]])
        return PlotSeries(isList: true, members: [.init(path: [1], geometry: first), .init(path: [2], geometry: second)], evaluationCount: 4)
    }

    func testObjectColorsApplyToWholeCurvesWithoutConnectingTheirMembers() throws {
        let series = twoCurves()
        let style = BlockStyle(opacity: 0.4, colorExpression: "[rgb(255,0,0),rgb(0,0,255)]", colorScope: .objects)
        let rendered = try NativePlotSeriesColors.curve2D(series, style: style, document: .init())
        XCTAssertEqual(rendered.visibleMembers.map(\.path), [[1], [2]])
        XCTAssertTrue(rendered.visibleMembers[0].colors.groups[0].allSatisfy { $0.red == 1 && $0.blue == 0 && $0.opacity == 0.4 })
        XCTAssertTrue(rendered.visibleMembers[1].colors.groups[0].allSatisfy { $0.red == 0 && $0.blue == 1 && $0.opacity == 0.4 })
        for (index, member) in rendered.visibleMembers.enumerated() {
            let drawing = try NativePlotColors.drawing2D(member.geometry, colors: member.colors, bounds: .init())
            XCTAssertEqual(drawing.groups.count, 1)
            XCTAssertEqual(drawing.groups[0].count, 1)
            XCTAssertEqual(drawing.groups[0][0].end.y, Double(index + 1))
        }
        var sampleStyle = style
        sampleStyle.colorScope = .samples
        XCTAssertThrowsError(try NativePlotSeriesColors.curve2D(series, style: sampleStyle, document: .init()))
    }

    func testSamplePaletteUsesAllMembersOriginalVertexOrder() throws {
        let first = Curve2D(segments: [[.init(x: 0, y: 0), .init(x: 1, y: 1)], []])
        let second = Curve2D(segments: [[.init(x: 2, y: 0)], [.init(x: 3, y: 1), .init(x: 4, y: 2)]])
        let series = PlotSeries(isList: true, members: [.init(path: [1], geometry: first), .init(path: [2], geometry: second)], evaluationCount: 5)
        let style = BlockStyle(colorExpression: "[rgb(255,0,0),rgb(0,255,0),rgb(0,0,255),rgb(255,255,0),rgb(0,255,255)]")
        let result = try NativePlotSeriesColors.curve2D(series, style: style, document: .init())
        XCTAssertEqual(result.visibleMembers[0].colors.groups.map(\.count), [2, 0])
        XCTAssertEqual(result.visibleMembers[1].colors.groups.map(\.count), [1, 2])
        XCTAssertEqual(result.visibleMembers[0].colors.groups[0][1].green, 1)
        XCTAssertEqual(result.visibleMembers[1].colors.groups[0][0].blue, 1)
        XCTAssertEqual(result.visibleMembers[1].colors.groups[1][0].red, 1)
        XCTAssertEqual(result.visibleMembers[1].colors.groups[1][1].red, 0)
        XCTAssertEqual(result.visibleMembers[1].colors.groups[1][1].green, 1)
    }

    func testAbsentAndColorHiddenMembersNeverRenumberTheNextObject() throws {
        let absent = PlotSeriesMember<Curve2D>(path: [1], diagnostics: ["No finite samples in the requested viewport."])
        let curve = Curve2D(segments: [[.init(x: 0, y: 0), .init(x: 1, y: 1)]])
        let series = PlotSeries(isList: true, members: [absent, .init(path: [2], geometry: curve), .init(path: [3], geometry: curve)], evaluationCount: 4)
        let style = BlockStyle(colorExpression: "[rgb(255,0,0),rgb(0,0,255)]", colorScope: .objects)
        let rendered = try NativePlotSeriesColors.curve2D(series, style: style, document: .init())
        XCTAssertEqual(rendered.visibleMembers.map(\.path), [[2]])
        XCTAssertTrue(rendered.visibleMembers[0].colors.groups[0].allSatisfy { $0.blue == 1 && $0.red == 0 })
        XCTAssertTrue(rendered.diagnostics.contains { $0.contains("[1]") })
        XCTAssertTrue(rendered.diagnostics.contains { $0.contains("[3]") })
        XCTAssertEqual(series.members.map(\.path), [[1], [2], [3]])
        XCTAssertNotNil(series.members[2].geometry)
    }

    func testFamilyColorsRetainOriginalParametersAtCoincidentCoordinates() throws {
        let points = [Point2D(x: 1, y: 2), Point2D(x: 1, y: 2)]
        let first = Curve2D(segments: [points], parameters: [[.curve(t: 1), .curve(t: 2)]])
        let second = Curve2D(segments: [points], parameters: [[.curve(t: 10), .curve(t: 20)]])
        let series = PlotSeries(isList: true, members: [.init(path: [1], geometry: first), .init(path: [2], geometry: second)], evaluationCount: 4)
        var document = WorkspaceDocument()
        document.variables["t"] = 999
        let rendered = try NativePlotSeriesColors.curve2D(series, style: BlockStyle(colorExpression: "rgb(10*t,x,y)"), document: document)
        XCTAssertEqual(rendered.visibleMembers[0].colors.groups[0][0].red, 10.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(rendered.visibleMembers[1].colors.groups[0][0].red, 100.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(rendered.visibleMembers[1].colors.groups[0][1].red, 200.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(rendered.visibleMembers[1].geometry.parameters, second.parameters)
    }

    func testRegionColorGroupingKeepsEachBoundaryBeforeItsOwnInterior() throws {
        func region(_ offset: Double) -> Region2D {
            Region2D(polygons: [[.init(x: offset, y: 0), .init(x: offset + 3, y: 0), .init(x: offset, y: 3)]],
                boundary: Curve2D(segments: [[.init(x: offset, y: 0), .init(x: offset + 1, y: 0)]]), evaluationCount: 3)
        }
        let series = PlotSeries(isList: true, members: [.init(path: [1], geometry: region(0)), .init(path: [2], geometry: region(10))], evaluationCount: 6)
        let result = try NativePlotSeriesColors.region2D(series, style: BlockStyle(colorExpression: "rgb(x,y,0)"), document: .init())
        XCTAssertEqual(result.visibleMembers[0].colors.additional[0].red, 1.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(result.visibleMembers[1].colors.groups[0][0].red, 10.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(result.visibleMembers[1].colors.additional[0].red, 11.0 / 255, accuracy: 1e-14)
        XCTAssertEqual(result.visibleMembers[1].colors.additional[0].green, 1.0 / 255, accuracy: 1e-14)
    }

    func testSurfaceMembersKeepSeparateLocalTrianglesAndParameterColors() throws {
        func mesh(_ z: Double) -> Mesh3D {
            Mesh3D(vertices: [.init(x: 0, y: 0, z: z), .init(x: 1, y: 0, z: z), .init(x: 0, y: 1, z: z)],
                normals: [], triangles: [.init(a: 0, b: 1, c: 2)],
                parameters: [.surface(u: 1, v: 2), .surface(u: 3, v: 4), .surface(u: 5, v: 6)])
        }
        let series = PlotSeries(isList: true, members: [.init(path: [1], geometry: mesh(10)), .init(path: [2], geometry: mesh(20))], evaluationCount: 6)
        let result = try NativePlotSeriesColors.mesh3D(series, style: BlockStyle(colorExpression: "rgb(z,10*u,10*v)"), document: .init())
        for (index, member) in result.visibleMembers.enumerated() {
            XCTAssertEqual(member.geometry.vertices.count, 3)
            XCTAssertEqual(member.geometry.triangles.count, 1)
            let triangle = member.geometry.triangles[0]
            XCTAssertEqual([triangle.a, triangle.b, triangle.c], [0, 1, 2])
            XCTAssertTrue(member.geometry.vertices.allSatisfy { $0.z == Double((index + 1) * 10) })
            XCTAssertEqual(member.colors.groups[0][2].green, 50.0 / 255, accuracy: 1e-14)
            XCTAssertEqual(member.colors.groups[0][2].blue, 60.0 / 255, accuracy: 1e-14)
        }
    }

    func testStableIdentitySeparatesScalarListMembersAndDifferentBlocks() {
        let block = UUID()
        let ids = [NativePlotMemberID(blockID: block), .init(blockID: block, path: [1]),
                   .init(blockID: block, path: [2]), .init(blockID: UUID(), path: [1])]
        XCTAssertEqual(Set(ids).count, 4)
        XCTAssertEqual(ids[1], NativePlotMemberID(blockID: block, path: [1]))
        XCTAssertEqual(ids[1].label(title: "Curve"), "Curve · 分量 [1]")
    }
}

#if os(macOS)
import AppKit
import SceneKit
import Metal

final class NativePlotSeriesSceneTests: XCTestCase {
    @MainActor func testCurvesFromOneBlockKeepDistinctSceneNodesAfterCameraChanges() throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("A Metal device is required for the native multi-curve fixture")
        }
        _ = NSApplication.shared
        let first = Curve3D(segments: [[.init(x: -0.6, y: -0.25, z: 0), .init(x: 0.6, y: -0.25, z: 0)]], evaluationCount: 2)
        let second = Curve3D(segments: [[.init(x: -0.6, y: 0.25, z: 0), .init(x: 0.6, y: 0.25, z: 0)]], evaluationCount: 2)
        let series = PlotSeries(isList: true, members: [.init(path: [1], geometry: first), .init(path: [2], geometry: second)], evaluationCount: 4)
        let style = BlockStyle(colorExpression: "[rgb(255,0,0),rgb(0,0,255)]", colorScope: .objects)
        let members = try NativePlotSeriesColors.curve3D(series, style: style, document: .init()).visibleMembers
        let view = NativePlotSceneView(frame: NSRect(x: 0, y: 0, width: 320, height: 240),
            options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        defer { view.stopCurveUpdates() }
        let scene = SCNScene(), camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.01
        camera.camera?.zFar = 100
        camera.position = SCNVector3(0, 0, 4)
        camera.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(camera)
        view.scene = scene
        view.pointOfView = camera
        let blockID = UUID()
        view.setCurves(members.map { member in
            NativeSpaceCurveSource(id: blockID, title: "member", segments: member.geometry.segments,
                colors: member.colors.groups, lineWidth: 7, path: member.path)
        })
        for position in [SCNVector3(0, 0, 4), SCNVector3(1, 1, 3)] {
            camera.position = position
            camera.look(at: SCNVector3Zero)
            if position.x != 0 { view.setFrameSize(NSSize(width: 480, height: 320)) }
            _ = view.snapshot()
            view.refreshCurveGeometry(force: true)
            let nodes = scene.rootNode.childNodes.filter { $0.name == "curve-ribbon" }
            XCTAssertEqual(nodes.count, 2)
            let buffers = try nodes.map { node -> Data in
                let geometry = try XCTUnwrap(node.geometry)
                XCTAssertEqual(geometry.elements.count, 1)
                let colors = try XCTUnwrap(geometry.sources(for: .color).first)
                return colors.data
            }
            XCTAssertEqual(Set(buffers).count, 2)
        }
    }
}
#endif
