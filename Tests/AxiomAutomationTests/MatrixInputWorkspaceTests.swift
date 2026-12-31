import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class MatrixInputWorkspaceTests: XCTestCase {
    func testMatrixCellActionsKeepStandardSelectorsWhenAUserFunctionSharesTheName() throws {
        let document = WorkspaceDocument(blocks: [
            MathBlock(source: "matrixAt(m,r,c)=99"),
            MathBlock(source: "A=10*r+c for r=[1,2];c=[1,2]")
        ])
        let before = try WorkspaceEvaluator.makeEngine(document).0
        XCTAssertEqual(try before.evaluate("A[1;2]"), .integer(12))
        XCTAssertEqual(try before.evaluate("matrixAt(A,1,2)"), .integer(99))
        let changed = try WorkspaceEvaluator.performAction("A[1;2]->A[2;1], A[2;1]->A[1;2]", in: document)
        let reopened = try DocumentCodec.decode(DocumentCodec.encode(changed))
        let after = try WorkspaceEvaluator.makeEngine(reopened).0
        XCTAssertEqual(try after.evaluate("A"), try MathEngine().evaluate("matrix([[11,21],[12,22]])"))
        XCTAssertEqual(try after.evaluate("matrixAt(A,1,2)"), .integer(99))
    }

    func testTypedMatrixAndOriginalEditorSpellingSurviveDocumentRoundTrip() throws {
        let first = MathBlock(source: "A=#24")
        let second = MathBlock(source: "B=r/c for r=[1,2];c=[1…4]")
        let third = MathBlock(source: "(A+B)[2;3]")
        let document = WorkspaceDocument(blocks: [third, second, first])
        let loaded = try DocumentCodec.decode(DocumentCodec.encode(document))
        XCTAssertEqual(loaded, document)
        let result = WorkspaceEvaluator.evaluate(loaded)
        XCTAssertTrue(result.diagnostics.isEmpty)
        XCTAssertEqual(result.results[third.id]?.value, .exact(try Rational(2, 3)))
        let graph = try AutomationService().execute(.init(operation: "plot2d", arguments: [
            "expression": .string("y=det(r*x+c for r=[1,2];c=[1,2])"), "samples": .number(16)
        ]))
        let points = try XCTUnwrap(graph["curve"]["segments"].arrayValue?.first?.arrayValue)
        XCTAssertGreaterThanOrEqual(points.count, 17)
        for point in points {
            let x = try XCTUnwrap(point["x"].numberValue), y = try XCTUnwrap(point["y"].numberValue)
            XCTAssertEqual(y, -x, accuracy: 1e-12)
        }
    }
}
