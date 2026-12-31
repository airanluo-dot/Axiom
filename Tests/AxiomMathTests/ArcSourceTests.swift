import Foundation
import XCTest
@testable import AxiomMath

final class ArcSourceTests: XCTestCase {
    func testCenteredArcRetainsExactSupportAndClosedEndpoints() throws {
        let engine = MathEngine()
        let arc = try XCTUnwrap(engine.evaluate("arcCenter((0,0),(1,1),(-1,1),true)").geometryValue)
        let support = try MathArcDescriptor(arc: arc)
        XCTAssertEqual(support.radiusSquared, 2)
        XCTAssertNotNil(arc.arcSource)
        XCTAssertTrue(arc.isExact)
        XCTAssertEqual(try support.point(at: 0), try XCTUnwrap(engine.evaluate("(1,1)").pointValue))
        XCTAssertEqual(try support.point(at: 1), try XCTUnwrap(engine.evaluate("(-1,1)").pointValue))
        XCTAssertEqual(arc.constructor.name, "arcCenter")
    }

    func testThreePointArcUsesTheMiddlePointToSelectTheLongDirection() throws {
        let engine = MathEngine()
        let arc = try XCTUnwrap(engine.evaluate("arc((1,0),(0,-1),(0,1))").geometryValue)
        let support = try MathArcDescriptor(arc: arc)
        guard case .endpoints(_, _, let ccw) = support.boundary else { return XCTFail("Expected source endpoints") }
        XCTAssertFalse(ccw)
        XCTAssertEqual(support.radiusSquared, 1)
        XCTAssertEqual(try arc.parameters[2].requireReal(), -3 * Double.pi / 2, accuracy: 1e-15)
        XCTAssertEqual(arc.constructor.name, "arc")
    }

    func testArcSourceAndSimilaritySurviveCodableAndReadableConstructors() throws {
        let engine = MathEngine()
        for source in ["arc((1,0),(0,-1),(0,1))",
                       "reflect(arcCenter((0,0),(1,0),(0,1),true),lineCoefficients(0,1,0))",
                       "translate(dilate(arcCenter((0,0),(1,1),(-1,1),true),(0,0),-2),(3,4))"] {
            let value = try engine.evaluate(source)
            let restored = try JSONDecoder().decode(MathValue.self, from: JSONEncoder().encode(value))
            XCTAssertEqual(restored, value)
            XCTAssertEqual(try engine.evaluate(restored.description), value, source)
            XCTAssertEqual(try MathArcDescriptor(arc: XCTUnwrap(restored.geometryValue)).radiusSquared,
                           try MathArcDescriptor(arc: XCTUnwrap(value.geometryValue)).radiusSquared)
        }
    }

    func testRawRadianInputsRetainTheirActualValuesAndLegacyJSON() throws {
        let value = try MathEngine().evaluate("arcRadians((0,0),1,0,2*pi)")
        let arc = try XCTUnwrap(value.geometryValue)
        XCTAssertNil(arc.arcSource)
        guard case .radians(_, let sweep, _, _) = try MathArcDescriptor(arc: arc).boundary else { return XCTFail("Expected raw radians") }
        XCTAssertEqual(sweep, try Rational(exactBinary64: 2 * Double.pi))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(arc)) as? [String: Any])
        json.removeValue(forKey: "arcSource")
        XCTAssertEqual(try JSONDecoder().decode(MathGeometryObject.self, from: JSONSerialization.data(withJSONObject: json)), arc)
        var degrees = MathEngine(); degrees.options.angleUnit = .degrees
        XCTAssertEqual(try degrees.evaluate("arcRadians((0,0),1,0,7)"), try MathEngine().evaluate("arcRadians((0,0),1,0,7)"))
    }

    func testForgedPresentationAndUnequalRadiiAreRejected() throws {
        let engine = MathEngine()
        let arc = try XCTUnwrap(engine.evaluate("arcCenter((0,0),(1,0),(0,1),true)").geometryValue)
        XCTAssertThrowsError(try MathGeometryObject(kind: .arc, points: arc.points,
            parameters: [.integer(2), arc.parameters[1], .real(0)], arcSource: arc.arcSource))
        let restoredDrawingCache = try MathGeometryObject(kind: .arc, points: arc.points,
            parameters: [arc.parameters[0], .real(0), .real(0)], arcSource: arc.arcSource)
        XCTAssertEqual(restoredDrawingCache, arc)
        XCTAssertThrowsError(try engine.evaluate("arcCenter((0,0),(1e-12,0),(0,2e-12),true)")) { error in
            XCTAssertEqual((error as? MathError)?.code, "domain_error")
        }
        XCTAssertThrowsError(try engine.evaluate("arc((0,0),(1,0),(2,0))"))
        XCTAssertThrowsError(try engine.evaluate("arcAffine(arcRadians((0,0),1,0,1),matrix([[1,1],[0,1]]),(0,0))"))
    }

    func testArcEndpointDerivationRetainsOriginalArgumentDomainsAndUserOverrides() throws {
        var engine = MathEngine()
        try engine.define(name: "arc", parameters: ["a", "b", "c"], expression: "a")
        XCTAssertEqual(try engine.evaluate("arc((1,0),(0,1),(-1,0))"), try engine.evaluate("(1,0)"))
        XCTAssertNotNil(try engine.evaluate("builtin(arc,(1,0),(0,1),(-1,0))").geometryValue?.arcSource)
        XCTAssertThrowsError(try engine.evaluate("builtin(arc,(1,0),(0,sqrt(-1)),(-1,0))"))
    }

    func testArcBudgetAndCancellationStayExplicit() async throws {
        XCTAssertThrowsError(try MathEngine().evaluate("arcCenter((0,0),(1e5000,0),(0,1e5000),true)")) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try MathEngine().evaluate("arc((1,0),(0,1),(-1,0))")
        }
        do { _ = try await task.value; XCTFail("Cancelled arc construction must stop") }
        catch is CancellationError { }
    }
}
