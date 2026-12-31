import Foundation
import XCTest
import AxiomMath
import AxiomGeometry
@testable import AxiomAutomation

final class EllipseRotationTests: XCTestCase {
    private func evaluate(_ expression: String, degrees: Bool = false) throws -> MathValue {
        let reply = try AutomationService().execute(.init(operation: "evaluate", arguments: [
            "expression": .string(expression), "angleMode": .string(degrees ? "degrees" : "radians")
        ]))
        return try reply["value"].decode(MathValue.self)
    }

    func testRotationPreservesMeasuredLengthThroughExtremeScales() throws {
        for (a, b) in [(1, 1), (3, 2), (5, 4), (11, 3), (31, 7), (2, 7), (13, 11), (97, 101)] {
            for e in [-850, -8, 0, 8, 850] {
                let input = "ellipse((0,0),\(a)*2^(\(e)),\(b)*2^(\(e)))"
                let before = try evaluate("perimeter(\(input))")
                XCTAssertFalse(before.isExact)
                XCTAssertEqual(try evaluate("rotate(\(input),(0,0),0.5).length"), before, input)
            }
        }
    }

    func testCircularEllipseIsNotRescaledByRoundedSineAndCosine() throws {
        XCTAssertEqual(try evaluate("perimeter(rotate(ellipse((0,0),1,1),(0,0),0.5))").requireReal(), 2 * Double.pi)
        XCTAssertEqual(try evaluate("area(rotate(ellipse((0,0),2^850,2^(-850)),(0,0),0.5))").requireReal(), Double.pi)
    }

    func testOffCenterDegreeRotationPreservesExactAxesAndComposesDirections() throws {
        let input = "ellipse((5,6),7/3,1/7,30)"
        let value = try evaluate("rotate(\(input),(1,3),15)", degrees: true)
        let image = try XCTUnwrap(value.geometryValue)
        XCTAssertEqual(image.kind, .ellipse)
        guard image.kind == .ellipse else { return }
        XCTAssertFalse(value.isExact)
        let original = try XCTUnwrap(evaluate(input, degrees: true).geometryValue)
        XCTAssertEqual(Array(image.parameters.prefix(2)), Array(original.parameters.prefix(2)))
        XCTAssertTrue(image.parameters[0].isExact && image.parameters[1].isExact)
        let c = try XCTUnwrap(image.center)
        let t = Double.pi / 12
        XCTAssertEqual(try c.x.requireReal(), 1 + 4*cos(t) - 3*sin(t), accuracy: 1e-14)
        XCTAssertEqual(try c.y.requireReal(), 3 + 4*sin(t) + 3*cos(t), accuracy: 1e-14)
        XCTAssertEqual(try image.parameters[2].requireReal(), Double.pi / 4, accuracy: 1e-15)
        XCTAssertEqual(try JSONDecoder().decode(MathValue.self, from: JSONEncoder().encode(value)), value)
        let roundTrip = try evaluate("rotate(rotate(\(input),(1,3),15),(1,3),-15)", degrees: true)
        let restored = try XCTUnwrap(roundTrip.geometryValue)
        XCTAssertEqual(try restored.parameters[2].requireReal(), Double.pi / 6, accuracy: 1e-15)
        XCTAssertEqual(try XCTUnwrap(restored.center).x.requireReal(), 5, accuracy: 1e-14)
        XCTAssertEqual(try XCTUnwrap(restored.center).y.requireReal(), 6, accuracy: 1e-14)
    }

    func testNamedRotationRetainsTheGliderStartAndQuarterTurn() throws {
        let curve = "rotate(ellipse((1,0),2,1),(0,0),0.5)"
        let start = try XCTUnwrap(evaluate("glider(\(curve),0)").pointValue)
        let quarter = try XCTUnwrap(evaluate("glider(\(curve),1/4)").pointValue)
        XCTAssertEqual(try start.x.requireReal(), 3 * cos(0.5), accuracy: 1e-15)
        XCTAssertEqual(try start.y.requireReal(), 3 * sin(0.5), accuracy: 1e-15)
        XCTAssertEqual(try quarter.x.requireReal(), cos(0.5) - sin(0.5), accuracy: 1e-15)
        XCTAssertEqual(try quarter.y.requireReal(), sin(0.5) + cos(0.5), accuracy: 1e-15)
    }

    func testDirectedTurnAndLargeCenteredCancellation() throws {
        let rotated = try evaluate("rotate(ellipse((1,0),2,1),(0,0),directedangle((1,0),(0,0),(0,-1)))")
        let curve = try XCTUnwrap(rotated.geometryValue)
        XCTAssertEqual(curve.kind, .ellipse)
        XCTAssertEqual(try XCTUnwrap(curve.center).x.requireReal(), 0)
        XCTAssertEqual(try XCTUnwrap(curve.center).y.requireReal(), -1)
        XCTAssertEqual(try curve.parameters[2].requireReal(), -Double.pi / 2)
        let large = try evaluate("rotate(ellipse((2^1023,0),5,4),(2^1023,0),2.9)")
        let center = try XCTUnwrap(large.geometryValue?.center)
        XCTAssertEqual(try center.x.requireReal(), 0x1p1023)
        XCTAssertEqual(try center.y.requireReal(), 0)
    }

    func testDocumentRotationKeepsOriginalParameterDirectionAfterSave() throws {
        for scale in [0x1p-850, 1, 0x1p850] as [Double] {
            let o = GeometryPoint(x: 0, y: 0)
            let original = GeometryConic.ellipse(center: o, semiMajor: scale*5, semiMinor: scale*4, rotation: 0.25)
            let doc = GeometryDocument(nodes: [
                .init(id: "o", construction: .freePoint(o)),
                .init(id: "e", construction: .conic(original)),
                .init(id: "r", construction: .rotate(object: "e", center: "o", angle: -0.75))
            ])
            let reopened = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(doc))
            XCTAssertEqual(reopened, doc)
            let values = try reopened.evaluate()
            let rotated = try XCTUnwrap(values["r"])
            XCTAssertEqual(try GeometryMeasurements.length(rotated), try GeometryMeasurements.length(.conic(original)))
            guard case .conic(.ellipse(let center, let a, let b, let angle)) = rotated else {
                return XCTFail("An ellipse rotated off the coordinate axes must retain its parametric frame")
            }
            XCTAssertEqual(center, o)
            XCTAssertEqual(a, scale*5)
            XCTAssertEqual(b, scale*4)
            XCTAssertEqual(angle, -0.5, accuracy: 1e-15)
            let result = try WorkspaceGeometryEvaluator.evaluate(reopened)
            let image = try XCTUnwrap(result.values["r"])
            XCTAssertEqual(try WorkspaceGeometryEvaluator.property("perimeter", of: image).requireReal(),
                           try GeometryMeasurements.length(.conic(original)))
        }
    }
}
