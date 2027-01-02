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
    static let empty = PlotSnapshot3D()
    var id = UUID()
    var meshes: [RenderedMesh] = []
    var curves: [RenderedSpaceCurve] = []
    var errors: [String] = []
    var space: PlotCoordinateSpace3D?
    var geometryInput: WorkspaceDocument?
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

private enum PlotCameraCommand { case left, right, up, down, nearer, farther }
private struct Clickable3DMember: Identifiable {
    let id: NativePlotMemberID
    let title: String
}

struct Plot3DView: View {
    var workspace: WorkspaceDocument
    var beginInteraction: (String) -> UUID
    var updateInteraction: (UUID, WorkspaceDocument, WorkspaceDocument) -> WorkspaceDocument?
    var endInteraction: (UUID) -> Void
    var commitInteraction: (WorkspaceDocument, String, WorkspaceDocument) -> Bool
    @State private var renderState = NativePlotSnapshotState<WorkspaceDocument, PlotSnapshot3D>()
    @State private var wireframe = false
    @State private var renderingDiagnostics: [String] = []
    @State private var interactionError: String?
    @State private var interactionWorker: Task<Void, Never>?

    private var geometryInput: WorkspaceDocument { NativeCameraSession.geometryInput(workspace) }
    private var snapshot: PlotSnapshot3D { renderState.current(for: geometryInput) ?? .empty }
    private var hasCurrentSnapshot: Bool { renderState.current(for: geometryInput) != nil }
    private var isRendering: Bool { renderState.isPending(for: geometryInput) }
    private var clickableMembers: [Clickable3DMember] {
        guard snapshot.geometryInput == geometryInput else { return [] }
        var seen = Set<NativePlotMemberID>()
        let entries = snapshot.meshes.map { ($0.block, $0.path) } + snapshot.curves.map { ($0.block, $0.path) }
        return entries.compactMap { block, path in
            let id = NativePlotMemberID(blockID: block.id, path: path)
            guard block.interaction?.clickAction?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
                  seen.insert(id).inserted else { return nil }
            return Clickable3DMember(id: id, title: id.label(title: block.title.isEmpty ? block.source : block.title))
        }
    }

    private var displayedDiagnostics: [String] {
        var seen = Set<String>()
        return (snapshot.errors + (hasCurrentSnapshot ? renderingDiagnostics : [])
            + [interactionError].compactMap { $0 }).filter { seen.insert($0).inserted }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("拖动旋转 · 双指缩放 · 按住 Shift 平移").font(.callout).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if isRendering { ProgressView().controlSize(.small) }
                Toggle("线框", systemImage: "cube.transparent", isOn: $wireframe).toggleStyle(.button).controlSize(.small)
                if !clickableMembers.isEmpty {
                    Menu("图形动作", systemImage: "cursorarrow.click") {
                        ForEach(clickableMembers) { item in
                            Button(item.title) { click(item.id, in: workspace) }
                        }
                    }.fixedSize()
                }
                Menu("相机", systemImage: "view.3d") {
                    Button("左转") { moveCamera(.left) }
                    Button("右转") { moveCamera(.right) }
                    Button("向上旋转") { moveCamera(.up) }
                    Button("向下旋转") { moveCamera(.down) }
                    Divider()
                    Button("拉近") { moveCamera(.nearer) }
                    Button("拉远") { moveCamera(.farther) }
                }.fixedSize()
                Button("重置相机", systemImage: "scope", action: resetCamera).labelStyle(.iconOnly)
            }.padding(10)
            Divider()
            NativeSurfaceView(snapshot: snapshot, wireframe: wireframe, workspace: workspace,
                beginInteraction: beginInteraction, updateInteraction: updateInteraction, endInteraction: endInteraction,
                onRibbonDiagnostics: { messages in
                    if hasCurrentSnapshot { renderingDiagnostics = messages }
                }, onCameraError: { interactionError = $0 }, onClick: click)
                .focusable()
                .onKeyPress(.leftArrow) { moveCamera(.left); return .handled }
                .onKeyPress(.rightArrow) { moveCamera(.right); return .handled }
                .onKeyPress(.upArrow) { moveCamera(.up); return .handled }
                .onKeyPress(.downArrow) { moveCamera(.down); return .handled }
                .accessibilityLabel("三维数学图像")
                .accessibilityValue("\(snapshot.meshes.count) 个曲面，\(snapshot.curves.count) 条空间曲线，\(snapshot.meshes.reduce(0) { $0 + $1.mesh.triangles.count }) 个三角面")
                .accessibilityHint("方向键旋转，或使用相机菜单中的旋转与缩放命令。图形数据可通过 Agent 接口读取。")
            if !displayedDiagnostics.isEmpty {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(displayedDiagnostics, id: \.self) { diagnostic in
                            Text(diagnostic).textSelection(.enabled)
                                .accessibilityIdentifier("workspace.plot3d.diagnostic")
                        }
                    }
                    .font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: CGFloat(min(5, displayedDiagnostics.count) * 20 + 10))
            }
        }
        .task(id: geometryInput) { await render() }
        .onDisappear { renderState.cancel(); interactionWorker?.cancel() }
    }

    private func moveCamera(_ command: PlotCameraCommand) {
        do {
            let changed: WorkspaceDocument
            switch command {
            case .left: changed = try WorkspaceCameras.move(in: workspace, horizontalDegrees: -15)
            case .right: changed = try WorkspaceCameras.move(in: workspace, horizontalDegrees: 15)
            case .up: changed = try WorkspaceCameras.move(in: workspace, verticalDegrees: 15)
            case .down: changed = try WorkspaceCameras.move(in: workspace, verticalDegrees: -15)
            case .nearer: changed = try WorkspaceCameras.move(in: workspace, zoomFactor: 1 / 1.25)
            case .farther: changed = try WorkspaceCameras.move(in: workspace, zoomFactor: 1.25)
            }
            interactionError = commitInteraction(changed, "移动三维相机", workspace) ? nil : "文档已改变，请重新操作。"
        } catch { interactionError = error.localizedDescription }
    }

    private func resetCamera() {
        do {
            let changed = try WorkspaceCameras.reset(in: workspace)
            interactionError = commitInteraction(changed, "重置三维相机", workspace) ? nil : "文档已改变，请重新操作。"
        } catch { interactionError = error.localizedDescription }
    }

    private func click(_ member: NativePlotMemberID, in original: WorkspaceDocument) {
        guard snapshot.geometryInput == NativeCameraSession.geometryInput(original),
              let block = original.blocks.first(where: { $0.id == member.blockID }),
              block.interaction?.clickAction?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else { return }
        interactionWorker?.cancel()
        interactionWorker = Task {
            let worker = Task.detached(priority: .userInitiated) {
                Result { try WorkspacePlotInteractions.click(blockID: member.blockID, path: member.path, in: original) }
            }
            let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let changed):
                interactionError = commitInteraction(changed, "点击三维图形动作", original) ? nil : "文档已改变，请重新点击。"
            case .failure(let error): interactionError = error.localizedDescription
            }
        }
    }

    private func render() async {
        guard !Task.isCancelled else { return }
        let request = renderState.begin(geometryInput)
        renderingDiagnostics = []
        let document = workspace
        let worker = Task.detached(priority: .userInitiated) {
            var result = PlotSnapshot3D()
            result.geometryInput = NativeCameraSession.geometryInput(document)
            let settings = document.settings
            let bounds = PlotBounds3D(xMin: settings.xMin, xMax: settings.xMax,
                                       yMin: settings.yMin, yMax: settings.yMax,
                                       zMin: settings.zMin, zMax: settings.zMax)
            let space: PlotCoordinateSpace3D
            do { space = try PlotCoordinateSpace3D(settings: settings); result.space = space }
            catch { result.errors.append(error.localizedDescription); return result }
            let graphs = document.blocks.filter { $0.enabled && $0.kind == .plot3D && !$0.source.isEmpty }
            guard !graphs.isEmpty else { return result }
            // One captured set of definitions per render, shared by every
            // block. Never cache it across revisions or other documents.
            let definitions = Result { try WorkspaceEvaluator.makeEngine(document).0 }
            for block in graphs {
                if Task.isCancelled { break }
                do {
                    let title = block.title.isEmpty ? block.source : block.title
                    let warnings: [String]
                    let engine = try definitions.get()
                    let isPrimitive: Bool
                    if block.plotKind == "primitive" { isPrimitive = true }
                    else { isPrimitive = try WorkspacePrimitivePlotter.matches(source: block.source, document: document, preparedEngine: engine) }
                    if isPrimitive {
                        let primitives = try WorkspacePrimitivePlotter.evaluate(source: block.source, document: document, dimension: 3, preparedEngine: engine)
                        let presentation = try NativePrimitivePlotColors.threeDimensional(primitives.series, style: block.style, document: document, preparedEngine: engine)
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
                        let series = try WorkspacePlotter.curveSeries3D(source: block.source, document: document, range: settings.xMin...settings.xMax, preparedEngine: engine)
                        let presentation = try NativePlotSeriesColors.curve3D(series, style: block.style, document: document, preparedEngine: engine)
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
                        let series = try WorkspacePlotter.regionSeries3D(source: block.source, document: document, bounds: bounds, preparedEngine: engine)
                        let presentation = try NativePlotSeriesColors.region3D(series, style: block.style, document: document, preparedEngine: engine)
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
                        let series = try WorkspacePlotter.meshSeries3D(source: block.source, document: document, bounds: bounds, preparedEngine: engine)
                        let presentation = try NativePlotSeriesColors.mesh3D(series, style: block.style, document: document, preparedEngine: engine)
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
        if !Task.isCancelled { renderState.complete(result, for: request) }
    }
}

private struct NativeSurfaceView: NSViewRepresentable {
    var snapshot: PlotSnapshot3D
    var wireframe: Bool
    var workspace: WorkspaceDocument
    var beginInteraction: (String) -> UUID
    var updateInteraction: (UUID, WorkspaceDocument, WorkspaceDocument) -> WorkspaceDocument?
    var endInteraction: (UUID) -> Void
    var onRibbonDiagnostics: ([String]) -> Void
    var onCameraError: (String) -> Void
    var onClick: (NativePlotMemberID, WorkspaceDocument) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(session: NativeCameraSession(document: workspace, begin: beginInteraction,
            update: updateInteraction, end: endInteraction))
    }

    func makeNSView(context: Context) -> NativePlotSceneView {
        let view = NativePlotSceneView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        view.scene = SCNScene()
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.antialiasingMode = .multisampling4X
        view.backgroundColor = .textBackgroundColor
        view.preferredFramesPerSecond = 120
        view.rendersContinuously = false
        view.applyReduceMotion(context.environment.accessibilityReduceMotion)
        return view
    }

    func updateNSView(_ view: NativePlotSceneView, context: Context) {
        view.applyReduceMotion(context.environment.accessibilityReduceMotion)
        view.onRibbonDiagnostics = onRibbonDiagnostics
        let coordinator = context.coordinator
        coordinator.session.begin = beginInteraction
        coordinator.session.update = updateInteraction
        coordinator.session.end = endInteraction
        let externalChange = coordinator.session.receive(workspace)
        view.onCameraInteractionBegan = { coordinator.session.start() }
        view.onCameraSample = { camera in
            do { return try coordinator.session.record(camera) }
            catch { onCameraError(error.localizedDescription); return false }
        }
        view.onCameraInteractionEnded = { coordinator.session.finish() }
        view.onCameraError = onCameraError
        view.onObjectClick = { member in onClick(member, coordinator.session.document) }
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
                    NativeSceneHitIdentity.attach(.init(blockID: item.block.id, path: item.path), to: node)
                    scene.rootNode.addChildNode(node)
                }
                guard !item.mesh.vertices.isEmpty, !item.mesh.triangles.isEmpty else { continue }
                let colors = item.colors.groups[0]
                let opacityScale = item.isRegion ? (item.strictBoundary ? 0.12 : 0.3) : 1.0
                let geometry = NativeMeshGeometry.make(item.mesh, colors: colors, opacityScale: opacityScale, wireframe: wireframe)
                let node = SCNNode(geometry: geometry)
                node.name = "surface"
                NativeSceneHitIdentity.attach(.init(blockID: item.block.id, path: item.path), to: node)
                scene.rootNode.addChildNode(node)
            }
            addAxes(to: scene)
            context.coordinator.snapshot = snapshot.id
            context.coordinator.wireframe = wireframe
        }
        if !coordinator.cameraApplied || externalChange {
            view.cancelCameraMotion()
            do {
                try NativeSceneCamera.apply(WorkspaceCameras.get(in: workspace).camera, to: view)
                coordinator.cameraApplied = true
            } catch {
                Task { @MainActor in onCameraError(error.localizedDescription) }
            }
        }
        view.refreshCurveGeometry()
        view.setNeedsDisplay(view.bounds)
    }

    static func dismantleNSView(_ view: NativePlotSceneView, coordinator: Coordinator) {
        view.stopCameraObservation()
        view.stopCurveUpdates()
        coordinator.session.finish()
        view.onRibbonDiagnostics = nil
        view.onCameraInteractionBegan = nil
        view.onCameraSample = nil
        view.onCameraInteractionEnded = nil
        view.onCameraError = nil
        view.onObjectClick = nil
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

    final class Coordinator {
        let session: NativeCameraSession
        var snapshot: UUID?
        var wireframe = false
        var cameraApplied = false
        init(session: NativeCameraSession) { self.session = session }
    }
}
#endif
