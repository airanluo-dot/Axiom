import Foundation
import XCTest
import AxiomMath
import AxiomGeometry
@testable import AxiomAutomation

final class ElementaryGeometryOperationTests: XCTestCase {
    private func evaluate(_ expression: String) throws -> MathValue {
        let result = try AutomationService().execute(.init(operation: "evaluate", arguments: ["expression": .string(expression)]))
        return try result["value"].decode(MathValue.self)
    }
    private func expected(_ expression: String) throws -> MathValue { try MathEngine().evaluate(expression) }

    func testCircleLineTangencyPreservesOriginalExactCoefficientsBeforeNormalization() throws {
        // 3x+4y=5 is tangent to x^2+y^2=1 at (3/5,4/5).
        // Normalizing the line to binary64 (.6,.8,-1) first would lose the
        // exact 3-4-5 relation and turn one tangent into two nearby secants.
        for scale in ["1", "1e-200", "1e200"] {
            let result = try evaluate("intersections(linecoefficients(3*\(scale),4*\(scale),-5*\(scale)),circle((0,0),1))")
            XCTAssertEqual(result, try expected("[(3/5,4/5)]"))
            XCTAssertTrue(result.isExact)
        }
    }

    func testTypedExactCircleAndNearParallelSegmentAuditRegressions() throws {
        for radius in ["1e-200", "1e-12", "1e-6", "1", "1e200"] {
            XCTAssertEqual(try evaluate("intersections(circle((0,0),\(radius)),line((0,0),(1,0)))"), try expected("[(-\(radius),0),(\(radius),0)]"))
        }
        XCTAssertEqual(try evaluate("intersections(circle((0,0),5e-6),circle((6e-6,0),5e-6))"), try expected("[(3e-6,-4e-6),(3e-6,4e-6)]"))
        XCTAssertEqual(try evaluate("intersections(segment((0,0),(1,0)),segment((0,-1e-12),(1,1e-12)))"), try expected("[(1/2,0)]"))
    }

    func testExactTypedCoordinatesRemainDistinctWhenBinary64DisplaysCoincide() throws {
        let result = try evaluate("intersections(circle((1,0),1e-30),line((0,0),(1,0)))")
        XCTAssertEqual(result, try expected("[(1-1e-30,0),(1+1e-30,0)]"))
        let points = try XCTUnwrap(result.listValue)
        XCTAssertEqual(points.count, 2)
        XCTAssertNotEqual(points[0], points[1])
        XCTAssertTrue(result.isExact)
    }

    func testTypedIrrationalRootMembershipDoesNotUseItsRoundedDisplayCoordinate() throws {
        XCTAssertEqual(try evaluate("intersections(circle((0,0),1),segment((0,1/2),(0.8660254037844386,1/2)))"), .list([]))
        let result = try evaluate("intersections(circle((0,0),1),segment((0,1/2),(0.8660254037844387,1/2)))")
        let points = try XCTUnwrap(result.listValue)
        XCTAssertEqual(points.count, 1)
        let point = try XCTUnwrap(points.first?.pointValue)
        XCTAssertEqual(try point.x.requireReal(), 0.8660254037844386)
        XCTAssertEqual(point.y, try expected("1/2"))
        XCTAssertFalse(result.isExact)
    }

    func testElementarilyDegenerateDomainsAndResourceLimitsAreExplicit() throws {
        XCTAssertEqual(try evaluate("intersections(circle((0,0),0),circle((0,0),0))"), try expected("[(0,0)]"))
        XCTAssertThrowsError(try evaluate("intersections(circle((0,0),1),circle((0,0),1))")) { error in
            guard case GeometryError.nonUniqueIntersection = error else { return XCTFail("Expected infinitely many intersection points, got \(error)") }
        }
        XCTAssertThrowsError(try evaluate("intersections(circle((0,0),-1),line((0,0),(1,0)))")) { error in
            XCTAssertEqual((error as? MathError)?.code, "domain_error")
        }
        XCTAssertThrowsError(try evaluate("intersections(circle((0,0),1e5000),line((0,0),(1,0)))")) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
    }
}
