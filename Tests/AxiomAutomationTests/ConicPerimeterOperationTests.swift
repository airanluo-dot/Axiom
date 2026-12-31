import Foundation
import XCTest
import AxiomMath
import AxiomGeometry
@testable import AxiomAutomation

final class ConicPerimeterOperationTests: XCTestCase {
    private let reference = 9.688448220547675

    private func document() -> GeometryDocument {
        GeometryDocument(nodes: [
            .init(id: "o", construction: .freePoint(.init(x: 0, y: 0))),
            .init(id: "e", construction: .conic(.ellipse(center: .init(x: 0, y: 0),
                semiMajor: 2, semiMinor: 1, rotation: 0))),
            .init(id: "r", construction: .rotate(object: "e", center: "o", angle: 0))
        ])
    }

    func testActualAutomationIdentityRotationAndMemberProperty() throws {
        for expression in ["perimeter(ellipse((0,0),2,1))",
                           "perimeter(rotate(ellipse((0,0),2,1),(0,0),0))",
                           "rotate(ellipse((0,0),2,1),(0,0),0).length"] {
            let response = try AutomationService().execute(.init(operation: "evaluate",
                arguments: ["expression": .string(expression)]))
            XCTAssertEqual(response["exact"], .bool(false))
            XCTAssertEqual(try response["value"].decode(MathValue.self).requireReal(), reference)
        }
    }

    func testWorkspaceGeometryPropertySurvivesDocumentReopen() throws {
        let original = document()
        let restored = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(restored, original)
        let values = try WorkspaceGeometryEvaluator.evaluate(restored).values
        let object = try XCTUnwrap(values["r"])
        XCTAssertEqual(try XCTUnwrap(object.geometryValue).kind, .conic)
        let result = try WorkspaceGeometryEvaluator.property("perimeter", of: object)
        XCTAssertFalse(result.isExact)
        XCTAssertEqual(try result.requireReal(), reference)
    }

    func testGeometryMeasureReturnsTheActualScalar() throws {
        let response = try AutomationService().execute(.init(operation: "geometry", arguments: [
            "op": .string("measure"), "geometry": try .from(document()),
            "id": .string("r"), "measurement": .string("length")
        ]))
        XCTAssertEqual(response, .number(reference))
    }
}
