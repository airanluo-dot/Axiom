import Foundation
import XCTest
@testable import AxiomMath

final class SpatialEntityAccuracyTests: XCTestCase {
    private let engine = MathEngine()

    func testAnchoredDotUsesDisplacementsAndPreservesFreeVectorRules() throws {
        let source = "vector((1,2,3),(4,6,8)).dot(vector((-4,-5,-6),(-3,-3,-3)))"
        XCTAssertEqual(try engine.evaluate(source), .integer(26))
        XCTAssertEqual(try engine.evaluate("vector(1,0,0).dot([vector(2,3,4),vector(-1,0,1)])"),
                       .list([.integer(2),.integer(-1)]))
        XCTAssertEqual(try engine.evaluate("vector((1/3,1,2),(2/3,3,5)).dot(vector(3,2,1))"), .integer(8))
        XCTAssertThrowsError(try engine.evaluate("dot(vector((1,2,3),(4,6,8)),vector(1,2,3))"))
        XCTAssertThrowsError(try engine.evaluate("vector(1,0,0).dot(vector(1,2))"))
        XCTAssertThrowsError(try engine.evaluate("vector(1,0,0).dot((1,2,3))"))
        XCTAssertThrowsError(try engine.evaluate("vector(1,0,0).dot()"))
        let translated = "translate(vector((1,2,3),(4,6,8)),(7,8,9))"
        XCTAssertEqual(try engine.evaluate("\(translated).start"), try engine.evaluate("(8,10,12)"))
        XCTAssertEqual(try engine.evaluate("\(translated).end"), try engine.evaluate("(11,14,17)"))
        XCTAssertEqual(try engine.evaluate("\(translated).dot(vector(1,2,3))"), .integer(26))
    }

    func testOneFinalProjectionForUnitDirectionsAndPerimeters() throws {
        let h = sqrt(0.5)
        for expression in ["normalize(vector(1,1,0)).end", "normalize((1e400,1e400,0))",
                           "normalize((1e-400,1e-400,0))"] {
            let result = try XCTUnwrap(engine.evaluate(expression).pointValue)
            XCTAssertEqual(try result.coordinates.map { try $0.requireReal() }, [h,h,0], expression)
        }
        let exact = try engine.evaluate("normalize(vector(2,3,6)).end")
        XCTAssertEqual(exact, try engine.evaluate("(2/7,3/7,6/7)"))
        let triangle = "triangle((0,0,0),(1,0,1),(0,1,1))"
        // All three edges have squared length two. One final rounding of
        // sqrt(18) differs from three times the rounded sqrt(2).
        XCTAssertEqual(try engine.evaluateReal("\(triangle).perimeter"), sqrt(18.0))
        XCTAssertEqual(try engine.evaluateReal("\(triangle).area"), sqrt(0.75))
        XCTAssertEqual(try engine.evaluate("midpoint(segment((1/3,2,3),(1,0,0)))"), try engine.evaluate("(2/3,1,3/2)"))
        XCTAssertEqual(try engine.evaluate("distance((1,2,3),(3,5,9))"), .integer(7))
    }

    func testRotationRetainsAxisAndExactRationalTurns() throws {
        let degrees = MathEngine(angleMode: .degrees)
        for (source, expected) in [
            ("rotate3d((1,0,0),vector(1,1,0),180)", "(0,1,0)"),
            ("rotate3d((1e300,0,0),vector(1,1,0),180)", "(0,1e300,0)"),
            ("rotate3d((1,1,0),vector(1,1,0),90)", "(1,1,0)"),
            ("rotate3d((1/3,2/7,1),vector(1,1,0),360)", "(1/3,2/7,1)"),
            ("rotate3d((1,0,0),vector(1,1,1),120)", "(0,1,0)"),
            ("rotate3d((1,0,0),vector(1,1,1),-120)", "(0,0,1)"),
            ("rotate3d((1,0,0),vector(2,2,2),360*10^400+120)", "(0,1,0)"),
            ("rotate3d((1,0,0),vector(-2,-2,-2),120)", "(0,0,1)"),
            ("rotate3d((2,2,3),segment((1,2,3),(2,3,4)),120)", "(1,3,3)"),
            ("rotate3d(vector((1,2,3),(3,4,5)),vector(1,1,0),180).start", "(2,1,-3)"),
            ("rotate3d(vector((1,2,3),(3,4,5)),vector(1,1,0),180).end", "(4,3,-5)"),
            ("rotate3d(sphere((1,2,3),1/7),vector(1,1,0),180).center", "(2,1,-3)")
        ] {
            XCTAssertEqual(try degrees.evaluate(source), try degrees.evaluate(expected), source)
        }
        let quarter = try XCTUnwrap(degrees.evaluate("rotate3d((0,0,1),vector(1,1,0),90)").pointValue)
        XCTAssertEqual(try quarter.coordinates.map { try $0.requireReal() }, [sqrt(0.5),-sqrt(0.5),0])
        XCTAssertThrowsError(try degrees.evaluate("rotate3d((1,2,3),vector(0,0,0),0)"))
        XCTAssertThrowsError(try degrees.evaluate("rotate3d((1,2),vector(1,1,0),0)"))
    }

    func testApproximateAxesRemainApproximateAndUserOverridesCannotChangeRotation() throws {
        var degrees = MathEngine(angleMode: .degrees)
        try degrees.define(name: "sin", parameters: ["x"], expression: "0")
        try degrees.define(name: "cos", parameters: ["x"], expression: "0")
        let result = try degrees.evaluate("rotate3d((1,0,0),vector(0,0,1),45)")
        let point = try XCTUnwrap(result.pointValue)
        XCTAssertEqual(try point.x.requireReal(), sqrt(0.5), accuracy: Double.ulpOfOne)
        XCTAssertEqual(try point.y.requireReal(), sqrt(0.5), accuracy: Double.ulpOfOne)
        XCTAssertEqual(try XCTUnwrap(point.z).requireReal(), 0)
        let anchor = try degrees.evaluate("rotate3d((1,0,0),vector(a,a,0),180)", variables: ["a": 1])
        XCTAssertFalse(anchor.isExact)
        XCTAssertEqual(try XCTUnwrap(anchor.pointValue).coordinates.map { try $0.requireReal() }, [0,1,0])
    }
}
