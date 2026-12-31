import Foundation
import XCTest
import AxiomMath
import AxiomGeometry
import AxiomDocument
@testable import AxiomAutomation

final class ConicAreaOperationTests: XCTestCase {
    private func area(_ expression: String, degrees: Bool = false) throws -> MathValue {
        let result = try AutomationService().execute(.init(operation: "evaluate", arguments: [
            "expression": .string(expression), "angleMode": .string(degrees ? "degrees" : "radians")]))
        XCTAssertEqual(result["exact"], .bool(false))
        return try result["value"].decode(MathValue.self)
    }

    func testOriginalZeroRotationAndExistingEllipseHaveEqualArea() throws {
        let original = try area("area(ellipse((0,0),2,1))")
        XCTAssertEqual(try area("area(rotate(ellipse((0,0),2,1),(0,0),0))"), original)
        XCTAssertEqual(try area("rotate(ellipse((0,0),2,1),(0,0),0).area"), original)
    }

    func testIndependentTransformCompositionsRetainAreaScaling() throws {
        XCTAssertEqual(try area("area(rotate(ellipse((0,0),2,1),(0,0),90))", degrees: true).requireReal(), 2 * Double.pi)
        XCTAssertEqual(try area("area(translate(ellipse((0,0),2,1),(3,4)))").requireReal(), 2 * Double.pi)
        XCTAssertEqual(try area("area(dilate(ellipse((0,0),2,1),(0,0),-3))").requireReal(), 56.548667764616276)
        XCTAssertEqual(try area("area(reflect(ellipse((0,0),2,1),line((0,0),(1,0))))").requireReal(), 2 * Double.pi)
    }

    func testSharedWorkspacePropertySurvivesSavedGeometryRoundTrip() throws {
        let geometry = GeometryDocument(nodes: [
            .init(id: "o", construction: .freePoint(.init(x: 0, y: 0))),
            .init(id: "e", construction: .conic(.ellipse(center: .init(x: 0, y: 0), semiMajor: 2, semiMinor: 1, rotation: 0))),
            .init(id: "r", construction: .rotate(object: "e", center: "o", angle: 0))
        ])
        let reopened = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(geometry))
        XCTAssertEqual(reopened, geometry)
        let result = try WorkspaceGeometryEvaluator.evaluate(reopened)
        let image = try XCTUnwrap(result.values["r"])
        XCTAssertEqual(try XCTUnwrap(image.geometryValue).kind, .conic)
        let measured = try WorkspaceGeometryEvaluator.property("area", of: image)
        XCTAssertFalse(measured.isExact)
        XCTAssertEqual(try measured.requireReal(), 2 * Double.pi)
        let service = AutomationService()
        let arguments: [String: JSONValue] = ["op": .string("property"), "id": .string("r"),
            "property": .string("area"), "geometry": try .from(reopened)]
        let response = try service.execute(.init(operation: "geometry", arguments: arguments))
        XCTAssertEqual(try response["value"].decode(MathValue.self), measured)
        XCTAssertEqual(response["exact"], .bool(false))
    }
}
