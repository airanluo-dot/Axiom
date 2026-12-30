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
    var path: [Int] = []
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
    /// Original callback inputs remain attached after display normalization.
    /// Colors are evaluated against the original coordinates before this step.
    var parameters: [[PlotSampleParameters]]?
    var path: [Int] = []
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
    @State private var renderingDiagnostics: [String] = []

    private var displayedDiagnostics: [String] {
        var seen = Set<String>()
        return (snapshot.errors + renderingDiagnostics).filter { seen.insert($0).inserted }
    }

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
            NativeSurfaceView(snapshot: snapshot, wireframe: wireframe, resetCamera: resetCamera, cameraCommand: cameraCommand,
                              onRibbonDiagnostics: { renderingDiagnostics = $0 })
                .focusable()
                .onKeyPress(.leftArrow) { cameraCommand = PlotCameraCommand(kind: .left); return .handled }
                .onKeyPress(.rightArrow) { cameraCommand = PlotCameraCommand(kind: .right); return .handled }
                .onKeyPress(.upArrow) { cameraCommand = PlotCameraCommand(kind: .up); return .handled }
                .onKeyPress(.downArrow) { cameraCommand = PlotCameraCommand(kind: .down); return .handled }
                .accessibilityLabel("三维数学图像")
                .accessibilityValue("\(snapshot.meshes.count) 个曲面，\(snapshot.curves.count) 条空间曲线，\(snapshot.meshes.reduce(0) { $0 + $1.mesh.triangles.count }) 个三角面")
                .accessibilityHint("方向键旋转，或使用相机菜单中的旋转与缩放命令。图形数据可通过 Agent 接口读取。")
                .overlay(alignment: .bottomLeading) {
                    if !displayedDiagnostics.isEmpty {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(displayedDiagnostics, id: \.self) { Text($0).font(.caption).textSelection(.enabled) }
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
                    let title = block.title.isEmpty ? block.source : block.title
                    let warnings: [String]
                    let isPrimitive: Bool
                    if block.plotKind == "primitive" { isPrimitive = true }
                    else { isPrimitive = try WorkspacePrimitivePlotter.matches(source: block.source, document: document) }
                    if isPrimitive {
                        let primitives = try WorkspacePrimitivePlotter.evaluate(source: block.source, document: document, dimension: 3)
                        let presentation = try NativePrimitivePlotColors.threeDimensional(primitives.series, style: block.style, document: document)
                        for member in presentation.visibleMembers {
                            do {
                                if let curve = member.curve, let colors = member.curveColors {
                                    result.curves.append(RenderedSpaceCurve(block: block,
                                        segments: try curve.segments.map { try $0.map(space.point) }, colors: colors,
                                        parameters: curve.parameters, path: member.path))
                                }
                                if let mesh = member.mesh, let colors = member.meshColors {
                                    result.meshes.append(RenderedMesh(block: block, mesh: try space.mesh(mesh), colors: colors, path: member.path))
                                }
                            } catch {
                                let identity = NativePlotMemberID(blockID: block.id, path: member.path)
                                result.errors.append(identity.label(title: title) + "：" + error.localizedDescription)
                            }
                        }
                        warnings = presentation.diagnostics
                    } else if block.plotKind == "curve" {
                        let series = try WorkspacePlotter.curveSeries3D(source: block.source, document: document, range: settings.xMin...settings.xMax)
                        let presentation = try NativePlotSeriesColors.curve3D(series, style: block.style, document: document)
                        for member in presentation.visibleMembers {
                            do {
                                let curve = member.geometry
                                result.curves.append(RenderedSpaceCurve(block: block,
                                    segments: try curve.segments.map { try $0.map(space.point) }, colors: member.colors,
                                    parameters: curve.parameters, path: member.path))
                            } catch {
                                let identity = NativePlotMemberID(blockID: block.id, path: member.path)
                                result.errors.append(identity.label(title: title) + "：" + error.localizedDescription)
                            }
                        }
                        warnings = presentation.diagnostics
                    } else if let relation = WorkspacePlotter.relation(block.source), ["<", "<=", ">", ">="].contains(relation.op) {
                        let series = try WorkspacePlotter.regionSeries3D(source: block.source, document: document, bounds: bounds)
                        let presentation = try NativePlotSeriesColors.region3D(series, style: block.style, document: document)
                        for member in presentation.visibleMembers {
                            do {
                                let region = member.geometry
                                result.meshes.append(RenderedMesh(block: block, mesh: try space.mesh(region.boundary),
                                    colors: member.colors, interior: try region.interiorSamples.map(space.point),
                                    isRegion: true, strictBoundary: relation.op == "<" || relation.op == ">", path: member.path))
                            } catch {
                                let identity = NativePlotMemberID(blockID: block.id, path: member.path)
                                result.errors.append(identity.label(title: title) + "：" + error.localizedDescription)
                            }
                        }
                        warnings = presentation.diagnostics
                    } else {
                        let series = try WorkspacePlotter.meshSeries3D(source: block.source, document: document, bounds: bounds)
                        let presentation = try NativePlotSeriesColors.mesh3D(series, style: block.style, document: document)
                        for member in presentation.visibleMembers {
                            do {
                                result.meshes.append(RenderedMesh(block: block, mesh: try space.mesh(member.geometry), colors: member.colors, path: member.path))
                            } catch {
                                let identity = NativePlotMemberID(blockID: block.id, path: member.path)
                                result.errors.append(identity.label(title: title) + "：" + error.localizedDescription)
                            }
                        }
                        warnings = presentation.diagnostics
                    }
                    for warning in warnings {
                        let message = title + "：" + warning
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
    var onRibbonDiagnostics: ([String]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NativePlotSceneView {
        let view = NativePlotSceneView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        view.scene = SCNScene()
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.antialiasingMode = .multisampling4X
        view.backgroundColor = .textBackgroundColor
        view.preferredFramesPerSecond = 120
        view.rendersContinuously = false
        return view
    }

    func updateNSView(_ view: NativePlotSceneView, context: Context) {
        view.onRibbonDiagnostics = onRibbonDiagnostics
        guard let scene = view.scene else { return }
        if context.coordinator.snapshot != snapshot.id || context.coordinator.wireframe != wireframe {
            scene.rootNode.childNodes.filter { $0.name == "surface" || $0.name == "axes" }.forEach { $0.removeFromParentNode() }
            view.setCurves(snapshot.curves.map { item in
                let title = item.block.title.isEmpty ? item.block.source : item.block.title
                let identity = NativePlotMemberID(blockID: item.block.id, path: item.path)
                return NativeSpaceCurveSource(id: item.block.id, title: identity.label(title: title),
                    segments: item.segments.map { $0.map { Point3D(x: $0.x, y: $0.z, z: -$0.y) } },
                    colors: item.colors.groups, lineWidth: item.block.style.lineWidth, path: item.path)
            })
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
                let colors = item.colors.groups[0]
                let opacityScale = item.isRegion ? (item.strictBoundary ? 0.12 : 0.3) : 1.0
                let geometry = NativeMeshGeometry.make(item.mesh, colors: colors, opacityScale: opacityScale, wireframe: wireframe)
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
        view.refreshCurveGeometry()
        view.setNeedsDisplay(view.bounds)
    }

    static func dismantleNSView(_ view: NativePlotSceneView, coordinator: Coordinator) {
        view.stopCurveUpdates()
        view.onRibbonDiagnostics = nil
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
