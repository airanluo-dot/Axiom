import Foundation

public enum CameraCoordinateSpace: String, Codable, Sendable { case normalizedPlot }
public enum CameraProjection: String, Codable, Sendable, CaseIterable { case perspective, orthographic }
public enum CameraProjectionAxis: String, Codable, Sendable, CaseIterable { case vertical, horizontal }

public struct CameraVector3: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double
    public init(x: Double, y: Double, z: Double) { self.x = x; self.y = y; self.z = z }
    public static let zero = Self(x: 0, y: 0, z: 0)
    public var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }
    public var length: Double { hypot(hypot(x, y), z) }
    public func adding(_ other: Self) -> Self { .init(x: x + other.x, y: y + other.y, z: z + other.z) }
    public func subtracting(_ other: Self) -> Self { .init(x: x - other.x, y: y - other.y, z: z - other.z) }
    public func scaled(_ factor: Double) -> Self { .init(x: x * factor, y: y * factor, z: z * factor) }
    public func dot(_ other: Self) -> Double { x * other.x + y * other.y + z * other.z }
    public func cross(_ other: Self) -> Self {
        .init(x: y * other.z - z * other.y, y: z * other.x - x * other.z, z: x * other.y - y * other.x)
    }
    public func normalized() throws -> Self {
        let scale = max(abs(x), max(abs(y), abs(z)))
        guard isFinite, scale > 0 else { throw DocumentError.invalid("A camera direction must be finite and nonzero") }
        let scaled = CameraVector3(x: x / scale, y: y / scale, z: z / scale)
        guard scaled.isFinite else { throw DocumentError.invalid("The camera direction is too small to normalize") }
        return scaled.scaled(1 / scaled.length)
    }
}

/// Rotation from camera-local axes (+x right, +y up, -z forward) into the
/// normalized mathematical plot axes. It is not a SceneKit-axis quaternion.
public struct CameraOrientation: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double
    public var w: Double
    public init(x: Double, y: Double, z: Double, w: Double) { self.x = x; self.y = y; self.z = z; self.w = w }
    public var norm: Double { hypot(hypot(x, y), hypot(z, w)) }
    public func normalized() throws -> Self {
        let norm = norm
        guard [x, y, z, w, norm].allSatisfy(\.isFinite), norm > 0 else {
            throw DocumentError.invalid("Camera orientation must be a nonzero finite quaternion")
        }
        // q and -q encode the same rotation. Canonical signs make persisted
        // native samples stable when a platform chooses the other equivalent sign.
        let sign = w < 0 ? -1.0 : 1.0
        return .init(x: sign * x / norm, y: sign * y / norm, z: sign * z / norm, w: sign * w / norm)
    }
    public func multiplied(by b: Self) -> Self {
        .init(x: w * b.x + x * b.w + y * b.z - z * b.y,
              y: w * b.y - x * b.z + y * b.w + z * b.x,
              z: w * b.z + x * b.y - y * b.x + z * b.w,
              w: w * b.w - x * b.x - y * b.y - z * b.z)
    }
    public func rotating(_ vector: CameraVector3) -> CameraVector3 {
        let axis = CameraVector3(x: x, y: y, z: z)
        let first = axis.cross(vector), second = axis.cross(first)
        return vector.adding(first.scaled(2 * w)).adding(second.scaled(2))
    }
    public static func rotation(axis: CameraVector3, radians: Double) throws -> Self {
        let axis = try axis.normalized()
        guard radians.isFinite else { throw DocumentError.invalid("A camera rotation angle must be finite") }
        let sine = sin(radians / 2)
        return .init(x: axis.x * sine, y: axis.y * sine, z: axis.z * sine, w: cos(radians / 2))
    }
}

/// This state describes the same normalized world used by the native renderer.
/// The plot center is (0,0,0); one unit is the largest x/y/z bounds span. x/y/z
/// retain mathematical axes. SceneKit applies only (x,y,z) -> (x,z,-y).
public struct CameraConfiguration: Codable, Equatable, Sendable {
    public var coordinateSpace: CameraCoordinateSpace
    public var position: CameraVector3
    public var target: CameraVector3
    /// Orbit/reference up. When orientation is absent it is also the look-at up.
    public var up: CameraVector3
    /// When present, orientation alone determines viewing direction and roll.
    /// target remains the independent orbit focus; it cannot override orientation.
    public var orientation: CameraOrientation?
    public var projection: CameraProjection
    public var projectionAxis: CameraProjectionAxis
    public var fieldOfViewDegrees: Double
    public var orthographicScale: Double
    public var nearClip: Double
    public var farClip: Double

    public init(coordinateSpace: CameraCoordinateSpace = .normalizedPlot,
                position: CameraVector3 = .init(x: 1.1, y: -1.1, z: 0.9),
                target: CameraVector3 = .zero, up: CameraVector3 = .init(x: 0, y: 0, z: 1),
                orientation: CameraOrientation? = nil, projection: CameraProjection = .perspective,
                projectionAxis: CameraProjectionAxis = .vertical, fieldOfViewDegrees: Double = 48,
                orthographicScale: Double = 1, nearClip: Double = 0.001, farClip: Double = 1000) {
        self.coordinateSpace = coordinateSpace; self.position = position; self.target = target; self.up = up
        self.orientation = orientation; self.projection = projection; self.projectionAxis = projectionAxis
        self.fieldOfViewDegrees = fieldOfViewDegrees; self.orthographicScale = orthographicScale
        self.nearClip = nearClip; self.farClip = farClip
    }

    public func validated() throws -> Self {
        let displayLimit = Double(Float.greatestFiniteMagnitude) / 16
        for vector in [position, target, up] {
            guard vector.isFinite, [vector.x, vector.y, vector.z].allSatisfy({ abs($0) < displayLimit }) else {
                throw DocumentError.invalid("Camera coordinates must fit the finite normalized render space")
            }
        }
        let direction = target.subtracting(position)
        guard direction.length.isFinite, direction.length > 0 else {
            throw DocumentError.invalid("Camera position and target must be distinct finite points")
        }
        guard Float(position.x) != Float(target.x) || Float(position.y) != Float(target.y) || Float(position.z) != Float(target.z) else {
            throw DocumentError.invalid("Camera position and target collapse to the same point at native render precision")
        }
        let normalizedUp = try up.normalized()
        if let orientation {
            guard orientation.norm.isFinite, abs(orientation.norm - 1) <= 1e-5 else {
                throw DocumentError.invalid("Camera orientation must be a finite unit quaternion")
            }
        } else {
            let forward = try direction.normalized()
            guard forward.cross(normalizedUp).length > 1e-8 else {
                throw DocumentError.invalid("Camera look-at direction and up must not be parallel")
            }
        }
        guard fieldOfViewDegrees.isFinite, fieldOfViewDegrees > 0, fieldOfViewDegrees < 180,
              orthographicScale.isFinite, orthographicScale > 0, orthographicScale < displayLimit,
              nearClip.isFinite, farClip.isFinite, nearClip > 0, farClip > nearClip,
              farClip < displayLimit else {
            throw DocumentError.invalid("Camera projection needs a 0...180 degree open field of view, positive finite scale and ordered positive clipping planes")
        }
        guard Float(nearClip) > 0, Float(farClip) > Float(nearClip), Float(orthographicScale) > 0,
              Float(fieldOfViewDegrees) > 0, Float(fieldOfViewDegrees) < 180 else {
            throw DocumentError.invalid("Camera clipping or scale underflows the native render precision")
        }
        return self
    }
}
