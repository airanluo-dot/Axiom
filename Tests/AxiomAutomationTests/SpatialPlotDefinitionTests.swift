import AxiomDocument
import AxiomMath
import AxiomPlot
import Foundation
import Synchronization
import XCTest
@testable import AxiomAutomation

final class SpatialPlotDefinitionTests: XCTestCase {
    private final class Measurement: Sendable {
        private let count = Mutex(0)
        func read() -> Int64 { count.withLock { $0 += 1; return Int64($0) } }
        var reads: Int { count.withLock { $0 } }
    }

    private struct Module: MathFunctionModule {
        let identifier = "test-spatial-definition-read"
        let measurement: Measurement
        func install(into engine: inout MathEngine) throws {
            engine.registerFunction(name: "observedHeight") { [measurement] _ in
                .exact(Rational(measurement.read()))
            }
        }
    }

    private func sampled(_ expression: String, kind: String) throws -> JSONValue {
        let observed = Measurement()
        let service = AutomationService(mathModules: [Module(measurement: observed)])
        let document = WorkspaceDocument(blocks: [MathBlock(source: "h=observedHeight()")])
        let result = try service.execute(.init(operation: "plot3d", arguments: [
            "document": .from(document), "kind": .string(kind), "expression": .string(expression),
            "samples": .number(4), "resolution": .number(4)
        ]))
        XCTAssertEqual(observed.reads, 1, "Routing and sampling re-evaluated h for " + expression)
        return result
    }

    func testCurveUsesTheOriginalDefinitionAtEverySample() throws {
        let result = try sampled("(t,t+1,h)", kind: "curve")
        let curve = try result["curve"].decode(Curve3D.self)
        XCTAssertFalse(curve.segments.isEmpty)
        XCTAssertTrue(curve.segments.joined().allSatisfy { $0.z == 1 })
    }

    func testImplicitAndExplicitSurfaceRoutingUseTheSameObservation() throws {
        for input in ["x+y+h", "z=x+y+h", "if(false,1/0,x+y+h)"] {
            let result = try sampled(input, kind: "surface")
            let mesh = try result["mesh"].decode(Mesh3D.self)
            XCTAssertFalse(mesh.vertices.isEmpty)
            for v in mesh.vertices { XCTAssertEqual(v.z, v.x + v.y + 1, accuracy: 1e-13) }
        }
        let implicitPlot = try sampled("x^2+y^2+z^2=h", kind: "implicit")
        XCTAssertEqual(implicitPlot["kind"], .string("mesh"))
    }

    func testPrimitiveRecognitionDoesNotChangeSegmentCoordinates() throws {
        let result = try sampled("segment((0,0,h),(1,1,h))", kind: "surface")
        let model = try result["primitive"].decode(PrimitivePlotResult.self)
        let curve = try XCTUnwrap(model.series.members.first?.geometry?.curve3D)
        XCTAssertFalse(curve.segments.isEmpty)
        XCTAssertTrue(curve.segments.joined().allSatisfy { $0.z == 1 })
    }

    func testSpatialInequalityReadsTheOriginalThreshold() throws {
        let result = try sampled("z<h", kind: "region")
        let region = try result["region"].decode(SpatialRegion.self)
        XCTAssertFalse(region.interiorSamples.isEmpty)
        XCTAssertTrue(region.interiorSamples.allSatisfy { $0.z < 1 })
    }
}
