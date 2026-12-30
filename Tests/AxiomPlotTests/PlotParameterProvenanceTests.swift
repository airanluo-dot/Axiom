import Foundation
import XCTest
@testable import AxiomPlot

final class PlotParameterProvenanceTests: XCTestCase {
    func testStationaryPositionsRetainDistinctOriginalParameterSamples() throws {
        let planar = try PlotSampler2D.parametric(range: -1...1, samples: 4) { _ in Point2D(x: 3, y: 4) }
        XCTAssertEqual(planar.segments, [Array(repeating: Point2D(x: 3, y: 4), count: 5)])
        let expected: [PlotSampleParameters] = [-1.0, -0.5, 0, 0.5, 1].map { .curve(t: $0) }
        XCTAssertEqual(planar.parameters, [expected])
        let spatial = try MeshSampler3D.curve(range: -1...1, samples: 4) { _ in Point3D(x: 3, y: 4, z: 5) }
        XCTAssertEqual(spatial.segments, [Array(repeating: Point3D(x: 3, y: 4, z: 5), count: 5)])
        XCTAssertEqual(spatial.parameters, [expected])
    }

    func testRejectedSamplesNeverShiftCurveParameterProvenance() throws {
        var called: Set<Double> = []
        let curve = try PlotSampler2D.parametric(range: -1...1, samples: 8) { t in
            called.insert(t)
            return Point2D(x: t * t, y: abs(t) < 0.1 ? .nan : t)
        }
        let parameters = try XCTUnwrap(curve.parameters)
        XCTAssertGreaterThan(curve.segments.count, 1)
        XCTAssertEqual(parameters.count, curve.segments.count)
        for (segmentIndex, segment) in curve.segments.enumerated() {
            XCTAssertEqual(parameters[segmentIndex].count, segment.count)
            var negative = false, positive = false
            for (index, point) in segment.enumerated() {
                guard case .curve(let t) = parameters[segmentIndex][index] else { return XCTFail("Wrong curve parameter kind") }
                XCTAssertTrue(called.contains(t), "Retained provenance must refer to a real callback input")
                XCTAssertGreaterThanOrEqual(abs(t), 0.1)
                XCTAssertEqual(point.y, t)
                XCTAssertEqual(point.x, t * t)
                negative = negative || t < 0; positive = positive || t > 0
            }
            XCTAssertFalse(negative && positive, "A parameter hole must retain its path break")
        }
        XCTAssertEqual(curve.evaluationCount, called.count)
    }

    func testSurfaceUVMatchesVerticesAfterAColumnAndItsFacesAreRemoved() throws {
        let mesh = try MeshSampler3D.parametric(uRange: -1...1, vRange: 0...1, resolution: 8) { u, v in
            Point3D(x: u * u, y: v, z: abs(u) < 0.1 ? .nan : u)
        }
        let parameters = try XCTUnwrap(mesh.parameters)
        XCTAssertEqual(mesh.vertices.count, 72, "Nine invalid u=0 grid vertices must be omitted")
        XCTAssertEqual(parameters.count, mesh.vertices.count)
        XCTAssertFalse(mesh.triangles.isEmpty)
        for (index, point) in mesh.vertices.enumerated() {
            guard case .surface(let u, let v) = parameters[index] else { return XCTFail("Wrong surface parameter kind") }
            XCTAssertEqual(point.z, u); XCTAssertEqual(point.y, v); XCTAssertEqual(point.x, u * u)
            XCTAssertGreaterThanOrEqual(abs(u), 0.1)
        }
        for triangle in mesh.triangles {
            let zs = [mesh.vertices[triangle.a].z, mesh.vertices[triangle.b].z, mesh.vertices[triangle.c].z]
            XCTAssertFalse(zs.contains { $0 < 0 } && zs.contains { $0 > 0 })
        }
    }

    func testPolarDegreesPreserveUnwrappedAngleNegativeRadiusAndCallbackCount() throws {
        var called: [Double] = []
        let curve = try PlotSampler2D.polar(range: 0...360, samples: 8, angleUnit: .degrees) { theta in
            called.append(theta); return -2
        }
        let parameters = try XCTUnwrap(curve.parameters)
        XCTAssertEqual(curve.evaluationCount, called.count)
        XCTAssertTrue(called.contains(270))
        let cardinal: [Double: Point2D] = [0: .init(x: -2, y: 0), 90: .init(x: 0, y: -2), 180: .init(x: 2, y: 0), 270: .init(x: 0, y: 2), 360: .init(x: -2, y: 0)]
        var found: Set<Double> = []
        for (segment, metadata) in zip(curve.segments, parameters) {
            for (point, parameter) in zip(segment, metadata) {
                guard case .polar(let theta, let radius, let unit) = parameter else { return XCTFail("Polar data must not be called t") }
                XCTAssertEqual(radius, -2); XCTAssertEqual(unit, .degrees)
                XCTAssertNil(try parameter.bindings()["t"])
                if let expected = cardinal[theta] {
                    found.insert(theta)
                    XCTAssertEqual(point.x, expected.x, accuracy: 2e-15)
                    XCTAssertEqual(point.y, expected.y, accuracy: 2e-15)
                }
            }
        }
        XCTAssertEqual(found, Set(cardinal.keys))
        let radians = try PlotSampler2D.polar(range: 0...(2 * Double.pi), samples: 8) { _ in -2 }
        let last = try XCTUnwrap(radians.parameters?.last?.last)
        XCTAssertEqual(last, .polar(theta: 2 * .pi, radius: -2, angleUnit: .radians))
    }

    func testNonparametricAndReusedHelpersDoNotExposeInternalLoopVariables() throws {
        let explicit = try PlotSampler2D.explicit(bounds: .init(), samples: 4) { $0 }
        XCTAssertNil(explicit.parameters)
        let implicit = try PlotSampler2D.implicit(bounds: .init(), resolution: 8) { x, y in x + y }
        XCTAssertNil(implicit.parameters)
        let plane = try MeshSampler3D.explicit(xRange: -1...1, yRange: -1...1, resolution: 4) { x, y in x + y }
        XCTAssertNil(plane.parameters)
        let solid = try MeshSampler3D.revolution(xRange: 0.5...1, resolution: 4) { _ in 1 }
        XCTAssertNil(solid.parameters)
        let levelSet = try MeshSampler3D.implicit(bounds: .init(), resolution: 4) { x, _, _ in x }
        XCTAssertNil(levelSet.parameters)
    }

    func testMetadataCodecsPreserveEmptySegmentsAndRejectFalseTopology() throws {
        let original = Curve2D(segments: [[], [.init(x: 2, y: 3)]], parameters: [[], [.curve(t: 7)]])
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Curve2D.self, from: encoded)
        XCTAssertEqual(decoded.segments, original.segments); XCTAssertEqual(decoded.parameters, original.parameters)
        let legacy = Data(#"{"segments":[[{"x":2,"y":3}]],"evaluationCount":1,"warnings":[]}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(Curve2D.self, from: legacy).parameters)
        let mismatched = Curve2D(segments: [[.init(x: 2, y: 3)]], parameters: [[]])
        XCTAssertThrowsError(try JSONEncoder().encode(mismatched))
        let wrongKind = Curve2D(segments: [[.init(x: 2, y: 3)]], parameters: [[.surface(u: 1, v: 2)]])
        XCTAssertThrowsError(try wrongKind.validateParameters())
        let nonfinite = Curve3D(segments: [[.init(x: 2, y: 3, z: 4)]], evaluationCount: 1, parameters: [[.curve(t: .infinity)]])
        XCTAssertThrowsError(try nonfinite.validateParameters())
        let mixed = Curve2D(segments: [[.init(x: 1, y: 0), .init(x: 1, y: 0)]], parameters: [[
            .polar(theta: 0, radius: 1, angleUnit: .radians), .polar(theta: 360, radius: 1, angleUnit: .degrees)
        ]])
        XCTAssertThrowsError(try mixed.validateParameters())
        let malformed = Data(#"{"segments":[[{"x":2,"y":3}]],"parameters":[[]]}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(Curve2D.self, from: malformed))
        let mesh = try MeshSampler3D.parametric(uRange: 0...1, vRange: 0...1, resolution: 4) { u, v in Point3D(x: v, y: u, z: u + v) }
        let roundtrip = try JSONDecoder().decode(Mesh3D.self, from: JSONEncoder().encode(mesh))
        XCTAssertEqual(roundtrip.parameters, mesh.parameters); XCTAssertEqual(roundtrip.triangles, mesh.triangles)
    }
}
