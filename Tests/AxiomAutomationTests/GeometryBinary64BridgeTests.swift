import Foundation
import XCTest
import AxiomMath
import AxiomGeometry
import AxiomDocument
@testable import AxiomAutomation

final class GeometryBinary64BridgeTests: XCTestCase {
    private func reopened(_ geometry: GeometryDocument, extra: [MathBlock] = []) throws -> (WorkspaceDocument, UUID) {
        let block = MathBlock(kind: .geometry, source: try WorkspaceGeometryBindings.encode(geometry))
        let document = WorkspaceDocument(blocks: [block] + extra)
        return (try DocumentCodec.decode(DocumentCodec.encode(document)), block.id)
    }

    func testStoredBinary64CoordinatesKeepTheirTypeBitsAndSignedZeroAfterReopening() throws {
        for coordinate: Double in [-0.0, Double.leastNonzeroMagnitude, 0.1, -Double.greatestFiniteMagnitude] {
            let geometry = GeometryDocument(nodes: [
                GeometryNode(id: "p", construction: .freePoint(.init(x: coordinate, y: -0.0)))
            ])
            let (document, id) = try reopened(geometry)
            let snapshot = try WorkspaceGeometryEvaluator.evaluate(blockID: id, in: document)
            let point = try XCTUnwrap(snapshot.values["p"]?.pointValue)
            guard case .real(let x) = point.x, case .real(let y) = point.y else {
                XCTFail("Stored binary64 coordinates became exact decimal values"); continue
            }
            XCTAssertEqual(x.bitPattern, coordinate.bitPattern)
            XCTAssertEqual(y.bitPattern, (-0.0).bitPattern)
            guard case .point(let rendered)? = snapshot.renderValues["p"] else {
                XCTFail("Missing native point"); continue
            }
            XCTAssertEqual(rendered.x.bitPattern, coordinate.bitPattern)
            XCTAssertEqual(rendered.y.bitPattern, (-0.0).bitPattern)
        }
    }

    func testDependentMidpointRejectsUnrepresentableBinary64ResultAfterReopening() throws {
        let geometry = GeometryDocument(nodes: [
            GeometryNode(id: "a", construction: .freePoint(.init(x: 0, y: 0))),
            GeometryNode(id: "b", construction: .freePoint(.init(x: Double.leastNonzeroMagnitude, y: 0))),
            GeometryNode(id: "s", construction: .segment(from: "a", to: "b")),
            GeometryNode(id: "g", construction: .pointOnSegment(segment: "s", parameter: 0.5))
        ])
        let (document, id) = try reopened(geometry)
        XCTAssertThrowsError(try WorkspaceGeometryEvaluator.evaluate(blockID: id, in: document))
        XCTAssertThrowsError(try AutomationService().execute(.init(operation: "geometry", arguments: [
            "op": .string("evaluate"), "document": .from(document), "blockID": .string(id.uuidString)
        ])))
    }

    func testExplicitExactExpressionsAndUserRealFunctionsKeepTheirOwnSemantics() throws {
        let geometry = GeometryDocument(nodes: [
            GeometryNode(id: "literal", construction: .freePoint(.init(x: 0.1, y: -0.0))),
            GeometryNode(id: "exact", construction: .freePoint(.init(x: 0, y: 0)),
                         parameterExpressions: ["x": "1/3", "y": "-1/7"])
        ])
        let (document, id) = try reopened(geometry, extra: [
            MathBlock(source: "real(x)=7"), MathBlock(source: "complex(x,y)=9")
        ])
        let snapshot = try WorkspaceGeometryEvaluator.evaluate(blockID: id, in: document)
        XCTAssertEqual(snapshot.values["literal"]?.pointValue?.x, .real(0.1))
        XCTAssertFalse(try XCTUnwrap(snapshot.values["literal"]).isExact)
        let point = try XCTUnwrap(snapshot.values["exact"]?.pointValue)
        XCTAssertTrue(point.isExact)
        XCTAssertEqual(point.x, .exact(try Rational(1, 3)))
        XCTAssertEqual(point.y, .exact(try Rational(-1, 7)))
        XCTAssertEqual(try MathEngine().evaluate("real(1/3)"), .exact(try Rational(1, 3)))
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(document).0.evaluate("real(1)"), .integer(7))
    }
}
