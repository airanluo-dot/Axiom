import Foundation
import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class TypedActionTests: XCTestCase {
    func testExistingScalarMirrorsRetainOnlyExactlyRepresentableValues() throws {
        let original = WorkspaceDocument(blocks: [MathBlock(source: "a=1")], variables: ["a":1])
        let half = try WorkspaceEvaluator.performAction("a->1/2", in: original)
        XCTAssertEqual(half.variables["a"], 0.5)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(half).0.evaluate("a"), .exact(try Rational(1,2)))
        let third = try WorkspaceEvaluator.performAction("a->1/3", in: original)
        XCTAssertNil(third.variables["a"])
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(third).0.evaluate("a"), .exact(try Rational(1,3)))
        let approximate = try WorkspaceEvaluator.performAction("a->sin(1)", in: original)
        XCTAssertEqual(approximate.variables["a"], Foundation.sin(1.0))
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(approximate).0.evaluate("a"), .real(Foundation.sin(1.0)))
        let huge = try WorkspaceEvaluator.performAction("a->10^400", in: original)
        XCTAssertNil(huge.variables["a"])
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(huge).0.evaluate("a"), try MathEngine().evaluate("10^400"))
    }

    func testExactSwapUsesPriorStateAndRetainsDefinitionIdentity() throws {
        let first = MathBlock(source: "a=1/3"), second = MathBlock(source: "b=2/3")
        let initial = WorkspaceDocument(blocks: [first, second])
        let result = try WorkspaceEvaluator.performAction("a → b, b -> a", in: initial)
        XCTAssertEqual(result.blocks.map(\.id), initial.blocks.map(\.id))
        let engine = try WorkspaceEvaluator.makeEngine(result).0
        XCTAssertEqual(try engine.evaluate("a"), .exact(try Rational(2, 3)))
        XCTAssertEqual(try engine.evaluate("b"), .exact(try Rational(1, 3)))
        XCTAssertTrue(result.variables.isEmpty)
        let reopened = try JSONDecoder().decode(WorkspaceDocument.self, from: JSONEncoder().encode(result)).validated()
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(reopened).0.evaluate("a+b"), .integer(1))
    }

    func testListsPointsAndMatricesAreValuesRatherThanDoubleConversions() throws {
        let initial = WorkspaceDocument(blocks: [MathBlock(source: "L=[1/3]"), MathBlock(source: "P=(1/3,2/3)"), MathBlock(source: "M=matrix([[1,2],[3,4]])")])
        let result = try WorkspaceEvaluator.performAction("L -> join(L,[2/3]); P -> P+(2/3,1/3); M -> M+M", in: initial)
        let engine = try WorkspaceEvaluator.makeEngine(result).0
        XCTAssertEqual(try engine.evaluate("L"), .list([.exact(try Rational(1, 3)), .exact(try Rational(2, 3))]))
        XCTAssertEqual(try engine.evaluate("P"), try MathEngine().evaluate("(1,1)"))
        XCTAssertEqual(try engine.evaluate("M"), try MathEngine().evaluate("matrix([[2,4],[6,8]])"))
        let again = try WorkspaceEvaluator.performAction("L -> join(L,[1])", in: result)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(again).0.evaluate("length(L)"), .integer(3))
    }

    func testAssignedCoordinateValuesAreExplicitAndOrdinaryEquationsStayUnbound() throws {
        let initial = WorkspaceDocument(blocks: [MathBlock(source: "x=5")])
        XCTAssertNil(WorkspaceEvaluator.sourceDefinitions(initial)["x"])
        let result = try WorkspaceEvaluator.performAction("x -> [1/3,2/3]", in: initial)
        let assignment = try XCTUnwrap(result.blocks.last)
        XCTAssertEqual(assignment.isValueDefinition, true)
        XCTAssertEqual(result.blocks[0], initial.blocks[0])
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(result).0.evaluate("sum(x)"), .integer(1))
        var invalid = assignment; invalid.kind = .note
        XCTAssertThrowsError(try WorkspaceDocument(blocks: [invalid]).validated())
    }

    func testApproximateComponentsAndComplexValuesSurviveEditableSourceRoundTrip() throws {
        let initial = WorkspaceDocument()
        let before = try WorkspaceEvaluator.makeEngine(initial).0
        let expected = try before.evaluate("[sin(1),1/3,complex(1,2)]")
        let result = try WorkspaceEvaluator.performAction("L -> [sin(1),1/3,complex(1,2)]", in: initial)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(result).0.evaluate("L"), expected)
        XCTAssertTrue(result.blocks[0].source.contains("real(complex("))
        XCTAssertFalse(try WorkspaceEvaluator.makeEngine(result).0.evaluate("L").isExact)
        let exactBinary = try Rational(exactBinary64: 0.1)
        XCTAssertNotEqual(exactBinary, try Rational(1, 10))
        XCTAssertEqual(try Rational(exactBinary64: 0.5), try Rational(1, 2))
    }

    func testNamedActionsExpandAtomicallyWithoutChangingDelimiterMeaning() throws {
        let initial = WorkspaceDocument(blocks: [
            MathBlock(kind: .action, title: "Swap", source: "a->b,b->a"),
            MathBlock(kind: .action, title: "Tick", source: "(Swap, L->[(1,2),(3,4)])")
        ], variables: ["a": 1, "b": 2])
        let result = try WorkspaceEvaluator.performAction("Tick", in: initial)
        XCTAssertEqual(result.variables["a"], 2); XCTAssertEqual(result.variables["b"], 1)
        let list = try WorkspaceEvaluator.makeEngine(result).0.evaluate("L")
        XCTAssertEqual(list.listValue?.count, 2)
        XCTAssertEqual(list.listValue?.first?.pointValue?.dimension, 2)
        let cycle = WorkspaceDocument(blocks: [MathBlock(kind: .action, title: "A", source: "B"), MathBlock(kind: .action, title: "B", source: "A")])
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("A", in: cycle))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("Swap,a->5", in: initial))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("a->1,,b->2", in: initial))
    }

    func testFailureDoesNotPublishEarlierTypedChangesOrOverrideFunctions() throws {
        let initial = WorkspaceDocument(blocks: [MathBlock(source: "L=[1]"), MathBlock(source: "f(x)=x+1")], variables: ["a": 2])
        let snapshot = initial
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("L->join(L,[2]); a->1/0", in: initial))
        XCTAssertEqual(initial, snapshot)
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("f -> [1,2]", in: initial))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("pi -> 3", in: initial))
        let shadowed = WorkspaceDocument(blocks: [MathBlock(source: "complex(x,y)=x+y")])
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("L -> [sin(1)]", in: shadowed))
    }

    func testSliderAssignmentsRespectBoundsAndDoNotRoundExactFractionsSilently() throws {
        let initial = WorkspaceDocument(blocks: [MathBlock(kind: .slider, slider: .init(variable: "a", minimum: 0, maximum: 2, value: 1))])
        let half = try WorkspaceEvaluator.performAction("a -> 1/2", in: initial)
        XCTAssertEqual(half.blocks[0].slider?.value, 0.5)
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("a -> 1/3", in: initial))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("a -> 3", in: initial))
    }

    func testAgentSessionUndoRestoresEntireTypedActionAsOneTransaction() throws {
        let service = AutomationService(sessions: WorkspaceSessionRegistry())
        let initial = WorkspaceDocument(blocks: [MathBlock(source: "L=[1/3]"), MathBlock(source: "P=(0,0)")])
        let opened = try service.execute(.init(operation: "session.open", arguments: ["document": .from(initial)]))
        let id = try XCTUnwrap(opened["id"].stringValue)
        let edited = try service.execute(.init(operation: "session.action", arguments: ["id": .string(id), "expression": .string("L->join(L,[2/3]),P->(1,2)")]))
        let changed = try edited["document"].decode(WorkspaceDocument.self)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(changed).0.evaluate("sum(L)"), .integer(1))
        let undone = try service.execute(.init(operation: "session.undo", arguments: ["id": .string(id)]))["document"].decode(WorkspaceDocument.self)
        XCTAssertEqual(undone.blocks, initial.blocks)
        let redone = try service.execute(.init(operation: "session.redo", arguments: ["id": .string(id)]))["document"].decode(WorkspaceDocument.self)
        XCTAssertEqual(redone.blocks, changed.blocks)
    }

    func testApproximateScalarReplacingDefinitionKeepsItsTypeAfterReopen() throws {
        let block = MathBlock(title: "Preserved identity", source: "P=(1,2)")
        let document = WorkspaceDocument(blocks: [block])
        let value = try MathEngine().evaluate("-sin(1)")
        let changed = try WorkspaceEvaluator.performAction("P->-sin(1)", in: document)
        XCTAssertEqual(changed.blocks[0].id, block.id)
        XCTAssertEqual(changed.blocks[0].title, block.title)
        XCTAssertTrue(changed.blocks[0].source.contains("real(complex("))
        XCTAssertNil(changed.variables["P"])
        let reopened = try JSONDecoder().decode(WorkspaceDocument.self, from: JSONEncoder().encode(changed))
        let actual = try WorkspaceEvaluator.makeEngine(reopened).0.evaluate("P")
        XCTAssertEqual(actual, value)
        guard case .real = actual else { return XCTFail("An approximate scalar must remain a real value") }
        let signedZero = try WorkspaceEvaluator.performAction("P->-real(complex(0,0))", in: document)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(signedZero).0.evaluateReal("P").sign, .minus)
        let slider = WorkspaceDocument(blocks: [MathBlock(kind: .slider, slider: .init(variable: "a", minimum: 0, maximum: 2, value: 1)),MathBlock(source: "a=1")])
        let updatedSlider = try WorkspaceEvaluator.performAction("a->1/2", in: slider)
        XCTAssertEqual(updatedSlider.blocks[0].slider?.value, 0.5)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(updatedSlider).0.evaluate("a"), .real(0.5))
    }

    func testFinalWorkspaceRoundTripCatchesConstructorGlobalChanges() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "real(x)=x+k"),MathBlock(source: "L=[0]")], variables: ["k":0])
        // The real wrapper agrees in the prior context k=0, then becomes a
        // different number when the same batch changes k. No state is committed.
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("L->[sin(1)],k->1", in: document))
        XCTAssertEqual(document.variables["k"], 0)
        XCTAssertEqual(document.blocks[1].source, "L=[0]")
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("L->repeat(sin(1),50000)", in: WorkspaceDocument()))
    }

    func testIndexedSwapsAndNestedMatrixWritesReadOnlyThePriorState() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "L=[1/3,2/3,[5,6]]"),MathBlock(source: "M=matrix([[1,2],[3,4]])"),MathBlock(source: "i=1")])
        let changed = try WorkspaceEvaluator.performAction("L[1]->L[2], L[2]->L[1], L[3][2]->7, M[1;2]->M[2;1], M[2;1]->M[1;2]", in: document)
        let engine = try WorkspaceEvaluator.makeEngine(changed).0
        XCTAssertEqual(try engine.evaluate("L"), try MathEngine().evaluate("[2/3,1/3,[5,7]]"))
        XCTAssertEqual(try engine.evaluate("M"), try MathEngine().evaluate("matrix([[1,3],[2,4]])"))
        XCTAssertEqual(changed.blocks.map(\.id), document.blocks.map(\.id))
        let again = try WorkspaceEvaluator.performAction("i->2,L[i]->9", in: changed)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(again).0.evaluate("L[1]"), .integer(9))
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(again).0.evaluate("L[2]"), .exact(try Rational(1,3)))
    }

    func testListSelectorsUseOneBasedIndicesAndRejectOverlappingWrites() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "L=[-1,2,-3,4]")])
        let filtered = try WorkspaceEvaluator.performAction("L[L<0]->0", in: document)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(filtered).0.evaluate("L"), try MathEngine().evaluate("[0,2,0,4]"))
        let selected = try WorkspaceEvaluator.performAction("L[[1,3]]->[5,6]", in: document)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(selected).0.evaluate("L"), try MathEngine().evaluate("[5,2,6,4]"))
        for source in ["L[0]->1", "L[5]->1", "L[1/2]->1", "L[[1,1]]->[2,3]", "L[[1,3]]->[5]", "L->[1],L[2]->4", "L[[true,false]]->0"] {
            XCTAssertThrowsError(try WorkspaceEvaluator.performAction(source, in: document), source)
        }
        let nested = WorkspaceDocument(blocks: [MathBlock(source: "L=[[1,2],[3,4]]")])
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("L[1]->[8,9],L[1][2]->0", in: nested))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("L[[1,2]][1]->0", in: nested))
        let matrix = WorkspaceDocument(blocks: [MathBlock(source: "M=matrix([[1,2]])")])
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("M[1;1]->(1,2)", in: matrix))
    }

    func testTableActionsUpdateActualCellsAndAppendRowsAtomically() throws {
        let block = MathBlock(kind: .table, title: "Measurements", table: TableData(columns: ["x_1","y_1"],rows: [["1","2"],["3","4"]]))
        let document = WorkspaceDocument(blocks: [block])
        let changed = try WorkspaceEvaluator.performAction("x_1->x_1+2,y_1[1]->x_1[2]", in: document)
        let table = try XCTUnwrap(changed.blocks[0].table)
        XCTAssertEqual(changed.blocks.count, 1); XCTAssertEqual(changed.blocks[0].id, block.id)
        XCTAssertEqual(try table.numericColumn(0), [3,5]); XCTAssertEqual(try table.numericColumn(1), [3,4])
        XCTAssertTrue(changed.variables.isEmpty)
        let appended = try WorkspaceEvaluator.performAction("x_1->join(x_1,[5]),y_1->join(y_1,[6])", in: document)
        XCTAssertEqual(appended.blocks[0].table?.rows.count, 3)
        XCTAssertEqual(try XCTUnwrap(appended.blocks[0].table).numericColumn(0), [1,3,5])
        XCTAssertEqual(try XCTUnwrap(appended.blocks[0].table).numericColumn(1), [2,4,6])
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("x_1->join(x_1,[5])", in: document))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("x_1[1]->1/3", in: document))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("x_1->3", in: document))
        XCTAssertEqual(document.blocks[0].table?.rows, [["1","2"],["3","4"]])
        let ambiguous = WorkspaceDocument(blocks: [MathBlock(kind: .table,table: .init(columns: ["x_1","x_1"],rows: [["1","2"]]))])
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("x_1->[3]", in: ambiguous))
    }
}
