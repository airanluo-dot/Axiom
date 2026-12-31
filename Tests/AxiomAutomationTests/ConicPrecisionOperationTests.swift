import Foundation
import XCTest
import AxiomMath
import AxiomGeometry
@testable import AxiomAutomation

final class ConicPrecisionOperationTests: XCTestCase {
    private func evaluate(_ expression: String) throws -> MathValue {
        let result = try AutomationService().execute(.init(operation: "evaluate", arguments: ["expression": .string(expression)]))
        return try result["value"].decode(MathValue.self)
    }
    private func expected(_ source: String) throws -> MathValue { try MathEngine().evaluate(source) }

    func testDistinctConcentricConicsDoNotBecomeCoincidentDuringProjection() throws {
        for scale in ["1", "-3", "1e-200", "1e200"] {
            let conic = "conic(\(scale),0,\(scale),0,0,-\(scale)*(1+1e-30))"
            XCTAssertEqual(try evaluate("intersections(circle((0,0),1),\(conic))"), try expected("[]"))
            XCTAssertEqual(try evaluate("intersections(\(conic),circle((0,0),1))"), try expected("[]"))
        }
        XCTAssertEqual(try evaluate("intersections(conic(1,0,1,-2e100,0,1e200+1),circle((0,0),1))"), try expected("[]"))
        XCTAssertEqual(try evaluate("intersections(conic(1,0,1,-2e100,0,1e200),line((0,0),(1,0)))"), try expected("[(1e100,0)]"))
    }

    func testTinyAnisotropyRetainsTwoOrFourActualIntersections() throws {
        XCTAssertEqual(try evaluate("intersections(circle((0,0),1),conic(1+1e-30,0,1,0,0,-1))"), try expected("[(0,-1),(0,1)]"))
        XCTAssertEqual(try evaluate("intersections(circle((0,0),1),conic(1,0,1+1e-30,0,0,-1))"), try expected("[(-1,0),(1,0)]"))
        let result = try evaluate("intersections(circle((0,0),1),conic(1+1e-30,0,1-1e-30,0,0,-1))")
        let points = try XCTUnwrap(result.listValue)
        XCTAssertEqual(points.count, 4)
        for value in points {
            let point = try XCTUnwrap(value.pointValue)
            XCTAssertEqual(abs(try point.x.requireReal()), 0.7071067811865476)
            XCTAssertEqual(abs(try point.y.requireReal()), 0.7071067811865476)
        }
    }

    func testLineConicIncidenceAndClosedPathBoundsUseExactCoefficients() throws {
        let conic = "conic(1,0,4,0,0,-1)"
        XCTAssertEqual(try evaluate("intersections(line((1,0),(1,1)),\(conic))"), try expected("[(1,0)]"))
        XCTAssertEqual(try evaluate("intersections(line((1+1e-30,0),(1+1e-30,1)),\(conic))"), try expected("[]"))
        XCTAssertEqual(try evaluate("intersections(segment((-1,0),(0,0)),\(conic))"), try expected("[(-1,0)]"))
        XCTAssertEqual(try evaluate("intersections(ray((0,0),(-1,0)),\(conic))"), try expected("[(-1,0)]"))
        XCTAssertEqual(try evaluate("intersections(line((1,0),(1,1)),parabola((0,0),1))"), try expected("[(1,-2),(1,2)]"))
    }

    func testArcConicIntersectionsKeepActualEndpointsAndExcludeSupportingCirclePoints() throws {
        let arc = "arcCenter((0,0),(1,0),(0,1),true)"
        XCTAssertEqual(try evaluate("intersections(\(arc),conic(1,0,4,0,0,-1))"), try expected("[(1,0)]"))
        XCTAssertEqual(try evaluate("intersections(conic(4,0,1,0,0,-1),\(arc))"), try expected("[(0,1)]"))
        XCTAssertEqual(try evaluate("intersections(\(arc),ellipse((0,0),2,1))"), try expected("[(0,1)]"))
    }

    func testQuadraticPartEliminationAndTrueCommonLociRemainDistinct() throws {
        XCTAssertEqual(try evaluate("intersections(conic(1,0,0,0,-1,0),conic(1,0,0,0,1,-2))"), try expected("[(-1,1),(1,1)]"))
        XCTAssertEqual(try evaluate("intersections(conic(1,0,1,0,0,1),conic(3,0,3,0,0,3))"), try expected("[]"))
        XCTAssertEqual(try evaluate("intersections(conic(1,0,1,0,0,0),conic(-3,0,-3,0,0,0))"), try expected("[(0,0)]"))
        for source in [
            "intersections(conic(1,1,1,0,0,-1),conic(3,3,3,0,0,-3))",
            "intersections(conic(1,0,-1,1,3,-2),conic(2,5,3,-1,-2,-1))"
        ] {
            XCTAssertThrowsError(try evaluate(source)) { error in
                guard case GeometryError.nonUniqueIntersection = error else { return XCTFail("Expected a certified common real component, got \(error)") }
            }
        }
    }

    func testGeneralProjectionPreservesRatiosOrReportsUnresolvedPrecision() throws {
        let object = try XCTUnwrap(try MathEngine().evaluate("conic(1/3,2/3,1,4/3,5/3,2)").geometryValue)
        let projected = try XCTUnwrap(GeometryOperations.certifiedQuadraticProjection(of: object))
        guard case .quadratic(let a,let b,let c,let d,let e,let f) = projected else { return XCTFail("Expected a coefficient-preserving quadratic") }
        XCTAssertEqual([a,b,c,d,e,f], [1,2,3,4,5,6])
        let previouslyUnresolved = "conic(1+1e-30,1e-30,1,0,0,-1)"
        let exactObject = try XCTUnwrap(try MathEngine().evaluate(previouslyUnresolved).geometryValue)
        XCTAssertThrowsError(try GeometryOperations.certifiedQuadraticProjection(of: exactObject)) { error in
            XCTAssertEqual((error as? MathError)?.code, "non_convergence")
            XCTAssertTrue(error.localizedDescription.contains("coefficient ratios"))
        }
        // Subtracting the circle gives 10^-30*x*(x+y)=0. The native
        // coefficient-factor path now obtains these four intersections before
        // the unchanged, deliberately strict coefficient projection boundary.
        let points = try XCTUnwrap(try evaluate("intersections(circle((0,0),1),\(previouslyUnresolved))").listValue)
        XCTAssertEqual(points.count, 4)
        let expectedPoints: [(Double, Double)] = [(-sqrt(0.5),sqrt(0.5)),(0,-1),(0,1),(sqrt(0.5),-sqrt(0.5))]
        for (value, expectedPoint) in zip(points, expectedPoints) {
            let point = try XCTUnwrap(value.pointValue)
            XCTAssertEqual(try point.x.requireReal(), expectedPoint.0)
            XCTAssertEqual(try point.y.requireReal(), expectedPoint.1)
        }
    }
}
