import Foundation
import AxiomDocument

public struct CameraNormalization: Codable, Equatable, Sendable {
    public let center: CameraVector3
    public let span: Double
    public let axisMapping: String
}

public struct CameraSnapshot: Codable, Equatable, Sendable {
    public let camera: CameraConfiguration
    public let isDefault: Bool
    /// This API reads stored document configuration; it does not claim to poll
    /// a window or a renderer that may not even be running in this process.
    public let source: String
    public let revision: UUID
    public let normalization: CameraNormalization
}

public enum WorkspaceCameras {
    public static func get(in document: WorkspaceDocument) throws -> CameraSnapshot {
        _ = try document.validated()
        let settings = document.settings
        let span = max(settings.xMax - settings.xMin, max(settings.yMax - settings.yMin, settings.zMax - settings.zMin))
        guard span.isFinite, span > 0 else { throw AutomationError.invalidArgument("The 3D camera needs finite bounds spans") }
        let center = CameraVector3(x: settings.xMin / 2 + settings.xMax / 2,
            y: settings.yMin / 2 + settings.yMax / 2, z: settings.zMin / 2 + settings.zMax / 2)
        return .init(camera: try (settings.camera3D ?? CameraConfiguration()).validated(),
            isDefault: settings.camera3D == nil, source: "documentConfiguration", revision: document.revision,
            normalization: .init(center: center, span: span,
                axisMapping: "normalizedPlot=(mathematicalPoint-center)/span; scene=(normalizedPlot.x, normalizedPlot.z, -normalizedPlot.y)"))
    }

    public static func set(_ camera: CameraConfiguration, in document: WorkspaceDocument) throws -> WorkspaceDocument {
        try Task.checkCancellation()
        var result = document
        result.settings.camera3D = try camera.validated()
        _ = try get(in: result)
        if result != document { result.revision = UUID() }
        return result
    }

    public static func reset(in document: WorkspaceDocument) throws -> WorkspaceDocument {
        try Task.checkCancellation()
        var result = document; result.settings.camera3D = nil
        _ = try get(in: result)
        if result != document { result.revision = UUID() }
        return result
    }

    /// The native menu/keyboard and Agent operations call this same transform.
    /// Angles are camera-control degrees, independent of a document's math angle
    /// setting. Translation is in normalized mathematical plot axes.
    public static func move(in document: WorkspaceDocument, horizontalDegrees: Double = 0,
                            verticalDegrees: Double = 0, rollDegrees: Double = 0,
                            zoomFactor: Double = 1, translation: CameraVector3 = .zero) throws -> WorkspaceDocument {
        try Task.checkCancellation()
        guard [horizontalDegrees, verticalDegrees, rollDegrees, zoomFactor].allSatisfy(\.isFinite),
              zoomFactor > 0, translation.isFinite else {
            throw AutomationError.invalidArgument("Camera movement requires finite angles/translation and a positive finite zoomFactor")
        }
        var camera = try get(in: document).camera
        if horizontalDegrees == 0, verticalDegrees == 0, rollDegrees == 0,
           zoomFactor == 1, translation == .zero { return document }
        var orientation = try self.orientation(for: camera)
        func angle(_ degrees: Double) -> Double { degrees.truncatingRemainder(dividingBy: 360) * (.pi / 180) }
        if horizontalDegrees != 0 {
            let rotation = try CameraOrientation.rotation(axis: camera.up, radians: angle(horizontalDegrees))
            camera.position = camera.target.adding(rotation.rotating(camera.position.subtracting(camera.target)))
            orientation = try rotation.multiplied(by: orientation).normalized()
        }
        if verticalDegrees != 0 {
            let right = orientation.rotating(.init(x: 1, y: 0, z: 0))
            let rotation = try CameraOrientation.rotation(axis: right, radians: -angle(verticalDegrees))
            camera.position = camera.target.adding(rotation.rotating(camera.position.subtracting(camera.target)))
            orientation = try rotation.multiplied(by: orientation).normalized()
        }
        if rollDegrees != 0 {
            let forward = orientation.rotating(.init(x: 0, y: 0, z: -1))
            let rotation = try CameraOrientation.rotation(axis: forward, radians: angle(rollDegrees))
            orientation = try rotation.multiplied(by: orientation).normalized()
        }
        if zoomFactor != 1 {
            if camera.projection == .orthographic { camera.orthographicScale *= zoomFactor }
            else { camera.position = camera.target.adding(camera.position.subtracting(camera.target).scaled(zoomFactor)) }
        }
        camera.position = camera.position.adding(translation)
        camera.target = camera.target.adding(translation)
        camera.orientation = orientation
        return try set(camera, in: document)
    }

    /// Gives one unambiguous orientation. Explicit orientation wins even when
    /// the orbit target is not on the optical axis.
    public static func orientation(for camera: CameraConfiguration) throws -> CameraOrientation {
        _ = try camera.validated()
        if let orientation = camera.orientation { return try orientation.normalized() }
        let forward = try camera.target.subtracting(camera.position).normalized()
        let right = try forward.cross(camera.up.normalized()).normalized()
        let actualUp = right.cross(forward)
        let back = forward.scaled(-1)
        // Orthonormal basis columns map the standard camera-local axes into
        // normalized mathematical world axes. Choose the largest diagonal to
        // avoid cancellation near a half-turn.
        let m00 = right.x, m01 = actualUp.x, m02 = back.x
        let m10 = right.y, m11 = actualUp.y, m12 = back.y
        let m20 = right.z, m21 = actualUp.z, m22 = back.z
        let trace = m00 + m11 + m22
        let result: CameraOrientation
        if trace > 0 {
            let s = 2 * sqrt(trace + 1)
            result = .init(x: (m21 - m12) / s, y: (m02 - m20) / s, z: (m10 - m01) / s, w: s / 4)
        } else if m00 > m11, m00 > m22 {
            let s = 2 * sqrt(1 + m00 - m11 - m22)
            result = .init(x: s / 4, y: (m01 + m10) / s, z: (m02 + m20) / s, w: (m21 - m12) / s)
        } else if m11 > m22 {
            let s = 2 * sqrt(1 + m11 - m00 - m22)
            result = .init(x: (m01 + m10) / s, y: s / 4, z: (m12 + m21) / s, w: (m02 - m20) / s)
        } else {
            let s = 2 * sqrt(1 + m22 - m00 - m11)
            result = .init(x: (m02 + m20) / s, y: (m12 + m21) / s, z: s / 4, w: (m10 - m01) / s)
        }
        return try result.normalized()
    }
}
