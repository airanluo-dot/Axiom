import Foundation
import XCTest
@testable import AxiomMath

final class GeometryValueTests: XCTestCase {
    func testExactLinesIntersectionsAndCircumcircle() throws {
        let engine = MathEngine()
        let intersection = try engine.evaluate("intersection(line((0,0),(3,1)),line((1,0),(1,1)),1)")
        XCTAssertEqual(intersection, try engine.evaluate("(1,1/3)"))
        XCTAssertEqual(try engine.evaluate("circumcircle((0,0),(6,0),(0,8)).center"), try engine.evaluate("(3,4)"))
        XCTAssertEqual(try engine.evaluate("circumcircle((0,0),(6,0),(0,8)).radius"), .integer(5))
        XCTAssertEqual(try engine.evaluate("intersections(line((0,0),(1,0)),line((0,1),(1,1)))"), .list([]))
        XCTAssertThrowsError(try engine.evaluate("intersections(line((0,0),(1,0)),line((2,0),(3,0)))"))
    }

    func testAngleCarriesUnitsAndParticipatesInArithmetic() throws {
        let radians = MathEngine(), degrees = MathEngine(angleMode: .degrees)
        let directed = try radians.evaluate("directedangle((1,0),(0,0),(0,-1))")
        XCTAssertEqual(try directed.requireReal(), -.pi / 2, accuracy: 1e-14)
        XCTAssertEqual(try degrees.evaluateReal("angle((1,0),(0,0),(0,-1))+1"), 91, accuracy: 1e-12)
        XCTAssertEqual(try degrees.evaluateReal("directedangle((1,0),(0,0),(0,-1)).radians"), -.pi / 2, accuracy: 1e-14)
        XCTAssertEqual(try degrees.evaluateReal("coterminal(directedangle((1,0),(0,0),(0,-1)))"), 270, accuracy: 1e-12)
        XCTAssertThrowsError(try radians.evaluate("angle((0,0),(0,0),(1,0))"))
        let roundTrip = try JSONDecoder().decode(MathValue.self, from: JSONEncoder().encode(directed))
        XCTAssertEqual(roundTrip, directed)
    }

    func testPolygonListBoundaryAndConcaveInteriorAngles() throws {
        let engine = MathEngine(angleMode: .degrees)
        let source = "polygon([(0,0),(2,0),(2,2),(1,1),(0,2)])"
        XCTAssertEqual(try engine.evaluate(source + ".area"), .integer(3))
        let angles = try XCTUnwrap(engine.evaluate(source + ".angles").listValue)
        XCTAssertEqual(try angles.map { try $0.requireReal() }.reduce(0,+), 540, accuracy: 1e-10)
        XCTAssertEqual(try angles[3].requireReal(), 270, accuracy: 1e-10)
        XCTAssertThrowsError(try engine.evaluate("polygon([(0,0),(2,2),(0,2),(2,0)]).area"))
        let circles = try XCTUnwrap(engine.evaluate("circle([(0,0),(1,1)],[1,2])").listValue)
        XCTAssertEqual(circles.count, 2)
        XCTAssertEqual(circles[1].geometryValue?.radius, .integer(2))
    }

    func testTransformsRemainGeometricAndExactWhenPossible() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("reflect(circle((2,3),1),line((0,0),(0,1))).center"), try engine.evaluate("(-2,3)"))
        XCTAssertEqual(try engine.evaluate("translate(line((0,0),(1,0)),(0,2))=line((0,2),(1,2))"), .boolean(true))
        XCTAssertEqual(try engine.evaluate("dilate(circle((2,3),1),(0,0),-2).radius"), .integer(2))
        XCTAssertEqual(try engine.evaluate("dilate(circle((2,3),1),(4,5),0)"), try engine.evaluate("(4,5)"))
        XCTAssertThrowsError(try engine.evaluate("circle((0,0),-1)"))
        XCTAssertEqual(try engine.evaluate("circle((0,0),0).area"), .real(0))
    }

    func testStrictGeometryCodecAndCustomFunctionMetadata() throws {
        let line = try MathEngine().evaluate("line((0,0),(1,1))")
        XCTAssertEqual(try JSONDecoder().decode(MathValue.self, from: JSONEncoder().encode(line)), line)
        let malformed = Data(#"{"kind":"circle","points":[],"parameters":[],"turns":0}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(MathGeometryObject.self, from: malformed))
        var engine = MathEngine()
        try engine.define(name: "at", parameters: ["x"], expression: "x+1")
        XCTAssertTrue(engine.customFunctionNames.contains("at"))
        XCTAssertFalse(engine.customFunctionNames.contains("sin"))
        XCTAssertFalse(engine.customFunctionNames.contains("builtin"))
    }
}
