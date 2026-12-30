import XCTest
@testable import AxiomPlot

final class PlotTests: XCTestCase {
    func testExplicitCurveAndNonGridPoleAreSeparated() throws {
        let bounds = PlotBounds2D(xMin: -2, xMax: 2, yMin: -10, yMax: 10)
        let line = try PlotSampler2D.explicit(bounds: bounds) { $0 * $0 }
        XCTAssertEqual(line.segments.count, 1)
        XCTAssertEqual(line.segments.first?.first?.x, -2)
        XCTAssertEqual(line.segments.last?.last?.x, 2)
        let pole = 0.1234567
        let curve = try PlotSampler2D.explicit(bounds: bounds) { 1 / ($0 - pole) }
        XCTAssertGreaterThan(curve.segments.count, 1)
        for segment in curve.segments {
            let xs = segment.map(\.x)
            XCTAssertFalse(xs.min()! < pole && xs.max()! > pole, "A path must not bridge the vertical asymptote.")
        }
    }
    func testUndefinedDomainAndEmptyPlot() throws {
        let curve = try PlotSampler2D.explicit(bounds: PlotBounds2D(xMin: -2, xMax: 2, yMin: -1, yMax: 3)) { sqrt($0) }
        XCTAssertTrue(curve.segments.joined().allSatisfy { $0.x >= 0 && $0.y.isFinite })
        XCTAssertThrowsError(try PlotSampler2D.explicit(bounds: PlotBounds2D()) { _ in Double.nan })
    }
    func testImplicitCircleResidualAndDiscontinuousField() throws {
        let bounds = PlotBounds2D(xMin: -2, xMax: 2, yMin: -2, yMax: 2)
        let circle = try PlotSampler2D.implicit(bounds: bounds, resolution: 48) { x, y in x*x + y*y - 1 }
        XCTAssertGreaterThan(circle.segments.count, 20)
        for p in circle.segments.joined() { XCTAssertLessThan(abs(p.x*p.x + p.y*p.y - 1), 0.001) }
        let noZero = try PlotSampler2D.implicit(bounds: bounds, resolution: 32) { x, _ in 1 / (x - 0.12345) }
        XCTAssertTrue(noZero.segments.isEmpty, "A pole is not a zero-level contour.")
        let empty = try PlotSampler2D.implicit(bounds: bounds) { x, y in x*x + y*y + 1 }
        XCTAssertTrue(empty.segments.isEmpty)
    }
    func testInequalityClippingArea() throws {
        let region = try PlotSampler2D.inequality(bounds: PlotBounds2D(xMin: -2, xMax: 2, yMin: -2, yMax: 2), resolution: 16) { x, _ in x }
        var area = 0.0
        for polygon in region.polygons {
            var twice = 0.0
            for i in polygon.indices { let next = polygon[(i + 1) % polygon.count]; twice += polygon[i].x * next.y - polygon[i].y * next.x }
            area += abs(twice) / 2
        }
        XCTAssertEqual(area, 8, accuracy: 1e-10)
        XCTAssertTrue(region.polygons.joined().allSatisfy { $0.x <= 1e-12 })
    }
    func testPolarAndParametricUseSameCoordinates() throws {
        var evaluations = 0
        let circle = try PlotSampler2D.polar(range: 0...(2 * Double.pi), samples: 128) { _ in evaluations += 1; return 2 }
        for point in circle.segments.joined() { XCTAssertEqual(hypot(point.x, point.y), 2, accuracy: 1e-12) }
        XCTAssertEqual(circle.evaluationCount, evaluations)
        XCTAssertGreaterThan(evaluations, 129, "Continuity probes must be included in the actual callback count.")
    }
    func testParametricSurfaceNormalsAndHole() throws {
        let mesh = try MeshSampler3D.explicit(xRange: -1...1, yRange: -1...1, resolution: 12) { x, y in x + 2*y }
        XCTAssertEqual(mesh.vertices.count, 169)
        XCTAssertEqual(mesh.triangles.count, 288)
        let expected = Point3D(x: -1, y: -2, z: 1).normalized()
        for normal in mesh.normals { XCTAssertGreaterThan(normal.dot(expected), 0.999999) }
        let hole = try MeshSampler3D.explicit(xRange: -1...1, yRange: -1...1, resolution: 12) { x, y in x*x + y*y < 0.2 ? .nan : x+y }
        XCTAssertLessThan(hole.triangles.count, mesh.triangles.count)
        XCTAssertTrue(hole.vertices.allSatisfy(\.isFinite))
    }
    func testImplicitSphereMeshHasValidFacesAndApproximateRadius() throws {
        let mesh = try MeshSampler3D.implicit(bounds: PlotBounds3D(xMin: -1.5, xMax: 1.5, yMin: -1.5, yMax: 1.5, zMin: -1.5, zMax: 1.5), resolution: 20) { x, y, z in x*x+y*y+z*z-1 }
        XCTAssertGreaterThan(mesh.triangles.count, 100)
        XCTAssertEqual(mesh.normals.count, mesh.vertices.count)
        for p in mesh.vertices { XCTAssertEqual(p.length, 1, accuracy: 0.02) }
        for t in mesh.triangles {
            XCTAssertTrue(mesh.vertices.indices.contains(t.a) && mesh.vertices.indices.contains(t.b) && mesh.vertices.indices.contains(t.c))
            let face = (mesh.vertices[t.b] - mesh.vertices[t.a]).cross(mesh.vertices[t.c] - mesh.vertices[t.a])
            XCTAssertGreaterThan(face.length, 0)
        }
    }
    func testTangentPlaneAndCrossSection() throws {
        let plane = try MeshSampler3D.tangentPlane(at: Point3D(x: 1, y: 0, z: 0)) { x,y,z in x*x+y*y+z*z-1 }
        XCTAssertEqual(plane.normal.x, 1, accuracy: 1e-8)
        XCTAssertEqual(plane.offset, 1, accuracy: 1e-8)
        XCTAssertEqual(plane.normal.dot(plane.basisU), 0, accuracy: 1e-12)
        XCTAssertThrowsError(try MeshSampler3D.tangentPlane(at: Point3D(x: 0,y: 0,z: 0)) { x,y,z in x*x+y*y+z*z })
        let section = try MeshSampler3D.crossSection(axis: .z, value: 0, bounds: PlotBounds2D(xMin: -2,xMax: 2,yMin: -2,yMax: 2), resolution: 32) { x,y,z in x*x+y*y+z*z-1 }
        XCTAssertFalse(section.segments.isEmpty)
    }
    func testImplicit3DRejectsPoleAndRetainsSampledTangentialPlane() throws {
        let bounds = PlotBounds3D(xMin:-1,xMax:1,yMin:-1,yMax:1,zMin:-1,zMax:1)
        let pole = try MeshSampler3D.implicit(bounds:bounds,resolution:8) { x,_,_ in 1 / (x-0.12345) }
        XCTAssertTrue(pole.triangles.isEmpty,"A pole cannot be returned as a zero-level surface.")
        let plane = try MeshSampler3D.implicit(bounds:bounds,resolution:8) { x,_,_ in x*x }
        XCTAssertFalse(plane.triangles.isEmpty)
        XCTAssertTrue(plane.vertices.allSatisfy { abs($0.x) < 1e-12 })
    }
    func testSpatialInequalityVolumeAndBoundsValidation() throws {
        let region = try MeshSampler3D.inequality(bounds: PlotBounds3D(xMin: -1,xMax: 1,yMin: -1,yMax: 1,zMin: -1,zMax: 1), resolution: 12) { x,_,_ in x }
        XCTAssertEqual(region.estimatedVolume, 4, accuracy: 1e-10)
        XCTAssertThrowsError(try PlotSampler2D.implicit(bounds: PlotBounds2D(xMin: 2,xMax: 1)) { x,y in x+y })
    }
}
