import XCTest
import AxiomDocument
@testable import AxiomAutomation

final class WorkspaceCameraTests: XCTestCase {
    private func assertVector(_ value: CameraVector3, _ expected: CameraVector3,
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(value.x, expected.x, accuracy: 1e-12, file: file, line: line)
        XCTAssertEqual(value.y, expected.y, accuracy: 1e-12, file: file, line: line)
        XCTAssertEqual(value.z, expected.z, accuracy: 1e-12, file: file, line: line)
    }

    func testLookAtUsesKnownCyclicBasisAndExplicitOrientationWins() throws {
        var camera = CameraConfiguration(position: .init(x: 1, y: 0, z: 0))
        let orientation = try WorkspaceCameras.orientation(for: camera)
        // The basis is the 120 degree cyclic rotation x→y→z→x.
        XCTAssertEqual(orientation.x, 0.5, accuracy: 1e-12)
        XCTAssertEqual(orientation.y, 0.5, accuracy: 1e-12)
        XCTAssertEqual(orientation.z, 0.5, accuracy: 1e-12)
        XCTAssertEqual(orientation.w, 0.5, accuracy: 1e-12)
        assertVector(orientation.rotating(.init(x: 0, y: 0, z: -1)), .init(x: -1, y: 0, z: 0))
        camera.orientation = .init(x: 0, y: 0, z: 0, w: 1)
        let explicit = try WorkspaceCameras.orientation(for: camera)
        assertVector(explicit.rotating(.init(x: 0, y: 0, z: -1)), .init(x: 0, y: 0, z: -1))
        XCTAssertEqual(camera.target, .zero)
    }

    func testOrbitAndZoomHaveAnalyticalPositionsWithoutUIOnlyMath() throws {
        let camera = CameraConfiguration(position: .init(x: 1, y: 0, z: 0))
        let document = try WorkspaceCameras.set(camera, in: WorkspaceDocument())
        let horizontal = try WorkspaceCameras.get(in: WorkspaceCameras.move(in: document, horizontalDegrees: 90)).camera
        assertVector(horizontal.position, .init(x: 0, y: 1, z: 0))
        assertVector(try WorkspaceCameras.orientation(for: horizontal).rotating(.init(x: 0, y: 0, z: -1)), .init(x: 0, y: -1, z: 0))
        let vertical = try WorkspaceCameras.get(in: WorkspaceCameras.move(in: document, verticalDegrees: 90)).camera
        assertVector(vertical.position, .init(x: 0, y: 0, z: 1))
        let zoomed = try WorkspaceCameras.get(in: WorkspaceCameras.move(in: document, zoomFactor: 0.5,
            translation: .init(x: 0, y: 2, z: 0))).camera
        assertVector(zoomed.position, .init(x: 0.5, y: 2, z: 0))
        assertVector(zoomed.target, .init(x: 0, y: 2, z: 0))
        var orthographic = document
        orthographic.settings.camera3D?.projection = .orthographic
        orthographic.settings.camera3D?.orthographicScale = 3
        let orthoZoom = try WorkspaceCameras.get(in: WorkspaceCameras.move(in: orthographic, zoomFactor: 0.5)).camera
        assertVector(orthoZoom.position, camera.position)
        XCTAssertEqual(orthoZoom.orthographicScale, 1.5)
        XCTAssertEqual(try WorkspaceCameras.move(in: document), document)
    }

    func testLargeBoundsKeepNormalizedStateAndReportDocumentProvenance() throws {
        let settings = WorkspaceSettings(xMin: -1e100, xMax: 1e100, yMin: -2e99, yMax: 2e99,
                                         zMin: -3e99, zMax: 3e99)
        let document = WorkspaceDocument(settings: settings)
        let snapshot = try WorkspaceCameras.get(in: document)
        XCTAssertTrue(snapshot.isDefault)
        XCTAssertEqual(snapshot.source, "documentConfiguration")
        XCTAssertEqual(snapshot.normalization.center, .zero)
        XCTAssertEqual(snapshot.normalization.span, 2e100)
        XCTAssertEqual(snapshot.camera.coordinateSpace, .normalizedPlot)
        XCTAssertEqual(snapshot.camera.position, .init(x: 1.1, y: -1.1, z: 0.9))
        XCTAssertNil(document.settings.camera3D)
    }

    func testStructuredAdapterPersistsCameraAndHonorsRevisionConflicts() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DocumentStore(), url = directory.appendingPathComponent("camera.axiom")
        let saved = try store.save(WorkspaceDocument(), to: url)
        let service = AutomationService(rootURL: directory)
        let camera = CameraConfiguration(position: .init(x: 1, y: 0, z: 0), projection: .orthographic, orthographicScale: 2)
        let request = AutomationRequest(operation: "camera.set", arguments: ["path": .string("camera.axiom"),
            "expectedRevision": .string(saved.revision.uuidString), "camera": try .from(camera)])
        let changed = try service.cameraOperation(request).decode(WorkspaceDocument.self)
        XCTAssertNotEqual(changed.revision, saved.revision)
        XCTAssertEqual(changed.settings.camera3D, camera)
        XCTAssertEqual(try store.load(from: url), changed)
        XCTAssertThrowsError(try service.cameraOperation(request))
        let read = try service.cameraOperation(.init(operation: "camera.get", arguments: ["path": .string("camera.axiom")])).decode(CameraSnapshot.self)
        XCTAssertFalse(read.isDefault)
        XCTAssertEqual(read.camera, camera)
        let reset = try service.cameraOperation(.init(operation: "camera.reset", arguments: ["document": try .from(changed)])).decode(WorkspaceDocument.self)
        XCTAssertNil(reset.settings.camera3D)
        XCTAssertTrue(try WorkspaceCameras.get(in: reset).isDefault)
    }
}
