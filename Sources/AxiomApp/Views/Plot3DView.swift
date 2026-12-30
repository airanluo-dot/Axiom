#if os(macOS)
import SwiftUI
import SceneKit
import AxiomDocument
import AxiomAutomation
import AxiomPlot

private struct RenderedMesh: Sendable {
    var block: MathBlock
    var mesh: Mesh3D
    var colors: NativePlotColorMapping
    var interior: [Point3D] = []
    var isRegion = false
    var strictBoundary = false
}

private struct PlotSnapshot3D: Sendable {
    var id = UUID()
    var meshes: [RenderedMesh] = []
    var curves: [RenderedSpaceCurve] = []
    var errors: [String] = []
    var space: PlotCoordinateSpace3D?
}

private struct RenderedSpaceCurve: Sendable {
    var block: MathBlock
    var segments: [[Point3D]]
    var colors: NativePlotColorMapping
}

private struct PlotCameraCommand {
    enum Kind { case left, right, up, down, nearer, farther }
    let id = UUID()
    let kind: Kind
}

struct Plot3DView: View {
    var workspace: WorkspaceDocument
    @State private var snapshot = PlotSnapshot3D()
    @State private var isRendering = false
    @State private var wireframe = false
    @State private var resetCamera = UUID()
    @State private var cameraCommand: PlotCameraCommand?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("拖动旋转 · 双指缩放 · 按住 Shift 平移").font(.callout).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if isRendering { ProgressView().controlSize(.small) }
                Toggle("线框", systemImage: "cube.transparent", isOn: $wireframe).toggleStyle(.button).controlSize(.small)
                Menu("相机", systemImage: "view.3d") {
                    Button("左转") { cameraCommand = PlotCameraCommand(kind: .left) }
                    Button("右转") { cameraCommand = PlotCameraCommand(kind: .right) }
                    Button("向上旋转") { cameraCommand = PlotCameraCommand(kind: .up) }
                    Button("向下旋转") { cameraCommand = PlotCameraCommand(kind: .down) }
                    Divider()
                    Button("拉近") { cameraCommand = PlotCameraCommand(kind: .nearer) }
                    Button("拉远") { cameraCommand = PlotCameraCommand(kind: .farther) }
                }.fixedSize()
                Button("重置相机", systemImage: "scope") { resetCamera = UUID() }.labelStyle(.iconOnly)
            }.padding(10)
            Divider()
            NativeSurfaceView(snapshot: snapshot, wireframe: wireframe, resetCamera: resetCamera, cameraCommand: cameraCommand)
                .focusable()
                .onKeyPress(.leftArrow) { cameraCommand = PlotCameraCommand(kind: .left); return .handled }
                .onKeyPress(.rightArrow) { cameraCommand = PlotCameraCommand(kind: .right); return .handled }
                .onKeyPress(.upArrow) { cameraCommand = PlotCameraCommand(kind: .up); return .handled }
                .onKeyPress(.downArrow) { cameraCommand = PlotCameraCommand(kind: .down); return .handled }
                .accessibilityLabel("三维数学图像")
                .accessibilityValue("\(snapshot.meshes.count) 个曲面，\(snapshot.curves.count) 条空间曲线，\(snapshot.meshes.reduce(0) { $0 + $1.mesh.triangles.count }) 个三角面")
                .accessibilityHint("方向键旋转，或使用相机菜单中的旋转与缩放命令。图形数据可通过 Agent 接口读取。")
                .overlay(alignment: .bottomLeading) {
                    if !snapshot.errors.isEmpty {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(snapshot.errors, id: \.self) { Text($0).font(.caption).textSelection(.enabled) }
                            }.padding(10)
                        }
                        .frame(maxHeight: 150)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8)).padding(10)
                    }
                }
        }
        .task(id: workspace.revision) { await render() }
    }

    private func render() async {
        isRendering = true
        let document = workspace
        let worker = Task.detached(priority: .userInitiated) {
            var result = PlotSnapshot3D()
            let settings = document.settings
            let bounds = PlotBounds3D(xMin: settings.xMin, xMax: settings.xMax,
                                       yMin: settings.yMin, yMax: settings.yMax,
                                       zMin: settings.zMin, zMax: settings.zMax)
            let space: PlotCoordinateSpace3D
            do { space = try PlotCoordinateSpace3D(settings: settings); result.space = space }
            catch { result.errors.append(error.localizedDescription); return result }
            for block in document.blocks where block.enabled && block.kind == .plot3D && !block.source.isEmpty {
                if Task.isCancelled { break }
                do {
                    var warnings: [String]
                    if block.plotKind == "curve" {
                        let curve = try WorkspacePlotter.curve3D(source: block.source, document: document, range: settings.xMin...settings.xMax)
                        let colors = try NativePlotColors.curve3D(curve, style: block.style, document: document)
                        result.curves.append(RenderedSpaceCurve(block: block,
                            segments: try curve.segments.map { try $0.map(space.point) }, colors: colors))
                        warnings = curve.warnings + colors.diagnostics
                    } else if let relation = WorkspacePlotter.relation(block.source), ["<", "<=", ">", ">="].contains(relation.op) {
                        let region = try WorkspacePlotter.region3D(source: block.source, document: document, bounds: bounds)
                        let colors = try NativePlotColors.mesh3D(region.boundary, interior: region.interiorSamples, style: block.style, document: document)
                        result.meshes.append(RenderedMesh(block: block, mesh: try space.mesh(region.boundary), colors: colors, interior: try region.interiorSamples.map(space.point),
                                                          isRegion: true, strictBoundary: relation.op == "<" || relation.op == ">"))
                        warnings = region.warnings + region.boundary.warnings + colors.diagnostics
                    } else {
                        let mesh = try WorkspacePlotter.mesh3D(source: block.source, document: document, bounds: bounds)
                        let colors = try NativePlotColors.mesh3D(mesh, style: block.style, document: document)
                        result.meshes.append(RenderedMesh(block: block, mesh: try space.mesh(mesh), colors: colors))
                        warnings = mesh.warnings + colors.diagnostics
                    }
                    for warning in warnings {
                        let message = "\(block.title.isEmpty ? block.source : block.title)：\(warning)"
                        if !result.errors.contains(message) { result.errors.append(message) }
                    }
                } catch { result.errors.append("\(block.title.isEmpty ? block.source : block.title)：\(error.localizedDescription)") }
            }
            return result
        }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        if !Task.isCancelled { snapshot = result; isRendering = false }
    }
}

private struct NativeSurfaceView: NSViewRepresentable {
    var snapshot: PlotSnapshot3D
    var wireframe: Bool
    var resetCamera: UUID
    var cameraCommand: PlotCameraCommand?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        view.scene = SCNScene()
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.antialiasingMode = .multisampling4X
        view.backgroundColor = .textBackgroundColor
        view.preferredFramesPerSecond = 120
        view.rendersContinuously = false
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        guard let scene = view.scene else { return }
        if context.coordinator.snapshot != snapshot.id || context.coordinator.wireframe != wireframe {
            scene.rootNode.childNodes.filter { $0.name == "surface" || $0.name == "axes" }.forEach { $0.removeFromParentNode() }
            for item in snapshot.curves {
                var vertices: [SCNVector3] = [], indices: [UInt32] = [], isolated: [UInt32] = []
                for segment in item.segments {
                    let start = vertices.count
                    vertices.append(contentsOf: segment.map { SCNVector3(Float($0.x), Float($0.z), Float(-$0.y)) })
                    if segment.count == 1 { isolated.append(UInt32(start)) }
                    else if segment.count > 1 {
                        for index in 0..<(segment.count - 1) { indices.append(contentsOf: [UInt32(start + index), UInt32(start + index + 1)]) }
                    }
                }
                guard !vertices.isEmpty else { continue }
                let source = SCNGeometrySource(vertices: vertices)
                let colors = Array(item.colors.groups.joined())
                var elements: [SCNGeometryElement] = []
                if !indices.isEmpty {
                    elements.append(SCNGeometryElement(data: indices.withUnsafeBytes { Data($0) }, primitiveType: .line,
                                                        primitiveCount: indices.count / 2, bytesPerIndex: MemoryLayout<UInt32>.size))
                }
                if !isolated.isEmpty {
                    let points = SCNGeometryElement(data: isolated.withUnsafeBytes { Data($0) }, primitiveType: .point,
                                                    primitiveCount: isolated.count, bytesPerIndex: MemoryLayout<UInt32>.size)
                    points.pointSize = CGFloat(max(6, item.block.style.lineWidth * 2))
                    points.minimumPointScreenSpaceRadius = 2
                    points.maximumPointScreenSpaceRadius = 10
                    elements.append(points)
                }
                let geometry = SCNGeometry(sources: [source, NativeSceneColors.source(colors)], elements: elements)
                let material = NativeSceneColors.material(colors: colors)
                geometry.materials = [material]
                let node = SCNNode(geometry: geometry)
                node.name = "surface"
                scene.rootNode.addChildNode(node)
            }
            for item in snapshot.meshes {
                if !item.interior.isEmpty {
                    let points = item.interior.map { SCNVector3(Float($0.x), Float($0.z), Float(-$0.y)) }
                    let source = SCNGeometrySource(vertices: points)
                    let indices = (0..<points.count).map(UInt32.init)
                    let element = SCNGeometryElement(data: indices.withUnsafeBytes { Data($0) }, primitiveType: .point,
                                                    primitiveCount: points.count, bytesPerIndex: 4)
                    element.pointSize = 3
                    element.minimumPointScreenSpaceRadius = 1
                    element.maximumPointScreenSpaceRadius = 4
                    let colors = item.colors.additional
                    let geometry = SCNGeometry(sources: [source, NativeSceneColors.source(colors, opacityScale: 0.25)], elements: [element])
                    let material = NativeSceneColors.material(colors: colors, opacityScale: 0.25)
                    material.writesToDepthBuffer = false
                    geometry.materials = [material]
                    let node = SCNNode(geometry: geometry)
                    node.name = "surface"
                    scene.rootNode.addChildNode(node)
                }
                guard !item.mesh.vertices.isEmpty, !item.mesh.triangles.isEmpty else { continue }
                let vertices = item.mesh.vertices.map { SCNVector3(Float($0.x), Float($0.z), Float(-$0.y)) }
                let normals = item.mesh.normals.map { SCNVector3(Float($0.x), Float($0.z), Float(-$0.y)) }
                let indices = item.mesh.triangles.flatMap { [UInt32($0.a), UInt32($0.b), UInt32($0.c)] }
                let data = indices.withUnsafeBytes { Data($0) }
                let element = SCNGeometryElement(data: data, primitiveType: .triangles,
                                                primitiveCount: item.mesh.triangles.count, bytesPerIndex: MemoryLayout<UInt32>.size)
                var sources = [SCNGeometrySource(vertices: vertices)]
                if normals.count == vertices.count { sources.append(SCNGeometrySource(normals: normals)) }
                let colors = item.colors.groups[0]
                let opacityScale = item.isRegion ? (item.strictBoundary ? 0.12 : 0.3) : 1.0
                sources.append(NativeSceneColors.source(colors, opacityScale: opacityScale))
                let geometry = SCNGeometry(sources: sources, elements: [element])
                let material = NativeSceneColors.material(colors: colors, opacityScale: opacityScale, lightingModel: .physicallyBased)
                material.isDoubleSided = true
                material.fillMode = wireframe ? .lines : .fill
                material.roughness.contents = 0.75
                material.metalness.contents = 0.0
                geometry.materials = [material]
                let node = SCNNode(geometry: geometry)
                node.name = "surface"
                scene.rootNode.addChildNode(node)
            }
            addAxes(to: scene)
            context.coordinator.snapshot = snapshot.id
            context.coordinator.wireframe = wireframe
        }
        if view.pointOfView == nil || context.coordinator.reset != resetCamera {
            reset(view, scene: scene)
            context.coordinator.reset = resetCamera
        }
        if let cameraCommand, context.coordinator.command != cameraCommand.id {
            moveCamera(cameraCommand.kind, in: view)
            context.coordinator.command = cameraCommand.id
        }
        view.setNeedsDisplay(view.bounds)
    }

    private func reset(_ view: SCNView, scene: SCNScene) {
        scene.rootNode.childNodes.filter { $0.name == "camera" }.forEach { $0.removeFromParentNode() }
        let center = SCNVector3Zero
        let camera = SCNCamera()
        camera.fieldOfView = 48
        camera.zNear = 0.001
        camera.zFar = 1000
        let node = SCNNode()
        node.name = "camera"
        node.camera = camera
        node.position = SCNVector3(1.1, 0.9, 1.1)
        node.look(at: center)
        scene.rootNode.addChildNode(node)
        view.pointOfView = node
        view.defaultCameraController.target = center
        view.defaultCameraController.inertiaEnabled = true
    }

    private func addAxes(to scene: SCNScene) {
        guard let space = snapshot.space else { return }
        let bounds = space.bounds
        let points: [(Point3D, Point3D, NSColor)] = [
            (Point3D(x: bounds.xMin, y: 0, z: 0), Point3D(x: bounds.xMax, y: 0, z: 0), .systemRed),
            (Point3D(x: 0, y: bounds.yMin, z: 0), Point3D(x: 0, y: bounds.yMax, z: 0), .systemGreen),
            (Point3D(x: 0, y: 0, z: bounds.zMin), Point3D(x: 0, y: 0, z: bounds.zMax), .systemBlue)
        ]
        for (start, end, color) in points {
            guard let first = try? space.point(start), let last = try? space.point(end) else { continue }
            let source = SCNGeometrySource(vertices: [SCNVector3(Float(first.x), Float(first.z), Float(-first.y)),
                                                    SCNVector3(Float(last.x), Float(last.z), Float(-last.y))])
            let indices: [UInt32] = [0, 1]
            let data = indices.withUnsafeBytes { Data($0) }
            let element = SCNGeometryElement(data: data, primitiveType: .line, primitiveCount: 1, bytesPerIndex: 4)
            let geometry = SCNGeometry(sources: [source], elements: [element])
            let material = SCNMaterial()
            material.diffuse.contents = color
            material.lightingModel = .constant
            geometry.materials = [material]
            let node = SCNNode(geometry: geometry)
            node.name = "axes"
            scene.rootNode.addChildNode(node)
        }
    }

    private func moveCamera(_ command: PlotCameraCommand.Kind, in view: SCNView) {
        guard let camera = view.pointOfView else { return }
        let target = view.defaultCameraController.target
        let x = Double(camera.position.x - target.x), y = Double(camera.position.y - target.y), z = Double(camera.position.z - target.z)
        var radius = max(0.001, hypot(hypot(x, y), z))
        var azimuth = atan2(z, x), elevation = asin(max(-1, min(1, y / radius)))
        switch command {
        case .left: azimuth -= .pi / 12
        case .right: azimuth += .pi / 12
        case .up: elevation = min(.pi * 0.49, elevation + .pi / 12)
        case .down: elevation = max(-.pi * 0.49, elevation - .pi / 12)
        case .nearer: radius = max(0.01, radius / 1.25)
        case .farther: radius = min(500, radius * 1.25)
        }
        camera.position = SCNVector3(Double(target.x) + radius * cos(elevation) * cos(azimuth),
                                     Double(target.y) + radius * sin(elevation),
                                     Double(target.z) + radius * cos(elevation) * sin(azimuth))
        camera.look(at: target)
    }

    final class Coordinator {
        var snapshot: UUID?
        var reset: UUID?
        var wireframe = false
        var command: UUID?
    }
}
#endif
