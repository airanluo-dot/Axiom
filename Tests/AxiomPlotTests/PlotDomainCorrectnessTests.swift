import Foundation
import XCTest
@testable import AxiomPlot

final class PlotDomainCorrectnessTests: XCTestCase {
    private func area(_ polygons: [[Point2D]]) -> Double {
        polygons.reduce(0.0) { total, polygon in
            var twice = 0.0
            for index in polygon.indices {
                let next = polygon[(index + 1) % polygon.count]
                twice += polygon[index].x * next.y - polygon[index].y * next.x
            }
            return total + abs(twice) / 2
        }
    }
    private func spans(_ values: [Double], _ cut: Double) -> Bool {
        guard let first = values.min(), let last = values.max() else { return false }
        return first < cut && last > cut
    }
    private func contains(_ polygon: [Point2D], _ point: Point2D) -> Bool {
        var positive = false, negative = false
        for index in polygon.indices {
            let a = polygon[index], b = polygon[(index + 1) % polygon.count]
            let cross = (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x)
            positive = positive || cross > 1e-14; negative = negative || cross < -1e-14
        }
        return !(positive && negative)
    }

    func testExplicitFiniteJumpIsSplitButLargeContinuousAffineFunctionsRemainConnected() throws {
        let cut = 0.12345
        let bounds = PlotBounds2D(xMin: -1, xMax: 1, yMin: -2, yMax: 2)
        let step = try PlotSampler2D.explicit(bounds: bounds, samples: 32) { $0 < cut ? 0 : 1 }
        XCTAssertGreaterThan(step.segments.count, 1)
        XCTAssertTrue(step.segments.allSatisfy { !spans($0.map(\.x), cut) })
        XCTAssertTrue(step.warnings.contains { $0.contains("Split") })
        let steep = try PlotSampler2D.explicit(bounds: bounds, samples: 16) { 1e200 * $0 }
        XCTAssertEqual(steep.segments.count, 1)
        XCTAssertEqual(steep.segments[0].first?.x, -1)
        XCTAssertEqual(steep.segments[0].last?.x, 1)
        XCTAssertTrue(steep.segments.joined().allSatisfy(\.isFinite))
        let large = try PlotSampler2D.explicit(bounds: .init(xMin: -1, xMax: 1, yMin: 0, yMax: 2e200), samples: 4) { _ in 1e200 }
        XCTAssertEqual(large.segments.count, 1)
        XCTAssertTrue(large.segments.joined().allSatisfy { $0.y == 1e200 })
    }

    func testBothSignsOfExplicitPoleAndParameterPolesNeverShareOnePath() throws {
        let cut = 0.12345, bounds = PlotBounds2D(xMin: -1, xMax: 1, yMin: -10, yMax: 10)
        let squared = try PlotSampler2D.explicit(bounds: bounds, samples: 16) { 1 / (($0 - cut) * ($0 - cut)) }
        XCTAssertTrue(squared.segments.allSatisfy { !spans($0.map(\.x), cut) })
        var calls = 0
        let parametric = try PlotSampler2D.parametric(range: -1...1, samples: 16) { t in
            calls += 1; return Point2D(x: t, y: 1 / (t - cut))
        }
        XCTAssertEqual(parametric.evaluationCount, calls)
        XCTAssertGreaterThan(parametric.segments.count, 1)
        XCTAssertTrue(parametric.segments.allSatisfy { !spans($0.map(\.x), cut) })
        let spatial = try MeshSampler3D.curve(range: -1...1, samples: 16) { t in Point3D(x: t, y: 0, z: 1 / (t - cut)) }
        XCTAssertGreaterThan(spatial.segments.count, 1)
        XCTAssertTrue(spatial.segments.allSatisfy { !spans($0.map(\.x), cut) })
        XCTAssertTrue(spatial.segments.joined().allSatisfy(\.isFinite))
        XCTAssertFalse(spatial.warnings.isEmpty)
    }

    func testParameterMidpointUndefinedHoleDoesNotConnectFiniteEndpoints() throws {
        let hole = 0.0625
        let planar = try PlotSampler2D.parametric(range: 0...1, samples: 8) { t in
            Point2D(x: t, y: abs(t - hole) < 0.004 ? .nan : t)
        }
        let spatial = try MeshSampler3D.curve(range: 0...1, samples: 8) { t in
            Point3D(x: t, y: t, z: abs(t - hole) < 0.004 ? .infinity : 0)
        }
        XCTAssertTrue(planar.segments.allSatisfy { !spans($0.map(\.x), hole) })
        XCTAssertTrue(spatial.segments.allSatisfy { !spans($0.map(\.x), hole) })
        XCTAssertTrue(planar.segments.joined().allSatisfy(\.isFinite))
        XCTAssertTrue(spatial.segments.joined().allSatisfy(\.isFinite))
    }

    func testNonzeroUnequalStepCannotBeAnImplicitZeroInTwoOrThreeDimensions() throws {
        let planar = try PlotSampler2D.implicit(bounds: .init(xMin: -1, xMax: 1, yMin: -1, yMax: 1), resolution: 8) { x, _ in
            x < 0.12345 ? 1e-12 : -1
        }
        let spatial = try MeshSampler3D.implicit(bounds: .init(xMin: -1, xMax: 1, yMin: -1, yMax: 1, zMin: -1, zMax: 1), resolution: 6) { x, _, _ in
            x < 0.12345 ? 1e-12 : -1
        }
        XCTAssertTrue(planar.segments.isEmpty)
        XCTAssertTrue(spatial.triangles.isEmpty)
        XCTAssertTrue(planar.warnings.contains { $0.contains("Rejected") })
        XCTAssertTrue(spatial.warnings.contains { $0.contains("Rejected") })
        XCTAssertTrue(planar.warnings.contains { $0.contains("not a proof") })
    }

    func testImplicitCurveDoesNotCrossAnInteriorUndefinedStrip() throws {
        // With seven cells, x=0 is between grid vertices. Every original grid
        // sample is finite, so checking vertices alone invents a crossing.
        let curve = try PlotSampler2D.implicit(bounds: .init(xMin: -1, xMax: 1, yMin: -1, yMax: 1), resolution: 7) { x, y in
            abs(x) < 0.06 ? .nan : y
        }
        XCTAssertFalse(curve.segments.isEmpty)
        XCTAssertTrue(curve.segments.allSatisfy { !spans($0.map(\.x), 0) })
        for segment in curve.segments {
            for point in segment { XCTAssertEqual(point.y, 0, accuracy: 1e-7) }
            if let first = segment.first, let last = segment.last { XCTAssertGreaterThanOrEqual(abs((first.x + last.x) / 2), 0.06) }
        }
    }

    func testCellCenterFindsAClosedCircleMissedByAllOriginalGridCorners() throws {
        let cx = 0.125, cy = 0.125, radius = 0.035
        let curve = try PlotSampler2D.implicit(bounds: .init(xMin: 0, xMax: 1, yMin: 0, yMax: 1), resolution: 4) { x, y in
            (x - cx) * (x - cx) + (y - cy) * (y - cy) - radius * radius
        }
        let edges = curve.segments.filter { $0.count == 2 }
        XCTAssertGreaterThanOrEqual(edges.count, 4)
        var nodes: [Point2D] = []
        for point in edges.joined() {
            XCTAssertEqual(hypot(point.x - cx, point.y - cy), radius, accuracy: 1e-6)
            if !nodes.contains(point) { nodes.append(point) }
        }
        // A closed polygon has degree two at every vertex; this assertion is
        // about the geometry, independent of marching-cell implementation.
        for node in nodes { XCTAssertEqual(edges.reduce(0) { $0 + $1.filter { $0 == node }.count }, 2) }
    }

    func testInequalityPoleNeverFillsTheWrongSignAndReportsUnresolvedBoundary() throws {
        let cut = 0.1
        var calls = 0
        let region = try PlotSampler2D.inequality(bounds: .init(xMin: -1, xMax: 1, yMin: -1, yMax: 1), resolution: 8) { x, _ in
            calls += 1; return 1 / (x - cut)
        }
        XCTAssertEqual(region.evaluationCount, calls)
        XCTAssertFalse(region.polygons.isEmpty)
        XCTAssertTrue(region.polygons.joined().allSatisfy { $0.x < cut })
        XCTAssertEqual(area(region.polygons), 2 * (cut + 1), accuracy: 0.04)
        XCTAssertTrue(region.boundary.segments.isEmpty, "The domain pole is not a zero of this function.")
        XCTAssertTrue(region.warnings.contains { $0.contains("unresolved") })
    }

    func testInequalityKeepsAnUnsampledDomainHoleOutOfItsFilledPolygons() throws {
        let center = Point2D(x: 0.125, y: 0.125), radius = 0.08
        let region = try PlotSampler2D.inequality(bounds: .init(xMin: 0, xMax: 1, yMin: 0, yMax: 1), resolution: 4) { x, y in
            hypot(x - center.x, y - center.y) < radius ? .nan : -1
        }
        XCTAssertFalse(region.polygons.isEmpty)
        XCTAssertFalse(region.polygons.contains { contains($0, center) })
        for polygon in region.polygons {
            let x = polygon.map(\.x).reduce(0, +) / Double(polygon.count)
            let y = polygon.map(\.y).reduce(0, +) / Double(polygon.count)
            XCTAssertGreaterThanOrEqual(hypot(x - center.x, y - center.y), radius - 1e-14)
        }
        XCTAssertEqual(area(region.polygons), 1 - Double.pi * radius * radius, accuracy: 0.01)
    }

    func testParameterSurfaceRejectsFacesAcrossPoleButRetainsSteepPlane() throws {
        let cut = 0.1
        let mesh = try MeshSampler3D.explicit(xRange: -1...1, yRange: -1...1, resolution: 8) { x, _ in 1 / (x - cut) }
        XCTAssertFalse(mesh.triangles.isEmpty)
        for face in mesh.triangles {
            let coordinates = [mesh.vertices[face.a].x, mesh.vertices[face.b].x, mesh.vertices[face.c].x]
            XCTAssertFalse(spans(coordinates, cut))
        }
        XCTAssertTrue(mesh.warnings.contains { $0.contains("Omitted") })
        let plane = try MeshSampler3D.explicit(xRange: -1...1, yRange: -1...1, resolution: 4) { x, y in 1e200 * x + 2e200 * y }
        XCTAssertEqual(plane.triangles.count, 32)
        let expected = Point3D(x: -1, y: -2, z: 0).normalized()
        XCTAssertTrue(plane.normals.allSatisfy { $0.isFinite && $0.dot(expected) > 0.999999 })
    }

    func testImplicitSurfaceDoesNotCoverUndefinedStripAndTangenciesIgnoreFieldSign() throws {
        let bounds = PlotBounds3D(xMin: -1, xMax: 1, yMin: -1, yMax: 1, zMin: -1, zMax: 1)
        let mesh = try MeshSampler3D.implicit(bounds: bounds, resolution: 7) { x, _, z in abs(x) < 0.06 ? .nan : z }
        XCTAssertFalse(mesh.triangles.isEmpty)
        for face in mesh.triangles {
            let points = [mesh.vertices[face.a], mesh.vertices[face.b], mesh.vertices[face.c]]
            XCTAssertFalse(spans(points.map(\.x), 0))
            XCTAssertTrue(points.allSatisfy { abs($0.z) < 1e-7 })
        }
        for sign in [-1.0, 1.0] {
            let tangent = try MeshSampler3D.implicit(bounds: bounds, resolution: 8) { x, _, _ in sign * x * x }
            XCTAssertFalse(tangent.triangles.isEmpty)
            XCTAssertTrue(tangent.vertices.allSatisfy { $0.x == 0 })
        }
    }

    func testCellCenterFindsSmallSphereAndZeroFieldsDoNotCreateFictitiousGrids() throws {
        let radius = 0.035, center = Point3D(x: 0.125, y: 0.125, z: 0.125)
        let sphere = try MeshSampler3D.implicit(bounds: .init(xMin: 0, xMax: 1, yMin: 0, yMax: 1, zMin: 0, zMax: 1), resolution: 4) { x, y, z in
            let dx = x - center.x, dy = y - center.y, dz = z - center.z
            return dx * dx + dy * dy + dz * dz - radius * radius
        }
        XCTAssertGreaterThanOrEqual(sphere.triangles.count, 8)
        for point in sphere.vertices { XCTAssertEqual((point - center).length, radius, accuracy: 1e-6) }
        let planar = try PlotSampler2D.implicit(bounds: .init(), resolution: 4) { _, _ in 0 }
        let spatial = try MeshSampler3D.implicit(bounds: .init(), resolution: 4) { _, _, _ in 0 }
        XCTAssertTrue(planar.segments.isEmpty); XCTAssertTrue(spatial.triangles.isEmpty)
        XCTAssertTrue(planar.warnings.contains { $0.contains("entire viewport") })
        XCTAssertTrue(spatial.warnings.contains { $0.contains("whole volume") })
        let filled = try PlotSampler2D.inequality(bounds: .init(xMin: -1, xMax: 1, yMin: -1, yMax: 1), resolution: 4) { _, _ in 0 }
        XCTAssertEqual(area(filled.polygons), 4, accuracy: 1e-12)
    }

    func testRealEvaluationBudgetsPropagateAndSuccessfulCountsIncludeAllProbes() throws {
        var calls = 0
        XCTAssertThrowsError(try PlotSampler2D.explicit(bounds: .init(), samples: 16, maximumEvaluations: 7) { x in calls += 1; return x * x }) { error in
            guard case PlotError.evaluationBudgetExceeded = error else { return XCTFail("Unexpected budget error: \(error)") }
        }
        XCTAssertEqual(calls, 7)
        calls = 0
        XCTAssertThrowsError(try PlotSampler2D.inequality(bounds: .init(), resolution: 4, maximumEvaluations: 50) { x, _ in calls += 1; return x }) { error in
            guard case PlotError.evaluationBudgetExceeded = error else { return XCTFail("Unexpected budget error: \(error)") }
        }
        XCTAssertEqual(calls, 50)
        calls = 0
        XCTAssertThrowsError(try MeshSampler3D.parametric(uRange: -1...1, vRange: -1...1, resolution: 4, maximumEvaluations: 30) { u, v in calls += 1; return Point3D(x: u, y: v, z: 0) }) { error in
            guard case PlotError.evaluationBudgetExceeded = error else { return XCTFail("Unexpected budget error: \(error)") }
        }
        XCTAssertEqual(calls, 30)
        XCTAssertThrowsError(try PlotSampler2D.parametric(range: 0...1) { _ in throw PlotError.evaluationBudgetExceeded }) { error in
            guard case PlotError.evaluationBudgetExceeded = error else { return XCTFail("Callback budget exhaustion was swallowed: \(error)") }
        }
        calls = 0
        let region = try MeshSampler3D.inequality(bounds: .init(xMin: -1, xMax: 1, yMin: -1, yMax: 1, zMin: -1, zMax: 1), resolution: 4) { x, _, _ in calls += 1; return x }
        XCTAssertEqual(region.evaluationCount, calls)
        XCTAssertGreaterThan(region.evaluationCount, region.boundary.evaluationCount)
        XCTAssertEqual(region.estimatedVolume, 4, accuracy: 1e-12)
    }

    func testOldCurveAndRegionJSONStillDecodeWithoutNewDiagnostics() throws {
        let curve = Data("{\"segments\":[[{\"x\":1,\"y\":2,\"z\":3}]],\"evaluationCount\":1}".utf8)
        XCTAssertEqual(try JSONDecoder().decode(Curve3D.self, from: curve).warnings, [])
        let region = Data("{\"polygons\":[],\"boundary\":{\"segments\":[],\"evaluationCount\":0,\"warnings\":[]},\"evaluationCount\":4}".utf8)
        XCTAssertEqual(try JSONDecoder().decode(Region2D.self, from: region).warnings, [])
    }
}
