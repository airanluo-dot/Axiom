import Foundation
import XCTest
import AxiomMath
import AxiomPlot
import AxiomDocument
@testable import AxiomAutomation

final class PlotInteractionTests: XCTestCase {
    private func graph(_ source: String, configuration: PlotInteractionConfiguration? = nil) -> MathBlock {
        MathBlock(kind: .plot2D, source: source, interaction: configuration)
    }

    private func point(_ block: MathBlock, path: [Int] = [], in document: WorkspaceDocument) throws -> Point2D {
        try XCTUnwrap(WorkspacePlotInteractions.describe(blockID: block.id, in: document).members.first { $0.path == path }?.point)
    }

    func testDraggingAnIndependentCoordinatePreservesItsDependentEquation() throws {
        let block = graph("(a,a^2)")
        let source = WorkspaceDocument(blocks: [block], variables: ["a": 2])
        let description = try WorkspacePlotInteractions.describe(blockID: block.id, in: source)
        XCTAssertEqual(description.members[0].dragAxes, ["x"])
        let changed = try WorkspacePlotInteractions.drag(blockID: block.id, to: .init(x: 3, y: 99), in: source)
        XCTAssertEqual(changed.blocks[0].source, block.source)
        XCTAssertEqual(try point(block, in: changed), .init(x: 3, y: 9))
        XCTAssertNotEqual(changed.revision, source.revision)
        XCTAssertEqual(source.variables["a"], 2)
    }

    func testLiteralAndVariableCoordinatesCommitTogether() throws {
        let block = graph("(a,2)")
        let source = WorkspaceDocument(blocks: [block], variables: ["a": 1])
        let changed = try WorkspacePlotInteractions.drag(blockID: block.id, to: .init(x: -4.5, y: 7.25), in: source)
        XCTAssertEqual(try point(block, in: changed), .init(x: -4.5, y: 7.25))
        XCTAssertEqual(changed.blocks[0].id, source.blocks[0].id)
        XCTAssertTrue(changed.blocks[0].source.contains("a"))
    }

    func testNestedLiteralListsKeepTheirOriginalIdentityAndOtherCoordinates() throws {
        let block = graph("[[(1/3,2/3),(3,4)],[(5,6)]]")
        let source = WorkspaceDocument(blocks: [block])
        let changed = try WorkspacePlotInteractions.drag(blockID: block.id, path: [1, 2], to: .init(x: 9, y: 10), in: source)
        let engine = try WorkspaceEvaluator.makeEngine(changed).0
        let result = try engine.evaluate(changed.blocks[0].source)
        XCTAssertEqual(result.listValue?[0].listValue?[0], try engine.evaluate("(1/3,2/3)"))
        XCTAssertEqual(try point(block, path: [1, 2], in: changed), .init(x: 9, y: 10))
        XCTAssertEqual(try point(block, path: [2, 1], in: changed), .init(x: 5, y: 6))
    }

    func testWholeListAndDirectIndexedPointUseTheSameTypedAssignment() throws {
        for expression in ["P", "P[2]"] {
            let block = graph(expression)
            let source = WorkspaceDocument(blocks: [MathBlock(source: "P=[(1/3,2/3),(3,4)]"), block])
            let path = expression == "P" ? [2] : []
            let member = try XCTUnwrap(WorkspacePlotInteractions.describe(blockID: block.id, in: source).members.first { $0.path == path })
            XCTAssertEqual(member.pointTarget, "P[2]")
            let changed = try WorkspacePlotInteractions.drag(blockID: block.id, path: path, to: .init(x: 8, y: -9), in: source)
            let engine = try WorkspaceEvaluator.makeEngine(changed).0
            XCTAssertEqual(try engine.evaluate("P[1]"), try MathEngine().evaluate("(1/3,2/3)"))
            XCTAssertEqual(try point(block, path: path, in: changed), .init(x: 8, y: -9))
            XCTAssertEqual(changed.blocks[1].source, expression)
        }
    }

    func testUserDefinedIndexFunctionCannotBeMistakenForEditableStorage() throws {
        let block = graph("P[2]")
        let source = WorkspaceDocument(blocks: [MathBlock(source: "P=[(1,2),(3,4)]"),
            MathBlock(source: "at(L,k)=(k,k^2)"), block])
        let member = try XCTUnwrap(WorkspacePlotInteractions.describe(blockID: block.id, in: source).members.first)
        XCTAssertEqual(member.point, .init(x: 2, y: 4))
        XCTAssertTrue(member.dragAxes.isEmpty)
        XCTAssertThrowsError(try WorkspacePlotInteractions.drag(blockID: block.id, to: .init(x: 7, y: 8), in: source))
    }

    func testBroadcastCoordinatesEditSelectedListEntriesAndSharedScalarSources() throws {
        let literal = graph("([1,2],3)")
        let first = WorkspaceDocument(blocks: [literal])
        let changed = try WorkspacePlotInteractions.drag(blockID: literal.id, path: [2], to: .init(x: 8, y: 9), in: first)
        XCTAssertEqual(try point(literal, path: [1], in: changed), .init(x: 1, y: 9))
        XCTAssertEqual(try point(literal, path: [2], in: changed), .init(x: 8, y: 9))
        let symbolic = graph("(A,B)")
        let second = WorkspaceDocument(blocks: [MathBlock(source: "A=[1,2]"), MathBlock(source: "B=[3,4]"), symbolic])
        let updated = try WorkspacePlotInteractions.drag(blockID: symbolic.id, path: [2], to: .init(x: -5, y: 6), in: second)
        XCTAssertEqual(try point(symbolic, path: [1], in: updated), .init(x: 1, y: 3))
        XCTAssertEqual(try point(symbolic, path: [2], in: updated), .init(x: -5, y: 6))
    }

    func testSameVariableOnBothAxesKeepsItsEquationAndAxisLocksAreExplicit() throws {
        let diagonal = graph("(a,a)")
        let source = WorkspaceDocument(blocks: [diagonal], variables: ["a": 1])
        XCTAssertEqual(try WorkspacePlotInteractions.describe(blockID: diagonal.id, in: source).members[0].dragAxes, ["x"])
        let changed = try WorkspacePlotInteractions.drag(blockID: diagonal.id, to: .init(x: 4, y: 8), in: source)
        XCTAssertEqual(try point(diagonal, in: changed), .init(x: 4, y: 4))
        let locked = graph("(1,2)", configuration: .init(dragMode: .y))
        let lockedSource = WorkspaceDocument(blocks: [locked])
        let lockedResult = try WorkspacePlotInteractions.drag(blockID: locked.id, to: .init(x: 50, y: 7), in: lockedSource)
        XCTAssertEqual(try point(locked, in: lockedResult), .init(x: 1, y: 7))
    }

    func testExplicitTargetsApplyCoordinatesWithoutInventingAnInverse() throws {
        let block = graph("(f(a),b)", configuration: .init(xTarget: "a", yTarget: "b"))
        let source = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=t^2"), block], variables: ["a": 2, "b": 3])
        let changed = try WorkspacePlotInteractions.drag(blockID: block.id, to: .init(x: 4, y: 5), in: source)
        XCTAssertEqual(try point(block, in: changed), .init(x: 16, y: 5))
    }

    func testUndefinedListMemberDoesNotRenumberAVisibleClick() throws {
        let block = graph("[(1/0,0),(2,3)]", configuration: .init(clickAction: "selected -> index"))
        let source = WorkspaceDocument(blocks: [block], variables: ["selected": 0])
        let changed = try WorkspacePlotInteractions.click(blockID: block.id, path: [2], in: source)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(changed).0.evaluateReal("selected"), 2)
        XCTAssertNotEqual(changed.revision, source.revision)
        let member = try XCTUnwrap(WorkspacePlotInteractions.describe(blockID: block.id, in: source).members.first { $0.path == [1] })
        XCTAssertNil(member.point)
        XCTAssertNotNil(member.diagnostic)
    }

    func testConnectedCurveAndThreeDimensionalObjectsHaveRealClickActions() throws {
        for (source, kind) in [("polyline([(0,0),(1,1)])", BlockKind.plot2D), ("sphere((0,0,0),2)", BlockKind.plot3D)] {
            let block = MathBlock(kind: kind, source: source, interaction: .init(clickAction: "selected->index"))
            let document = WorkspaceDocument(blocks: [block], variables: ["selected": 0])
            let description = try WorkspacePlotInteractions.describe(blockID: block.id, in: document)
            XCTAssertEqual(description.members.count, 1)
            XCTAssertEqual(description.members[0].path, [])
            XCTAssertTrue(description.members[0].canClick)
            XCTAssertTrue(description.members[0].dragAxes.isEmpty)
            let changed = try WorkspacePlotInteractions.click(blockID: block.id, in: document)
            XCTAssertEqual(try WorkspaceEvaluator.makeEngine(changed).0.evaluateReal("selected"), 1)
        }
    }

    func testInvalidDragLeavesEveryOriginalValueAndLiteralUnchanged() throws {
        let slider = MathBlock(kind: .slider, slider: .init(variable: "a", minimum: 0, maximum: 2, value: 1))
        let block = graph("(a,5)")
        let source = WorkspaceDocument(blocks: [slider, block])
        let original = source
        XCTAssertThrowsError(try WorkspacePlotInteractions.drag(blockID: block.id, to: .init(x: 9, y: 10), in: source))
        XCTAssertEqual(source, original)
        XCTAssertThrowsError(try WorkspacePlotInteractions.drag(blockID: block.id, to: .init(x: .infinity, y: 10), in: source))
        var disabled = source; disabled.blocks[1].interaction = .init(dragMode: .none)
        XCTAssertThrowsError(try WorkspacePlotInteractions.drag(blockID: block.id, to: .init(x: 1, y: 2), in: disabled))
    }

    func testAPIAndDiskMutationsUseNewRevisionsAndRejectStaleCoordinates() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let block = graph("(1,2)", configuration: .init(clickAction: "a->a+1"))
        let source = WorkspaceDocument(blocks: [block], variables: ["a": 0])
        let store = DocumentStore(), url = directory.appendingPathComponent("graph.axiom")
        let saved = try store.save(source, to: url)
        let service = AutomationService(rootURL: directory)
        let arguments: [String: JSONValue] = ["path": .string("graph.axiom"), "blockID": .string(block.id.uuidString),
            "expectedRevision": .string(saved.revision.uuidString), "x": .number(6), "y": .number(7)]
        let moved = try service.execute(.init(operation: "plot.drag", arguments: arguments)).decode(WorkspaceDocument.self)
        XCTAssertNotEqual(moved.revision, saved.revision)
        XCTAssertEqual(try store.load(from: url), moved)
        XCTAssertThrowsError(try service.execute(.init(operation: "plot.drag", arguments: arguments)))
        XCTAssertEqual(try store.load(from: url), moved)
        let clicked = try service.execute(.init(operation: "plot.click", arguments: ["document": .from(moved),
            "blockID": .string(block.id.uuidString), "expectedRevision": .string(moved.revision.uuidString)])).decode(WorkspaceDocument.self)
        XCTAssertNotEqual(clicked.revision, moved.revision)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(clicked).0.evaluateReal("a"), 1)
        XCTAssertEqual(try store.load(from: url), moved)
    }

    func testInteractionMetadataCanBeAddedToAnOlderOpenDocument() throws {
        let configuration = try JSONDecoder().decode(PlotInteractionConfiguration.self, from: Data("{\"clickAction\":\"a->1\"}".utf8))
        XCTAssertEqual(configuration.dragMode, .automatic)
        XCTAssertEqual(configuration.clickAction, "a->1")
        let block = graph("(1,2)", configuration: configuration)
        let source = WorkspaceDocument(blocks: [block])
        let reopened = try JSONDecoder().decode(WorkspaceDocument.self, from: JSONEncoder().encode(source)).validated()
        XCTAssertEqual(reopened, source)
        var wrongKind = block; wrongKind.kind = .note
        XCTAssertThrowsError(try WorkspaceDocument(blocks: [wrongKind]).validated())
    }
}
