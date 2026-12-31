import AxiomDocument
import AxiomMath
import AxiomPlot
import XCTest
@testable import AxiomAutomation

final class DragSourceTests: XCTestCase {
    private func drag(_ source: String, to destination: Point2D, path: [Int] = []) throws -> String {
        let block = MathBlock(kind: .plot2D, source: source)
        let doc = WorkspaceDocument(blocks: [block])
        let moved = try WorkspacePlotInteractions.drag(blockID: block.id, path: path, to: destination, in: doc)
        let reopened = try DocumentCodec.decode(DocumentCodec.encode(moved))
        let member = try XCTUnwrap(WorkspacePlotInteractions.describe(blockID: block.id, in: reopened)
            .members.first { $0.path == path })
        let point = try XCTUnwrap(member.point)
        XCTAssertEqual(point.x.bitPattern, destination.x.bitPattern)
        XCTAssertEqual(point.y.bitPattern, destination.y.bitPattern)
        XCTAssertEqual(doc.blocks[0].source, source)
        return reopened.blocks[0].source
    }

    func testTheActualMouseThenKeyboardDestinationsStayReadableAndExact() throws {
        let mouse = Point2D(x: 2.9999995410890516, y: 4.000000310611482)
        let dragged = try drag("(1,2)", to: mouse)
        XCTAssertEqual(dragged, "(2.9999995410890516, 4.000000310611482)")
        // This is the original destination after the old keyboard screen
        // projection. The unprojected keyboard step has a separate test.
        let moved = try drag(dragged, to: Point2D(x: 3.1999995410890527, y: mouse.y))
        XCTAssertEqual(moved, "(3.1999995410890527, 4.000000310611482)")
        let point = try XCTUnwrap(MathEngine().evaluate(moved).pointValue)
        XCTAssertEqual(point.x, .exact(try Rational(decimal: "3.1999995410890527")))
        XCTAssertEqual(point.y, .exact(try Rational(decimal: "4.000000310611482")))
    }

    func testKeepingOneScreenCoordinatePreservesTheUnderlyingExactSource() throws {
        for expression in ["1/3", "-(1/3)", "0.100000000000000000000000000001", "(2^90+1)/2^90"] {
            let engine = MathEngine()
            let original = try engine.evaluate(expression)
            let approximate = try XCTUnwrap(original.projectedReal())
            let moved = try drag("(0," + expression + ")", to: .init(x: 7.5, y: approximate))
            let point = try XCTUnwrap(engine.evaluate(moved).pointValue)
            XCTAssertEqual(point.y, original)
        }
    }

    func testNestedListMovePreservesTheOtherPointsAndTheUntouchedAxis() throws {
        let source = "[[(0,1/3),(5,7/13)],[(8,9)]]"
        let result = try drag(source, to: .init(x: -1.25, y: 7.0 / 13.0), path: [1, 2])
        let expected = "[[(0,1/3),(-1.25,7/13)],[(8,9)]]"
        XCTAssertEqual(try MathEngine().evaluate(result), try MathEngine().evaluate(expected))
    }
}
