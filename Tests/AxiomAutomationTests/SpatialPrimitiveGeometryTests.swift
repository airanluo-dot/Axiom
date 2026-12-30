import XCTest
import AxiomMath
import AxiomPlot
@testable import AxiomAutomation

final class SpatialPrimitiveGeometryTests: XCTestCase {
    private func primitive(_ source: String) throws -> MathSpatialPrimitive {
        try XCTUnwrap(MathEngine().evaluate(source).spatialValue)
    }

    func testTwoDimensionalTriangleIncludesTrueFillAndClosedBoundary() throws {
        let result = try SpatialPrimitiveGeometry.render(primitive("triangle((0,0),(3,0),(0,4))"))
        XCTAssertEqual(result.dimension, 2)
        let region = try XCTUnwrap(result.region2D), boundary = try XCTUnwrap(result.curve2D)
        XCTAssertEqual(region.polygons, [[Point2D(x: 0,y: 0),Point2D(x: 3,y: 0),Point2D(x: 0,y: 4)]])
        XCTAssertEqual(boundary.segments, [region.polygons[0] + [region.polygons[0][0]]])
        let p = region.polygons[0]
        let determinant = (p[1].x-p[0].x)*(p[2].y-p[0].y) - (p[1].y-p[0].y)*(p[2].x-p[0].x)
        XCTAssertEqual(abs(determinant)/2, 6)
        XCTAssertNil(boundary.parameters)
        XCTAssertEqual(boundary.evaluationCount, 0)
        XCTAssertEqual(region.evaluationCount, 0)
        XCTAssertNil(result.mesh3D); XCTAssertNil(result.curve3D); XCTAssertNil(result.point2D)
    }

    func testSpatialTriangleHasOrientedFaceAndActualVertices() throws {
        let result = try SpatialPrimitiveGeometry.render(primitive("triangle((1,0,0),(0,1,0),(0,0,1))"))
        let mesh = try XCTUnwrap(result.mesh3D), boundary = try XCTUnwrap(result.curve3D)
        XCTAssertEqual(mesh.vertices, [Point3D(x: 1,y: 0,z: 0),Point3D(x: 0,y: 1,z: 0),Point3D(x: 0,y: 0,z: 1)])
        XCTAssertEqual(mesh.triangles, [Triangle3D(a: 0,b: 1,c: 2)])
        XCTAssertEqual(boundary.segments, [mesh.vertices + [mesh.vertices[0]]])
        let expected = 1/sqrt(3.0)
        for normal in mesh.normals {
            XCTAssertEqual(normal.x, expected, accuracy: 2e-15)
            XCTAssertEqual(normal.y, expected, accuracy: 2e-15)
            XCTAssertEqual(normal.z, expected, accuracy: 2e-15)
        }
        XCTAssertNil(mesh.parameters); XCTAssertEqual(mesh.evaluationCount, 0)
        let reversed = try SpatialPrimitiveGeometry.render(primitive("triangle((0,1,0),(1,0,0),(0,0,1))"))
        XCTAssertLessThan(try XCTUnwrap(reversed.mesh3D).normals[0].dot(mesh.normals[0]), -0.999999999999)
        let large = try SpatialPrimitiveGeometry.render(primitive("triangle((-1e308,0,0),(1e308,0,0),(0,1e308,0))"))
        XCTAssertEqual(try XCTUnwrap(large.mesh3D).normals, Array(repeating: Point3D(x: 0,y: 0,z: 1), count: 3))
    }

    func testVectorArrowheadsAreIndependentSegmentsAtTheTrueAnchor() throws {
        let options = SpatialPrimitiveRenderOptions(arrowheadWidthRatio: 0.4, arrowheadLength: 0.5)
        let result = try SpatialPrimitiveGeometry.render(primitive("vector((1,2),(5,2))"), options: options)
        let curve = try XCTUnwrap(result.curve2D)
        XCTAssertEqual(curve.segments.count, 3)
        XCTAssertEqual(curve.segments[0], [Point2D(x: 1,y: 2),Point2D(x: 5,y: 2)])
        for (index, y) in [2.2,1.8].enumerated() {
            let arrow = curve.segments[index + 1]
            XCTAssertEqual(arrow.count, 2)
            XCTAssertEqual(arrow[0], Point2D(x: 5,y: 2))
            XCTAssertEqual(arrow[1].x, 4.5, accuracy: 1e-15)
            XCTAssertEqual(arrow[1].y, y, accuracy: 1e-15)
        }
        XCTAssertNil(curve.parameters); XCTAssertEqual(curve.evaluationCount, 0)
        let second = try SpatialPrimitiveGeometry.render(primitive("vector((20,20),(20,23))"), options: options)
        XCTAssertEqual(try XCTUnwrap(second.curve2D).segments[0][0], Point2D(x: 20,y: 20))
        XCTAssertEqual(curve.segments[0].last, Point2D(x: 5,y: 2))

        let three = try SpatialPrimitiveGeometry.render(primitive("vector((1,2,3),(1,2,7))"), options: .init(arrowheadWidthRatio: 0.25, arrowheadLength: 1))
        let spatial = try XCTUnwrap(three.curve3D)
        XCTAssertEqual(spatial.segments.count, 5)
        XCTAssertEqual(spatial.segments[0], [Point3D(x: 1,y: 2,z: 3),Point3D(x: 1,y: 2,z: 7)])
        for head in spatial.segments.dropFirst() {
            XCTAssertEqual(head[0], Point3D(x: 1,y: 2,z: 7))
            XCTAssertEqual(head[1].z, 6)
            XCTAssertEqual(hypot(head[1].x-1,head[1].y-2), 0.25, accuracy: 1e-15)
        }
        XCTAssertNil(spatial.parameters)
    }

    func testSphereMeshIsClosedOutwardAndMatchesItsMathematicalSurface() throws {
        let center = Point3D(x: 1,y: -2,z: 3), radius = 2.0, resolution = 8
        let result = try SpatialPrimitiveGeometry.render(primitive("sphere((1,-2,3),2)"), options: .init(sphereResolution: resolution))
        let mesh = try XCTUnwrap(result.mesh3D)
        XCTAssertEqual(mesh.vertices.count, 114)
        XCTAssertEqual(mesh.triangles.count, 224)
        XCTAssertEqual(mesh.normals.count, mesh.vertices.count)
        XCTAssertEqual(mesh.evaluationCount, 0)
        XCTAssertNil(mesh.parameters); XCTAssertNil(result.point3D); XCTAssertNil(result.curve3D)
        for (point,normal) in zip(mesh.vertices,mesh.normals) {
            XCTAssertTrue(point.isFinite)
            XCTAssertEqual((point-center).length, radius, accuracy: 3e-15)
            XCTAssertEqual(normal.length, 1, accuracy: 1e-15)
            XCTAssertGreaterThan(normal.dot((point-center).normalized()), 0.999999999999)
        }
        // Independent topology checks: each undirected edge belongs to two
        // faces and V-E+F=2. These detect seams, duplicated poles and holes.
        var edges: [String:Int] = [:]
        for face in mesh.triangles {
            XCTAssertTrue([face.a,face.b,face.c].allSatisfy { mesh.vertices.indices.contains($0) })
            for (a,b) in [(face.a,face.b),(face.b,face.c),(face.c,face.a)] {
                edges["\(min(a,b)):\(max(a,b))", default: 0] += 1
            }
            let a = mesh.vertices[face.a], b = mesh.vertices[face.b], c = mesh.vertices[face.c]
            XCTAssertGreaterThan((b-a).cross(c-a).dot(a-center), 0)
        }
        XCTAssertTrue(edges.values.allSatisfy { $0 == 2 })
        XCTAssertEqual(mesh.vertices.count-edges.count+mesh.triangles.count, 2)
        let decoded = try JSONDecoder().decode(SpatialPrimitiveRenderResult.self, from: JSONEncoder().encode(result))
        XCTAssertEqual(decoded.mesh3D?.triangles, mesh.triangles)
        XCTAssertNil(decoded.mesh3D?.parameters)
    }

    func testDegeneratePrimitivesExposePointsOrBoundariesWithoutFalseFaces() throws {
        for source in ["sphere((1,2,3),0)", "segment((1,2,3),(1,2,3))", "vector((1,2,3),(1,2,3))", "triangle((1,2,3),(1,2,3),(1,2,3))"] {
            let result = try SpatialPrimitiveGeometry.render(primitive(source))
            XCTAssertEqual(result.point3D, Point3D(x: 1,y: 2,z: 3), source)
            XCTAssertNil(result.mesh3D); XCTAssertNil(result.curve3D)
            XCTAssertFalse(result.warnings.isEmpty)
        }
        let zero2 = try SpatialPrimitiveGeometry.render(primitive("vector((1,2),(1,2))"))
        XCTAssertEqual(zero2.point2D, Point2D(x: 1,y: 2)); XCTAssertNil(zero2.curve2D)
        let flat2 = try SpatialPrimitiveGeometry.render(primitive("triangle((0,0),(1,1),(2,2))"))
        XCTAssertNil(flat2.region2D); XCTAssertEqual(flat2.curve2D?.segments[0].count, 4)
        let flat3 = try SpatialPrimitiveGeometry.render(primitive("triangle((0,0,0),(1,2,3),(2,4,6))"))
        XCTAssertNil(flat3.mesh3D); XCTAssertEqual(flat3.curve3D?.segments[0].count, 4)
    }

    func testUnrepresentableGeometryFailsInsteadOfBecomingAnotherShape() throws {
        for source in [
            "segment((1e400,0),(1e400+1,0))",
            "segment((1e308,0),(1e308+1,0))",
            "triangle((1e308,0,0),(1e308+1,0,0),(1e308,1,0))",
            "triangle((1e16,0,0),(1e16+1,1,0),(1e16,0,1))",
            "sphere((1e308,0,0),1)", "sphere((0,0,0),1e-400)",
            "sphere((1e16,1e16,1e16),2)",
            "vector((0,1e308),(1,1e308))"
        ] { XCTAssertThrowsError(try SpatialPrimitiveGeometry.render(primitive(source)), source) }
        let origin = try MathPoint([.integer(0),.integer(0),.integer(0)])
        let tiny = try MathSphere(center: origin, radius: .real(Double.leastNonzeroMagnitude))
        XCTAssertThrowsError(try SpatialPrimitiveGeometry.render(.sphere(tiny), options: .init(sphereResolution: 8)))
        let shape = try primitive("sphere((0,0,0),1)")
        let bad: [SpatialPrimitiveRenderOptions] = [
            .init(sphereResolution: 7), .init(sphereResolution: 257),
            .init(arrowheadFraction: 0), .init(arrowheadFraction: .nan),
            .init(arrowheadWidthRatio: 2), .init(arrowheadLength: 0), .init(arrowheadLength: .infinity)
        ]
        for option in bad { XCTAssertThrowsError(try SpatialPrimitiveGeometry.render(shape, options: option)) }
    }

    func testCancelledMeshBuildDoesNotStartSampling() async throws {
        let shape = try primitive("sphere((0,0,0),1)")
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try SpatialPrimitiveGeometry.render(shape, options: .init(sphereResolution: 256))
        }
        do { _ = try await task.value; XCTFail("A cancelled mesh build must stop") }
        catch is CancellationError { }
    }

    func testPartialOptionsJSONUsesThePublicDefaultsAndValidatesValues() throws {
        let decoder = JSONDecoder()
        let partial = try decoder.decode(SpatialPrimitiveRenderOptions.self, from: Data(#"{"sphereResolution":8}"#.utf8))
        XCTAssertEqual(partial, .init(sphereResolution: 8))
        XCTAssertEqual(try decoder.decode(SpatialPrimitiveRenderOptions.self, from: Data("{}".utf8)), .init())
        XCTAssertThrowsError(try decoder.decode(SpatialPrimitiveRenderOptions.self, from: Data(#"{"arrowheadFraction":0}"#.utf8)))
        let mesh = try SpatialPrimitiveGeometry.render(primitive("sphere((0,0,0),1)"), options: partial).mesh3D
        XCTAssertEqual(mesh?.triangles.count, 224)
    }
}
