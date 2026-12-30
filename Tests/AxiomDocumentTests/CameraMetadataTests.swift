import XCTest
@testable import AxiomDocument

final class CameraMetadataTests: XCTestCase {
    func testOldSettingsKeepDefaultCameraAndExplicitStateRoundTrips() throws {
        let source = WorkspaceDocument()
        let encoded = try DocumentCodec.encode(source)
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("camera3D"))
        XCTAssertNil(try DocumentCodec.decode(encoded).settings.camera3D)
        var changed = source
        changed.settings.camera3D = .init(position: .init(x: 3, y: -2, z: 1),
            target: .init(x: 0.5, y: 0, z: -0.25), orientation: .init(x: 0.5, y: 0.5, z: 0.5, w: 0.5),
            projection: .orthographic, projectionAxis: .horizontal, fieldOfViewDegrees: 65,
            orthographicScale: 3, nearClip: 0.01, farClip: 200)
        XCTAssertEqual(try DocumentCodec.decode(DocumentCodec.encode(changed)), changed)
    }

    func testDegenerateOrUnrenderableCameraStateIsRejected() throws {
        var camera = CameraConfiguration()
        camera.position = camera.target
        XCTAssertThrowsError(try camera.validated())
        camera = .init(position: .init(x: 1, y: 1, z: 1), target: .init(x: 1 + 1e-12, y: 1, z: 1))
        XCTAssertThrowsError(try camera.validated())
        camera = .init(up: .zero)
        XCTAssertThrowsError(try camera.validated())
        camera = .init(position: .init(x: 0, y: 0, z: 1))
        XCTAssertThrowsError(try camera.validated())
        camera.orientation = .init(x: 0, y: 0, z: 0, w: 1)
        XCTAssertNoThrow(try camera.validated()) // Explicit orientation has priority over look-at up.
        camera.orientation = .init(x: 0, y: 0, z: 0, w: 0)
        XCTAssertThrowsError(try camera.validated())
        for near in [0.0, -1, .infinity] {
            camera = .init(nearClip: near)
            XCTAssertThrowsError(try camera.validated())
        }
        camera = .init(nearClip: 1, farClip: 1 + 1e-12)
        XCTAssertThrowsError(try camera.validated())
        camera = .init(orthographicScale: 1e-100)
        XCTAssertThrowsError(try camera.validated())
        camera = .init(fieldOfViewDegrees: 180)
        XCTAssertThrowsError(try camera.validated())
    }
}
