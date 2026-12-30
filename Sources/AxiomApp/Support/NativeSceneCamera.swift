#if os(macOS)
import Foundation
import ObjectiveC
import SceneKit
import AxiomDocument
import AxiomAutomation

/// The only axis conversion between the open camera model and SceneKit. Read
/// the view's active pointOfView, including a controller-created camera, instead
/// of the initial named node. An independent orbit target never replaces roll.
@MainActor enum NativeSceneCamera {
    private static let toScene = CameraOrientation(x: -sqrt(0.5), y: 0, z: 0, w: sqrt(0.5))
    private static let fromScene = CameraOrientation(x: sqrt(0.5), y: 0, z: 0, w: sqrt(0.5))

    static func apply(_ configuration: CameraConfiguration, to view: SCNView) throws {
        let configuration = try configuration.validated()
        guard let scene = view.scene else { throw DocumentError.invalid("The native plot has no scene") }
        let orientation = try toScene.multiplied(by: WorkspaceCameras.orientation(for: configuration)).normalized()
        view.defaultCameraController.stopInertia()
        let node: SCNNode
        if let active = view.pointOfView, active.camera != nil { node = active }
        else {
            node = SCNNode(); node.name = "camera"; node.camera = SCNCamera()
            scene.rootNode.addChildNode(node)
            view.pointOfView = node
        }
        guard let optics = node.camera else { throw DocumentError.invalid("The active native camera has no optics") }
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        node.worldPosition = sceneVector(configuration.position)
        node.worldOrientation = SCNQuaternion(Float(orientation.x), Float(orientation.y), Float(orientation.z), Float(orientation.w))
        optics.usesOrthographicProjection = configuration.projection == .orthographic
        optics.projectionDirection = configuration.projectionAxis == .vertical ? .vertical : .horizontal
        optics.fieldOfView = CGFloat(configuration.fieldOfViewDegrees)
        optics.orthographicScale = configuration.orthographicScale
        optics.zNear = configuration.nearClip
        optics.zFar = configuration.farClip
        optics.automaticallyAdjustsZRange = false
        view.defaultCameraController.pointOfView = node
        view.defaultCameraController.target = sceneVector(configuration.target)
        view.defaultCameraController.worldUp = sceneVector(configuration.up)
        SCNTransaction.commit()
    }

    static func capture(from view: SCNView) throws -> CameraConfiguration {
        guard let node = view.pointOfView, let optics = node.camera else {
            throw DocumentError.invalid("The native plot has no active camera")
        }
        let rotation = node.worldOrientation
        let native = CameraOrientation(x: Double(rotation.x), y: Double(rotation.y), z: Double(rotation.z), w: Double(rotation.w))
        let orientation = try fromScene.multiplied(by: native.normalized()).normalized()
        return try CameraConfiguration(position: mathematicalVector(node.worldPosition),
            target: mathematicalVector(view.defaultCameraController.target),
            up: mathematicalVector(view.defaultCameraController.worldUp), orientation: orientation,
            projection: optics.usesOrthographicProjection ? .orthographic : .perspective,
            projectionAxis: optics.projectionDirection == .horizontal ? .horizontal : .vertical,
            fieldOfViewDegrees: Double(optics.fieldOfView), orthographicScale: optics.orthographicScale,
            nearClip: optics.zNear, farClip: optics.zFar).validated()
    }

    static func sceneVector(_ value: CameraVector3) -> SCNVector3 {
        SCNVector3(Float(value.x), Float(value.z), Float(-value.y))
    }

    static func mathematicalVector(_ value: SCNVector3) -> CameraVector3 {
        .init(x: Double(value.x), y: -Double(value.z), z: Double(value.y))
    }
}

@MainActor enum NativeSceneHitIdentity {
    // SceneKit has no userData property. Keep the identity attached to the
    // node's lifetime without overwriting names used for scene roles.
    private static var associationKey: UInt8 = 0

    private final class StoredIdentity: NSObject {
        let member: NativePlotMemberID

        init(_ member: NativePlotMemberID) {
            self.member = member
            super.init()
        }
    }

    static func attach(_ identity: NativePlotMemberID, to node: SCNNode) {
        objc_setAssociatedObject(node, &associationKey, StoredIdentity(identity), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func member(of node: SCNNode) -> NativePlotMemberID? {
        var current: SCNNode? = node
        while let item = current {
            if let stored = objc_getAssociatedObject(item, &associationKey) as? StoredIdentity {
                return stored.member
            }
            current = item.parent
        }
        return nil
    }
}
#endif
