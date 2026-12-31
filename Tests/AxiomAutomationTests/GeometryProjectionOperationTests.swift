import XCTest
import AxiomMath
import AxiomGeometry
@testable import AxiomAutomation

final class GeometryProjectionOperationTests: XCTestCase {
    func testInstalledLineIntersectionUsesTheSameCertifiedProjection() throws {
        let source = "intersections(linecoefficients(10^418,0,-(1234567890123456789*10^400+1)),linecoefficients(0,a,0))"
        let response = try AutomationService().execute(.init(operation: "evaluate", arguments: [
            "expression": .string(source), "variables": .object(["a": .number(1)])
        ]))
        let result = try response["value"].decode(MathValue.self)
        let points = try result.requireList()
        XCTAssertEqual(points.count, 1)
        let point = try XCTUnwrap(points.first?.pointValue)
        XCTAssertEqual(point.coordinates, [.real(Double(bitPattern: 0x3ff3c0ca428c59fb)), .real(0)])
        XCTAssertFalse(result.isExact)
    }

    func testInstalledLineBackendRetainsItsInfiniteAndResourceDiagnostics() throws {
        // These use the actual installed geometry backend. Typed line pairs
        // must not bypass its non-unique-result and primitive input contracts.
        let service = AutomationService()
        XCTAssertThrowsError(try service.execute(.init(operation: "evaluate", arguments: [
            "expression": .string("intersections(line((0,0),(1,0)),line((2,0),(3,0)))")
        ]))) { error in
            guard case GeometryError.nonUniqueIntersection = error else {
                return XCTFail("Expected the installed backend's infinite-intersection diagnostic, got \(error)")
            }
        }
        XCTAssertThrowsError(try service.execute(.init(operation: "evaluate", arguments: [
            "expression": .string("intersections(linecoefficients(1,0,-1e5000),linecoefficients(0,1,0))")
        ]))) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
    }
}
