import Foundation
import XCTest
@testable import AxiomMath

final class PlanarConstructionAccuracyTests: XCTestCase {
    private let engine = MathEngine(angleMode: .degrees)

    func testSupplementUsesTheOriginalOrientationAndStoredTurns() throws {
        for (source, expected) in [
            ("angle((1,0),(0,0),(0,-1))",90.0),
            ("angle((1,0),(0,0),(1,-1))",135.0),
            ("angle((1,0),(0,0),(-1,-1))",45.0),
            ("directedangle((1,0),(0,0),(0,-1))",270.0),
            ("coterminal(directedangle((1,0),(0,0),(0,-1)))",-90.0),
            ("directedangle((1,0),(0,0),(-1,0))",0.0),
            ("directedangle((1,0),(0,0),(2,0))",180.0),
            ("angleObject((1,0),(0,0),(0,1),true,-3,true)",1170.0)
        ] {
            let supplement = try engine.evaluate("supplement(\(source))")
            XCTAssertEqual(try supplement.requireReal(), expected, accuracy: 1e-12, source)
            let original = try engine.evaluateReal("\(source).measure")
            XCTAssertEqual(try supplement.requireReal() + original, 180, accuracy: 1e-12, source)
            let restored = try JSONDecoder().decode(MathValue.self, from: JSONEncoder().encode(supplement))
            XCTAssertEqual(restored, supplement)
        }
        let straight = "directedangle((1,0),(0,0),(-1,0))"
        XCTAssertEqual(try engine.evaluateReal("reflect(\(straight),line((0,0),(1,0))).measure"), -180)
    }

    func testBisectorPreservesRationalDirectionsAndHalfTurnParity() throws {
        let cases = [
            ("angle((3,0),(0,0),(0,7))", "line((0,0),(1,1))"),
            ("angle((0,7),(0,0),(3,0))", "line((0,0),(1,1))"),
            ("angle((1,0),(0,0),(0,-1))", "line((0,0),(1,-1))"),
            ("directedangle((3,4),(0,0),(-3,4))", "line((0,0),(0,1))"),
            ("angle((1,0),(0,0),(-1,0))", "line((0,0),(0,1))"),
            ("angle((1e400,0),(0,0),(0,1e-400))", "line((0,0),(1,1))")
        ]
        for (angle, line) in cases {
            let ray = try engine.evaluate("anglebisector(\(angle))")
            XCTAssertTrue(ray.isExact)
            XCTAssertEqual(try engine.evaluate("supportingline(anglebisector(\(angle)))=\(line)"), .boolean(true))
        }
        let original = "directedangle((1,0),(0,0),(0,-1))"
        let a = try XCTUnwrap(engine.evaluate("anglebisector(\(original))").geometryValue)
        let b = try XCTUnwrap(engine.evaluate("anglebisector(coterminal(\(original)))").geometryValue)
        XCTAssertEqual(a.points[0],b.points[0])
        XCTAssertEqual(try a.points[1].scaled(by: .integer(-1)),b.points[1])
    }

    func testRotationIsExactForQuarterTurnsAndRationalRayPairs() throws {
        for (input, answer) in [
            ("rotate(circle((1e300,0),2),(0,0),90).center", "(0,1e300)"),
            ("rotate(circle((1,0),2),(0,0),360*10^400+90).center", "(0,1)"),
            ("rotate(circle((1,0),2),(0,0),directedangle((1,0),(0,0),(3,4))).center", "(3/5,4/5)"),
            ("rotate(circle((1,0),2),(0,0),angle((1,0),(0,0),(3,-4))).center", "(3/5,4/5)"),
            ("rotate(segment((1,0),(0,1)),(0,0),directedangle((1,0),(0,0),(3,4))).end", "(-4/5,3/5)"),
            ("rotate(polygon((1,0),(0,1),(-1,0)),(0,0),90).vertices", "[(0,1),(-1,0),(0,-1)]"),
            ("rotate(circle((1,0),1/7),(0,0),30).radius", "1/7")
        ] {
            XCTAssertEqual(try engine.evaluate(input), try engine.evaluate(answer), input)
        }
        XCTAssertEqual(try engine.evaluate("rotate(line((1,0),(1,1)),(0,0),90)=line((0,1),(-1,1))"), .boolean(true))
        let near = try engine.evaluateReal("rotate(circle((1,0),1),(0,0),90+1e-30).center.x")
        XCTAssertEqual(near, -1.7453292519943295e-32, accuracy: 3e-48)
        XCTAssertNotEqual(near, 0)
    }

    func testOperatorImagesRetainOriginalShapesAndCollapseOnlyWhenProved() throws {
        let shape = "polygon((0,0),(1,0),(0,1))"
        for (source, expected) in [
            ("(\(shape)+(3,4)).vertices", "[(3,4),(4,4),(3,5)]"),
            ("((3,4)+\(shape)).vertices", "[(3,4),(4,4),(3,5)]"),
            ("(\(shape)-(3,4)).vertices", "[(-3,-4),(-2,-4),(-3,-3)]"),
            ("(matrix([[1,2],[3,4]])*\(shape)).vertices", "[(0,0),(1,3),(2,4)]"),
            ("matrix([[1,0],[0,0]])*line((2,0),(2,1))", "(2,0)"),
            ("matrix([[0,1],[0,0]])*ray((3,2),(4,2))", "(2,0)"),
            ("(-2*circle((1,2),1/7)).radius", "2/7"),
            ("(circle((1,2),1/7)*(-2)).center", "(-2,-4)"),
            ("0*line((2,3),(4,5))", "(0,0)")
        ] {
            XCTAssertEqual(try engine.evaluate(source), try engine.evaluate(expected), source)
        }
        XCTAssertThrowsError(try engine.evaluate("matrix([[1,2],[3,4]])*circle((0,0),1)"))
        XCTAssertThrowsError(try engine.evaluate("matrix([[1,2,3],[3,4,5]])*\(shape)"))
        XCTAssertThrowsError(try engine.evaluate("matrix([[1,i],[3,4]])*\(shape)"))
    }
}
