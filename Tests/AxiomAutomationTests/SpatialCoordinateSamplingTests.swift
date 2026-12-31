import Foundation
import XCTest
import AxiomMath
import AxiomPlot
import AxiomDocument
@testable import AxiomAutomation

final class SpatialCoordinateSamplingTests: XCTestCase {
    private let integerCenters = PlotBounds3D(xMin: -0.5, xMax: 3.5, yMin: -0.5, yMax: 3.5, zMin: -0.5, zMax: 3.5)
    private let symmetric = PlotBounds3D(xMin: -2, xMax: 2, yMin: -2, yMax: 2, zMin: -2, zMax: 2)

    func testStrictAndClosedRegionsClassifyEachActualCellCenter() throws {
        let document = WorkspaceDocument(settings: .init(angleMode: "degrees"))
        for (source, count) in [("r<1",4),("r<=1",12),("r>1",52),("r>=1",60),
                                ("rho<1",1),("ρ<=1",4),("rho>1",60),("ρ>=1",63),
                                ("phi<90",48),("φ<=90",63),("ϕ<=90",63),("\\varphi<90",48),
                                ("theta<0",0),("θ<=0",12),("if(r=0,0,theta)<=0",16),
                                ("if(rho=0,0,phi)<=90",64)] {
            let series = try WorkspacePlotter.regionSeries3D(source: source, document: document,
                                                            bounds: integerCenters, resolution: 4)
            let region = try XCTUnwrap(series.members.first?.geometry)
            XCTAssertEqual(region.interiorSamples.count, count, source)
            XCTAssertEqual(region.estimatedVolume, Double(count), source)
            let single = try WorkspacePlotter.region3D(source: source, document: document, bounds: integerCenters, resolution: 4)
            XCTAssertEqual(single.interiorSamples, region.interiorSamples, source)
        }
    }

    func testAngleSingularitiesAreAbsentOnlyWhenReadAndCannotUseStaleBindings() throws {
        let document = WorkspaceDocument(variables: ["theta": -10, "phi": 0], settings: .init(angleMode: "degrees"))
        let source = "if(r=0,0,theta)<=0"
        let guarded = try WorkspacePlotter.region3D(source: source, document: document, bounds: integerCenters, resolution: 4)
        let direct = try WorkspacePlotter.region3D(source: "theta<=0", document: document, bounds: integerCenters, resolution: 4)
        XCTAssertTrue(guarded.interiorSamples.contains { $0.x == 0 && $0.y == 0 })
        XCTAssertFalse(direct.interiorSamples.contains { $0.x == 0 && $0.y == 0 })
        for magnitude in [Double.greatestFiniteMagnitude, Double.leastNonzeroMagnitude] {
            let bindings = try WorkspacePlotter.spatialBindings(x: magnitude, y: magnitude, z: magnitude,
                                                                names: ["theta","phi"], degrees: false)
            XCTAssertEqual(try XCTUnwrap(bindings["phi"]), atan2(sqrt(2),1))
            XCTAssertEqual(try XCTUnwrap(bindings["theta"]), Double.pi / 4)
        }
        let axis = try WorkspacePlotter.spatialBindings(x: 0, y: 0, z: -1, names: ["theta","phi"], degrees: true)
        XCTAssertNil(axis["theta"])
        XCTAssertEqual(axis["phi"], 180)
    }

    func testPositiveTurnAzimuthKeepsTheLowerHalfSpace() throws {
        let document = WorkspaceDocument(settings: .init(angleMode: "degrees"))
        let open = try WorkspacePlotter.region3D(source: "theta>180", document: document, bounds: symmetric, resolution: 4)
        XCTAssertEqual(open.interiorSamples.count, 32)
        XCTAssertTrue(open.interiorSamples.allSatisfy { $0.y < 0 })
        let surface = try WorkspacePlotter.mesh3D(source: "θ=3*pi/2", document: .init(), bounds: symmetric, resolution: 4)
        XCTAssertFalse(surface.triangles.isEmpty)
        XCTAssertTrue(surface.vertices.allSatisfy { $0.y < 0 && abs($0.x) <= 1e-12 })
        let polar = try WorkspacePlotter.spatialBindings(x: 0, y: -1, z: nil, names: ["theta"], degrees: true)
        XCTAssertEqual(polar["theta"], -90)
        let cylindrical = try WorkspacePlotter.spatialBindings(x: 0, y: -1, z: 2, names: ["theta"], degrees: true)
        XCTAssertEqual(cylindrical["theta"], 270)
    }

    func testSphericalAndCylindricalSectionsUseTheSelectedWorldCoordinates() throws {
        for (source, axis, value) in [("ρ=1","z",0.0), ("r=1","z",1.75), ("rho=1","x",0.0), ("ϕ=45","z",1.0)] {
            let result = try AutomationService().execute(.init(operation: "plot3d", arguments: [
                "kind": .string("section"), "axis": .string(axis), "value": .number(value),
                "expression": .string(source), "bounds": .from(symmetric), "angleMode": .string("degrees"),
                "resolution": .number(8)])).decode(Curve2D.self)
            let points = result.segments.flatMap { $0 }
            XCTAssertGreaterThan(points.count, 4, source)
            for point in points { XCTAssertEqual(hypot(point.x, point.y), 1, accuracy: 1e-6, source) }
            XCTAssertLessThan(try XCTUnwrap(points.map(\.x).min()), -0.9)
            XCTAssertGreaterThan(try XCTUnwrap(points.map(\.y).max()), 0.9)
        }
    }

    func testScalarAndSeriesMeshesUseTheSameDerivedCoordinates() throws {
        for source in ["rho=1", "r=1", "φ=pi/2", "ϕ=pi/2", "\\varphi=pi/2"] {
            let scalar = try WorkspacePlotter.mesh3D(source: source, document: .init(), bounds: symmetric, resolution: 4)
            let family = try WorkspacePlotter.meshSeries3D(source: source, document: .init(), bounds: symmetric, resolution: 4)
            let mesh = try XCTUnwrap(family.members.first?.geometry)
            XCTAssertFalse(mesh.triangles.isEmpty, source)
            XCTAssertEqual(scalar.vertices, mesh.vertices, source)
            XCTAssertEqual(scalar.triangles, mesh.triangles, source)
            for point in mesh.vertices {
                if source == "rho=1" { XCTAssertEqual(point.length, 1, accuracy: 1e-6) }
                else if source == "r=1" { XCTAssertEqual(hypot(point.x,point.y), 1, accuracy: 1e-6) }
                else { XCTAssertEqual(point.z, 0, accuracy: 1e-12) }
            }
        }
    }

    func testSphereLatticePreservesExactEquatorAndAxialMeridiansAtLargeScale() throws {
        let input = try XCTUnwrap(MathEngine().evaluate("sphere((1,2,3),1e300)").spatialValue)
        let render = try SpatialPrimitiveGeometry.render(input, options: .init(sphereResolution: 8))
        let mesh = try XCTUnwrap(render.mesh3D)
        XCTAssertEqual(mesh.vertices.count, 114)
        XCTAssertEqual(mesh.triangles.count, 224)
        let ring = 1 + 3 * 16
        for i in ring..<(ring + 16) {
            XCTAssertEqual(mesh.vertices[i].z, 3)
            XCTAssertEqual(mesh.normals[i].z, 0)
        }
        for i in [0,8] { XCTAssertEqual(mesh.vertices[ring+i].y, 2) }
        for i in [4,12] { XCTAssertEqual(mesh.vertices[ring+i].x, 1) }
        XCTAssertNil(mesh.parameters)
    }
}
