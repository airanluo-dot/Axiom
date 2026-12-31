#if os(macOS)
import AppKit
import QuartzCore
import SceneKit
import AxiomPlot
import AxiomDocument

struct NativeSpaceCurveSource {
    let id: NativePlotMemberID
    let title: String
    /// Already normalized display positions in SceneKit's world axes.
    let segments: [[Point3D]]
    let colors: [[NativePlotColor]]
    let lineWidth: Double

    init(id: UUID, title: String, segments: [[Point3D]], colors: [[NativePlotColor]], lineWidth: Double, path: [Int] = []) {
        self.id = NativePlotMemberID(blockID: id, path: path)
        self.title = title
        self.segments = segments
        self.colors = colors
        self.lineWidth = lineWidth
    }
}

/// SceneKit documents project/unproject coordinates as renderer coordinates,
/// which can be view points or GPU pixels. The app uses centered cameras; their
/// optical axis measures the conversion without assuming a Retina scale.
@MainActor struct NativeSceneProjection {
    let renderer: any SCNSceneRenderer
    let camera: SCNNode
    let logicalSize: CGSize
    let unitsPerPoint: Point2D
    let depthRange: ClosedRange<Double>
    let orthographic: Bool

    init?(renderer: any SCNSceneRenderer, logicalSize: CGSize) {
        guard let node = renderer.pointOfView, let optics = node.camera,
              logicalSize.width.isFinite, logicalSize.height.isFinite,
              logicalSize.width > 0, logicalSize.height > 0,
              optics.zNear.isFinite, optics.zFar.isFinite,
              optics.zNear > 0, optics.zFar > optics.zNear else { return nil }
        let camera = node.presentation
        let distance = optics.zNear + (optics.zFar - optics.zNear) / 2
        let axis = camera.convertPosition(SCNVector3(0, 0, -distance), to: nil)
        let projected = renderer.projectPoint(axis)
        let scale = Point2D(x: Double(projected.x) * 2 / Double(logicalSize.width),
                            y: Double(projected.y) * 2 / Double(logicalSize.height))
        guard scale.isFinite, scale.x > 0, scale.y > 0, scale.x <= 32, scale.y <= 32 else { return nil }
        // A small inward margin avoids putting rounded Float vertices just
        // behind a clipping plane. This only changes display clipping.
        let margin = min((optics.zFar - optics.zNear) / 8, max(1e-6, optics.zNear * 1e-4))
        let near = optics.zNear + margin, far = optics.zFar - margin
        guard far > near else { return nil }
        self.renderer = renderer; self.camera = camera; self.logicalSize = logicalSize
        unitsPerPoint = scale; depthRange = near...far
        orthographic = optics.usesOrthographicProjection
    }

    func depth(_ point: Point3D) -> Double {
        -Double(camera.convertPosition(SCNVector3(point.x, point.y, point.z), from: nil).z)
    }

    func project(_ point: Point3D) -> Point3D {
        let result = renderer.projectPoint(SCNVector3(point.x, point.y, point.z))
        return Point3D(x: Double(result.x) / unitsPerPoint.x,
                        y: Double(result.y) / unitsPerPoint.y, z: Double(result.z))
    }

    func unproject(_ point: Point3D) throws -> Point3D {
        let result = renderer.unprojectPoint(SCNVector3(point.x * unitsPerPoint.x, point.y * unitsPerPoint.y, point.z))
        let value = Point3D(x: Double(result.x), y: Double(result.y), z: Double(result.z))
        guard value.isFinite, [value.x, value.y, value.z].allSatisfy({ abs($0) < Double(Float.greatestFiniteMagnitude) / 4 }) else {
            throw PlotError.invalidArgument("The camera cannot unproject this curve width into finite render coordinates")
        }
        return value
    }

    func ribbon(for source: NativeSpaceCurveSource) throws -> NativeCurveRibbonMesh {
        try NativeCurveRibbons.make(segments: source.segments, colors: source.colors, lineWidth: source.lineWidth,
            viewport: PlotBounds2D(xMin: 0, xMax: Double(logicalSize.width), yMin: 0, yMax: Double(logicalSize.height)),
            depthRange: depthRange, orthographic: orthographic, cameraDepth: depth, project: project)
    }

    func geometry(_ mesh: NativeCurveRibbonMesh, material: SCNMaterial) throws -> SCNGeometry? {
        guard !mesh.triangles.isEmpty else { return nil }
        let points = try mesh.screenVertices.map(unproject)
        let vertices = points.map { SCNVector3(Float($0.x), Float($0.y), Float($0.z)) }
        let indices = mesh.triangles.flatMap { [UInt32($0.a), UInt32($0.b), UInt32($0.c)] }
        let element = SCNGeometryElement(data: indices.withUnsafeBytes { Data($0) }, primitiveType: .triangles,
                                        primitiveCount: mesh.triangles.count, bytesPerIndex: MemoryLayout<UInt32>.size)
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), NativeSceneColors.source(mesh.colors)], elements: [element])
        geometry.materials = [material]
        return geometry
    }
}

@MainActor final class NativePlotSceneView: SCNView {
    private var curveSources: [NativeSpaceCurveSource] = []
    private var curveNodes: [NativePlotMemberID: SCNNode] = [:]
    private var displayUpdates: CADisplayLink?
    private lazy var displayTarget = DisplayTarget(owner: self)
    private var lastProjectionState: [Double]?
    private var latestDiagnostics: [String] = []
    private var diagnosticsGeneration = UUID()
    var onRibbonDiagnostics: (([String]) -> Void)?
    private(set) var ribbonGeometryUpdates = 0
    var onCameraInteractionBegan: (() -> Void)?
    var onCameraSample: ((CameraConfiguration) -> Bool)?
    var onCameraInteractionEnded: (() -> Void)?
    var onCameraError: ((String) -> Void)?
    var onObjectClick: ((NativePlotMemberID) -> Void)?
    private var eventMonitor: Any?
    private var cameraInteractionActive = false
    private var pointerActive = false
    private var gestureActive = false
    private var pointerOrigin: CGPoint?
    private var pointerMoved = false
    private var pendingClick: CGPoint?
    private var lastInputTime = 0.0
    private var lastCameraSample: CameraConfiguration?

    func setCurves(_ sources: [NativeSpaceCurveSource]) {
        for node in curveNodes.values { node.removeFromParentNode() }
        curveSources = sources
        curveNodes.removeAll(keepingCapacity: true)
        for source in sources {
            let node = SCNNode()
            node.name = "curve-ribbon"
            NativeSceneHitIdentity.attach(source.id, to: node)
            curveNodes[source.id] = node
            scene?.rootNode.addChildNode(node)
        }
        lastProjectionState = nil
        publishDiagnostics([])
        updateDisplayLink()
    }

    func refreshCurveGeometry(force: Bool = false) {
        guard !curveSources.isEmpty else { publishDiagnostics([]); return }
        guard let camera = pointOfView, let optics = camera.camera else { return }
        let state = projectionState(camera, optics: optics)
        guard force || state != lastProjectionState else { return }
        guard let projection = NativeSceneProjection(renderer: self, logicalSize: bounds.size) else {
            // A zero viewport is normal while the view is first being attached.
            // Clear previous geometry so stale camera-facing quads never remain.
            for node in curveNodes.values { node.geometry = nil }
            return
        }
        var notes: [String] = []
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        for source in curveSources {
            guard let node = curveNodes[source.id] else { continue }
            do {
                let mesh = try projection.ribbon(for: source)
                let material = NativeSceneColors.material(colors: mesh.colors)
                material.isDoubleSided = true
                node.geometry = try projection.geometry(mesh, material: material)
                notes.append(contentsOf: mesh.diagnostics.map { source.title + "：" + $0 })
            } catch {
                node.geometry = nil
                notes.append(source.title + "：" + error.localizedDescription)
            }
        }
        SCNTransaction.commit()
        ribbonGeometryUpdates += 1
        lastProjectionState = state
        publishDiagnostics(notes)
        setNeedsDisplay(bounds)
    }

    func stopCurveUpdates() {
        displayUpdates?.invalidate()
        displayUpdates = nil
    }

    func stopCameraObservation() {
        cancelCameraMotion()
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
    }

    /// Stop coasting when the system preference changes. Do not finish an
    /// in-progress pointer gesture or discard its pending undo transaction.
    func applyReduceMotion(_ enabled: Bool) {
        let controller = defaultCameraController
        if enabled && controller.isInertiaRunning { controller.stopInertia() }
        let allowInertia = !enabled
        if controller.inertiaEnabled != allowInertia { controller.inertiaEnabled = allowInertia }
    }

    func cancelCameraMotion() {
        defaultCameraController.stopInertia()
        pointerActive = false; gestureActive = false; pointerOrigin = nil
        pointerMoved = false; pendingClick = nil
        if cameraInteractionActive {
            cameraInteractionActive = false
            onCameraInteractionEnded?()
        }
        lastCameraSample = nil
        updateDisplayLink()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        lastProjectionState = nil
        if window == nil { stopCameraObservation() }
        else { installCameraObservation() }
        updateDisplayLink()
        refreshCurveGeometry()
    }

    override func layout() {
        super.layout()
        refreshCurveGeometry()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        lastProjectionState = nil
        refreshCurveGeometry()
    }

    private func updateDisplayLink() {
        guard window != nil, !curveSources.isEmpty || cameraInteractionActive else { stopCurveUpdates(); return }
        guard displayUpdates == nil else { return }
        let link = displayLink(target: displayTarget, selector: #selector(DisplayTarget.tick(_:)))
        link.add(to: .main, forMode: .common)
        displayUpdates = link
    }

    private func installCameraObservation() {
        guard eventMonitor == nil else { return }
        // A local monitor observes events before SceneKit's own recognizers;
        // it returns each event untouched, preserving all system camera controls.
        // Samples are taken on the next display frame after those controls run.
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp,
            .rightMouseDown, .rightMouseDragged, .rightMouseUp,
            .otherMouseDown, .otherMouseDragged, .otherMouseUp, .scrollWheel, .magnify, .rotate, .smartMagnify]
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.observeCameraEvent(event) }
            return event
        }
    }

    private func observeCameraEvent(_ event: NSEvent) {
        guard event.window === window, window != nil, allowsCameraControl else { return }
        let location = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(location)
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            guard inside else { return }
            pointerActive = true; pointerOrigin = location; pointerMoved = false; pendingClick = nil
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            guard pointerActive else { return }
            if let start = pointerOrigin, hypot(location.x - start.x, location.y - start.y) >= 3 { pointerMoved = true }
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            guard pointerActive else { return }
            if event.type == .leftMouseUp, !pointerMoved, inside { pendingClick = location }
            pointerActive = false
        case .scrollWheel, .magnify, .rotate, .smartMagnify:
            guard inside || gestureActive else { return }
            gestureActive = !event.phase.intersection([.began, .changed, .mayBegin]).isEmpty
                || !event.momentumPhase.intersection([.began, .changed]).isEmpty
            pendingClick = nil
        default: return
        }
        lastInputTime = ProcessInfo.processInfo.systemUptime
        if !cameraInteractionActive {
            lastCameraSample = try? NativeSceneCamera.capture(from: self)
            cameraInteractionActive = true
            onCameraInteractionBegan?()
            updateDisplayLink()
        }
    }

    private func sampleCameraMotion() {
        guard cameraInteractionActive else { return }
        do {
            let current = try NativeSceneCamera.capture(from: self)
            if current != lastCameraSample {
                guard onCameraSample?(current) != false else { cancelCameraMotion(); return }
                lastCameraSample = current
            }
        } catch {
            onCameraError?(error.localizedDescription)
            cancelCameraMotion()
            return
        }
        guard !pointerActive, !gestureActive, !defaultCameraController.isInertiaRunning,
              ProcessInfo.processInfo.systemUptime - lastInputTime >= 0.16 else { return }
        let click = pendingClick
        cancelCameraMotion()
        if let click {
            // Resolve the frontmost mathematical member. Axes and camera nodes
            // have no identity; list paths are never inferred from draw order.
            let hits = hitTest(click, options: [.searchMode: SCNHitTestSearchMode.all.rawValue])
            if let member = hits.compactMap({ NativeSceneHitIdentity.member(of: $0.node) }).first {
                onObjectClick?(member)
            }
        }
    }

    private func projectionState(_ node: SCNNode, optics: SCNCamera) -> [Double] {
        func matrix(_ value: SCNMatrix4) -> [Double] {
            [value.m11, value.m12, value.m13, value.m14, value.m21, value.m22, value.m23, value.m24,
             value.m31, value.m32, value.m33, value.m34, value.m41, value.m42, value.m43, value.m44].map(Double.init)
        }
        var result = matrix(node.worldTransform)
        result.append(contentsOf: matrix(node.presentation.worldTransform))
        result.append(contentsOf: matrix(optics.projectionTransform))
        result.append(contentsOf: [Double(bounds.width), Double(bounds.height), Double(window?.backingScaleFactor ?? 1),
            Double(currentViewport.width), Double(currentViewport.height), Double(currentViewport.minX), Double(currentViewport.minY),
            Double(optics.zNear), Double(optics.zFar), Double(optics.fieldOfView), Double(optics.focalLength), Double(optics.orthographicScale),
            optics.usesOrthographicProjection ? 1 : 0])
        return result
    }

    private func publishDiagnostics(_ notes: [String]) {
        guard notes != latestDiagnostics else { return }
        latestDiagnostics = notes
        let generation = UUID()
        diagnosticsGeneration = generation
        Task { @MainActor [weak self] in
            guard let self, self.diagnosticsGeneration == generation else { return }
            self.onRibbonDiagnostics?(notes)
        }
    }

    /// The display link retains this target, which holds the view weakly. A
    /// detached/deallocated window therefore cannot create a retaining loop.
    @MainActor private final class DisplayTarget: NSObject {
        weak var owner: NativePlotSceneView?
        init(owner: NativePlotSceneView) { self.owner = owner }
        @objc func tick(_ link: CADisplayLink) {
            guard let owner else { link.invalidate(); return }
            owner.sampleCameraMotion()
            owner.refreshCurveGeometry()
        }
    }
}
#endif
