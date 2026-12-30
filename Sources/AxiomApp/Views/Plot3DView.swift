#if os(macOS)
import SwiftUI
import SceneKit
import AxiomDocument
import AxiomAutomation
import AxiomPlot

private struct RenderedMesh: Sendable {
    var block: MathBlock
    var mesh: Mesh3D
    var interior: [Point3D] = []
    var isRegion = false
    var strictBoundary = false
}

private struct PlotSnapshot3D: Sendable {
    var id = UUID()
    var meshes: [RenderedMesh] = []
    var curves: [RenderedSpaceCurve] = []
    var errors: [String] = []
}

private struct RenderedSpaceCurve: Sendable {
    var block: MathBlock
    var curve: Curve3D
}

struct Plot3DView: View {
    var workspace: WorkspaceDocument
    @State private var snapshot = PlotSnapshot3D()
    @State private var isRendering = false
    @State private var wireframe = false
    @State private var resetCamera = UUID()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("拖动旋转 · 双指缩放 · 按住 Shift 平移").font(.callout).foregroundStyle(.secondary)
                Spacer()
                if isRendering { ProgressView().controlSize(.small) }
                Toggle("线框", systemImage: "cube.transparent", isOn: $wireframe).toggleStyle(.button).controlSize(.small)
                Button("重置相机", systemImage: "scope") { resetCamera = UUID() }.labelStyle(.iconOnly)
            }.padding(10)
            Divider()
            NativeSurfaceView(snapshot: snapshot, settings: workspace.settings, wireframe: wireframe, resetCamera: resetCamera)
                .accessibilityLabel("三维数学图像")
                .accessibilityValue("\(snapshot.meshes.count) 个曲面，\(snapshot.curves.count) 条空间曲线，\(snapshot.meshes.reduce(0) { $0 + $1.mesh.triangles.count }) 个三角面")
                .accessibilityHint("图形数据可通过导出和 Agent 接口读取；鼠标拖动旋转，滚动缩放。")
                .overlay(alignment: .bottomLeading) {
                    if !snapshot.errors.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(snapshot.errors, id: \.self) { Text($0).font(.caption).textSelection(.enabled) }
                        }
                        .padding(10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8)).padding(10)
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
            do { try bounds.validate() }
            catch { result.errors.append(error.localizedDescription); return result }
            for block in document.blocks where block.enabled && block.kind == .plot3D && !block.source.isEmpty {
                if Task.isCancelled { break }
                do {
                    if block.plotKind == "curve" {
                        result.curves.append(RenderedSpaceCurve(block: block,
                            curve: try WorkspacePlotter.curve3D(source: block.source, document: document, range: settings.xMin...settings.xMax)))
                    } else if let relation = WorkspacePlotter.relation(block.source), ["<", "<=", ">", ">="].contains(relation.op) {
                        let region = try WorkspacePlotter.region3D(source: block.source, document: document, bounds: bounds)
                        result.meshes.append(RenderedMesh(block: block, mesh: region.boundary, interior: region.interiorSamples,
                                                          isRegion: true, strictBoundary: relation.op == "<" || relation.op == ">"))
                    } else {
                        result.meshes.append(RenderedMesh(block: block,
                            mesh: try WorkspacePlotter.mesh3D(source: block.source, document: document, bounds: bounds)))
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
    var settings: WorkspaceSettings
    var wireframe: Bool
    var resetCamera: UUID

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
                var vertices: [SCNVector3] = [], indices: [UInt32] = []
                for segment in item.curve.segments where segment.count > 1 {
                    let start = vertices.count
                    vertices.append(contentsOf: segment.map { SCNVector3(Float($0.x), Float($0.z), Float(-$0.y)) })
                    for index in 0..<(segment.count - 1) { indices.append(contentsOf: [UInt32(start + index), UInt32(start + index + 1)]) }
                }
                guard !indices.isEmpty else { continue }
                let source = SCNGeometrySource(vertices: vertices)
                let element = SCNGeometryElement(data: indices.withUnsafeBytes { Data($0) }, primitiveType: .line,
                                                primitiveCount: indices.count / 2, bytesPerIndex: 4)
                let geometry = SCNGeometry(sources: [source], elements: [element])
                let material = SCNMaterial()
                material.diffuse.contents = NSColor(Color(axiomHex: item.block.style.color))
                material.transparency = item.block.style.opacity
                material.lightingModel = .constant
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
                    let geometry = SCNGeometry(sources: [source], elements: [element])
                    let material = SCNMaterial()
                    material.diffuse.contents = NSColor(Color(axiomHex: item.block.style.color))
                    material.transparency = 0.25 * item.block.style.opacity
                    material.lightingModel = .constant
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
                let geometry = SCNGeometry(sources: sources, elements: [element])
                let material = SCNMaterial()
                material.diffuse.contents = NSColor(Color(axiomHex: item.block.style.color))
                material.transparency = item.block.style.opacity * (item.isRegion ? (item.strictBoundary ? 0.12 : 0.3) : 1)
                material.isDoubleSided = true
                material.fillMode = wireframe ? .lines : .fill
                material.lightingModel = .physicallyBased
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
        view.setNeedsDisplay(view.bounds)
    }

    private func reset(_ view: SCNView, scene: SCNScene) {
        scene.rootNode.childNodes.filter { $0.name == "camera" }.forEach { $0.removeFromParentNode() }
        let center = SCNVector3(Float((settings.xMin + settings.xMax) / 2),
                               Float((settings.zMin + settings.zMax) / 2), Float(-(settings.yMin + settings.yMax) / 2))
        let span = max(settings.xMax - settings.xMin, max(settings.yMax - settings.yMin, settings.zMax - settings.zMin))
        let camera = SCNCamera()
        camera.fieldOfView = 48
        camera.zNear = max(0.001, span / 1000)
        camera.zFar = max(1000, span * 50)
        let node = SCNNode()
        node.name = "camera"
        node.camera = camera
        node.position = SCNVector3(center.x + Float(span * 1.1), center.y + Float(span * 0.9), center.z + Float(span * 1.1))
        node.look(at: center)
        scene.rootNode.addChildNode(node)
        view.pointOfView = node
        view.defaultCameraController.target = center
        view.defaultCameraController.inertiaEnabled = true
    }

    private func addAxes(to scene: SCNScene) {
        let extent = Float(max(settings.xMax - settings.xMin, max(settings.yMax - settings.yMin, settings.zMax - settings.zMin)) * 0.65)
        let points: [(SCNVector3, SCNVector3, NSColor)] = [
            (SCNVector3(-extent, 0, 0), SCNVector3(extent, 0, 0), .systemRed),
            (SCNVector3(0, 0, -extent), SCNVector3(0, 0, extent), .systemGreen),
            (SCNVector3(0, -extent, 0), SCNVector3(0, extent, 0), .systemBlue)
        ]
        for (start, end, color) in points {
            let source = SCNGeometrySource(vertices: [start, end])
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

    final class Coordinator {
        var snapshot: UUID?
        var reset: UUID?
        var wireframe = false
    }
}
#endif
