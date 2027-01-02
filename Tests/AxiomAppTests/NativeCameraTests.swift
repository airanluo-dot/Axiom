import Foundation
import Testing
import AxiomDocument
import AxiomAutomation
@testable import AxiomApp

@Test @MainActor func nativeCameraGestureKeepsOneTransactionAndUsesActualAutosaveRevision() throws {
    var stored = WorkspaceDocument()
    var started: [UUID] = [], ended: [UUID] = [], predecessors: [UUID] = []
    let session = NativeCameraSession(document: stored, begin: { _ in
        let token = UUID(); started.append(token); return token
    }, update: { token, proposed, expected in
        #expect(started.contains(token) && expected == stored)
        predecessors.append(expected.revision)
        stored = proposed
        stored.revision = UUID() // The native autosave adapter owns this revision.
        return stored
    }, end: { ended.append($0) })
    session.start()
    session.start()
    let first = try WorkspaceCameras.move(in: stored, horizontalDegrees: 15).settings.camera3D!
    #expect(try session.record(first))
    #expect(session.document.revision == stored.revision)
    #expect(!session.receive(stored))
    let firstRevision = stored.revision
    let second = try WorkspaceCameras.move(in: stored, rollDegrees: 23, zoomFactor: 0.8).settings.camera3D!
    #expect(try session.record(second))
    #expect(predecessors.last == firstRevision)
    #expect(started.count == 1 && ended.isEmpty)
    #expect(try session.record(second))
    #expect(predecessors.count == 2)
    session.finish()
    session.finish()
    #expect(ended == started && session.token == nil)
    #expect(stored.settings.camera3D == second)
}

@Test @MainActor func nativeCameraExternalEditAndRejectedSampleCannotReplayOldInertia() throws {
    let original = WorkspaceDocument(variables: ["a": 1])
    var updates = 0, ends = 0
    let session = NativeCameraSession(document: original, begin: { _ in UUID() }, update: { _, _, _ in
        updates += 1; return nil
    }, end: { _ in ends += 1 })
    session.start()
    let moved = try WorkspaceCameras.move(in: original, horizontalDegrees: 15).settings.camera3D!
    #expect(try !session.record(moved))
    #expect(session.token == nil && ends == 1 && session.document == original)
    #expect(try !session.record(moved))
    #expect(updates == 1)
    session.start()
    var outside = original
    outside.variables["a"] = 100
    outside.revision = UUID()
    #expect(session.receive(outside))
    #expect(session.document == outside && session.token == nil && ends == 2)
    #expect(try !session.record(moved))
    #expect(updates == 1 && session.document.variables["a"] == 100)
}

@Test func nativeCameraPoseDoesNotResampleMathematicsButBoundsAndDataDo() throws {
    var original = WorkspaceDocument(blocks: [MathBlock(kind: .plot3D, source: "x^2+y^2")], variables: ["a": 1])
    let moved = try WorkspaceCameras.move(in: original, horizontalDegrees: 15, zoomFactor: 0.7)
    #expect(NativeCameraSession.geometryInput(original) == NativeCameraSession.geometryInput(moved))
    original.settings.xMax = 17
    #expect(NativeCameraSession.geometryInput(original) != NativeCameraSession.geometryInput(moved))
    original.settings.xMax = moved.settings.xMax
    original.variables["a"] = 2
    #expect(NativeCameraSession.geometryInput(original) != NativeCameraSession.geometryInput(moved))
    original.variables = moved.variables
    original.settings.randomSeed = "7"
    #expect(NativeCameraSession.geometryInput(original) != NativeCameraSession.geometryInput(moved))
}

@Test @MainActor func nativeCameraRejectsSameRevisionOutsideEditBeforeViewReceivesIt() throws {
    let original = WorkspaceDocument(variables: ["a": 1])
    var stored = original
    var ended = 0
    let session = NativeCameraSession(document: original, begin: { _ in UUID() }, update: { _, proposed, expected in
        guard expected == stored else { return nil }
        stored = proposed
        return stored
    }, end: { _ in ended += 1 })
    session.start()
    // The file presenter has received new content but SceneKit has not yet
    // received the SwiftUI update. Revision-only leases would overwrite a=2.
    stored.variables["a"] = 2
    let camera = try WorkspaceCameras.move(in: original, horizontalDegrees: 15).settings.camera3D!
    #expect(stored.revision == original.revision)
    #expect(try !session.record(camera))
    #expect(stored.variables["a"] == 2 && session.token == nil && ended == 1)
    #expect(session.receive(stored))
    #expect(session.document == stored)
}

#if os(macOS)
import AppKit
import SceneKit

private func expectVector(_ actual: CameraVector3, _ expected: CameraVector3, tolerance: Double = 1e-6) {
    #expect(abs(actual.x - expected.x) < tolerance)
    #expect(abs(actual.y - expected.y) < tolerance)
    #expect(abs(actual.z - expected.z) < tolerance)
}

@Test @MainActor func nativeCameraRoundtripPreservesRollProjectionOpticsAndIndependentTarget() throws {
    let view = SCNView(frame: CGRect(x: 0, y: 0, width: 640, height: 480))
    view.scene = SCNScene()
    let rotation = try CameraOrientation.rotation(axis: .init(x: 0.3, y: 0.5, z: 0.2), radians: 1.2)
    let source = CameraConfiguration(position: .init(x: 1.2, y: -3.4, z: 2.5),
        target: .init(x: 0.4, y: 0.7, z: -0.2), up: .init(x: 0, y: 0, z: 1),
        orientation: rotation, projection: .orthographic, projectionAxis: .horizontal,
        fieldOfViewDegrees: 73, orthographicScale: 2.75, nearClip: 0.02, farClip: 250)
    try NativeSceneCamera.apply(source, to: view)
    let captured = try NativeSceneCamera.capture(from: view)
    expectVector(captured.position, source.position)
    expectVector(captured.target, source.target)
    expectVector(captured.up, source.up)
    let actualOrientation = try #require(captured.orientation)
    for axis in [CameraVector3(x: 1, y: 0, z: 0), .init(x: 0, y: 1, z: 0), .init(x: 0, y: 0, z: -1)] {
        expectVector(actualOrientation.rotating(axis), rotation.rotating(axis))
    }
    #expect(captured.projection == .orthographic && captured.projectionAxis == .horizontal)
    #expect(abs(captured.fieldOfViewDegrees - 73) < 1e-6 && captured.orthographicScale == 2.75)
    #expect(captured.nearClip == 0.02 && captured.farClip == 250)
    #expect(view.defaultCameraController.pointOfView === view.pointOfView)
}

@Test @MainActor func nativeCameraReadsControllerCreatedPointOfViewAndActualFOV() throws {
    let view = SCNView(frame: .zero)
    view.scene = SCNScene()
    try NativeSceneCamera.apply(CameraConfiguration(), to: view)
    let initial = try #require(view.pointOfView)
    let live = initial.clone()
    live.name = "controller-created-camera"
    live.camera = SCNCamera()
    live.camera?.fieldOfView = 31
    live.camera?.zNear = 0.01
    live.camera?.zFar = 500
    live.worldPosition = SCNVector3(2, 3, 4)
    live.worldOrientation = SCNQuaternion(0, 0, 0, 1)
    view.scene?.rootNode.addChildNode(live)
    view.pointOfView = live
    view.defaultCameraController.target = SCNVector3(0.1, 0.2, 0.3)
    let captured = try NativeSceneCamera.capture(from: view)
    expectVector(captured.position, .init(x: 2, y: -4, z: 3))
    expectVector(captured.target, .init(x: 0.1, y: -0.3, z: 0.2))
    #expect(abs(captured.fieldOfViewDegrees - 31) < 1e-6)
    #expect(view.pointOfView !== initial)
    expectVector(try #require(captured.orientation).rotating(.init(x: 0, y: 0, z: -1)), .init(x: 0, y: 1, z: 0))
}

@Test @MainActor func nativeCameraRejectsInvalidPoseWithoutReplacingTheView() throws {
    let view = SCNView(frame: .zero)
    view.scene = SCNScene()
    try NativeSceneCamera.apply(CameraConfiguration(), to: view)
    let before = try NativeSceneCamera.capture(from: view)
    var invalid = before
    invalid.nearClip = invalid.farClip
    #expect(throws: (any Error).self) { try NativeSceneCamera.apply(invalid, to: view) }
    #expect(try NativeSceneCamera.capture(from: view) == before)
}

@Test @MainActor func native3DHitIdentityRetainsNestedPathsAcrossGeometryChildren() {
    let parent = SCNNode(), child = SCNNode(), unrelated = SCNNode()
    parent.name = "surface"
    child.name = "curve-ribbon"
    parent.addChildNode(child)
    let first = NativePlotMemberID(blockID: UUID(), path: [3, 1])
    NativeSceneHitIdentity.attach(first, to: parent)
    #expect(NativeSceneHitIdentity.member(of: child) == first)
    #expect(NativeSceneHitIdentity.member(of: unrelated) == nil)
    let second = NativePlotMemberID(blockID: first.blockID, path: [1, 7])
    NativeSceneHitIdentity.attach(second, to: child)
    #expect(NativeSceneHitIdentity.member(of: child) == second)
    #expect(NativeSceneHitIdentity.member(of: parent) == first)
    #expect(parent.name == "surface" && child.name == "curve-ribbon")
    let replacement = NativePlotMemberID(blockID: UUID(), path: [])
    NativeSceneHitIdentity.attach(replacement, to: child)
    #expect(NativeSceneHitIdentity.member(of: child) == replacement)
    #expect(NativeSceneHitIdentity.member(of: parent) == first)
}
#endif
