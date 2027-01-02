import XCTest
import AxiomDocument
import AxiomMath
@testable import AxiomAutomation

final class MathToolInputStateTests: XCTestCase {
    func testInvalidSystemDraftDoesNotPoisonOrdinaryCalculationAndSurvivesSwitching() throws {
        var drafts = MathToolParameterDrafts()
        let unfinished = "{\"equations\": [\"x+y=1/3\","
        drafts["solve.system"] = unfinished
        XCTAssertThrowsError(try drafts.arguments(for: "solve.system"))

        var arguments = try drafts.arguments(for: "evaluate")
        arguments["expression"] = .string("1+1")
        let response = try AutomationService().execute(AutomationRequest(operation: "evaluate", arguments: arguments))
        XCTAssertEqual(response["text"], .string("2"))
        XCTAssertEqual(try response["value"].decode(MathValue.self), .integer(2))
        XCTAssertEqual(drafts["solve.system"], unfinished)
        XCTAssertThrowsError(try drafts.arguments(for: "solve.system"))
    }

    func testEachAdvancedOperationAndWindowOwnsItsDraft() throws {
        var first = MathToolParameterDrafts()
        first["matrix"] = "{\"exponent\":3}"
        first["integrate"] = "{\"breakpoints\":[0]}"
        first["statistics"] = "{unfinished"
        first["distribution"] = "{\"name\":\"normal\"}"
        XCTAssertEqual(try first.arguments(for: "matrix"), ["exponent": .number(3)])
        XCTAssertEqual(try first.arguments(for: "integrate"), ["breakpoints": .array([.number(0)])])
        XCTAssertEqual(try first.arguments(for: "distribution"), ["name": .string("normal")])
        XCTAssertEqual(try first.arguments(for: "limit"), [:])
        XCTAssertThrowsError(try first.arguments(for: "statistics"))
        var second = first
        second["matrix"] = "{"
        XCTAssertEqual(try first.arguments(for: "matrix"), ["exponent": .number(3)])
        XCTAssertThrowsError(try second.arguments(for: "matrix"))
        for operation in ["evaluate", "simplify", "expand", "factor", "differentiate", "solve", "series", "natural", "natural.interpret"] {
            first[operation] = "{"
            XCTAssertEqual(try first.arguments(for: operation), [:], operation)
        }
    }

    func testNativeRowsUseTheRealExactSystemSolverAndOriginalResiduals() throws {
        let draft = EquationSystemDraft(equations: ["x+y=1/3", "x-y=1/5"])
        let request = try draft.request(in: WorkspaceDocument())
        XCTAssertEqual(request.operation, "solve.system")
        XCTAssertEqual(try request.arguments["unknowns"]?.decode([String].self), ["x", "y"])
        let response = try AutomationService().execute(request)
        XCTAssertEqual(try response["solution"]["x"].decode(MathValue.self), .exact(try Rational(4, 15)))
        XCTAssertEqual(try response["solution"]["y"].decode(MathValue.self), .exact(try Rational(1, 15)))
        XCTAssertEqual(try response["residuals"].decode([MathValue].self), [.integer(0), .integer(0)])
        let display = EquationSystemResultPresentation(response)
        XCTAssertEqual(display.title, "唯一解")
        XCTAssertEqual(display.solution, ["x = 4/15", "y = 1/15"])
        XCTAssertEqual(display.residuals, ["第 1 式：左端 − 右端 = 0", "第 2 式：左端 − 右端 = 0"])
        XCTAssertNotNil(display.reducedMatrix)
        XCTAssertTrue(display.complete)
    }

    func testNoSolutionAndInfiniteSolutionsStayDistinctInNativePresentation() throws {
        let inconsistent = try AutomationService().execute(EquationSystemDraft(equations: ["x+y=1", "2*x+2*y=3"]).request(in: WorkspaceDocument()))
        XCTAssertEqual(inconsistent["status"], .string("none"))
        let none = EquationSystemResultPresentation(inconsistent)
        XCTAssertEqual(none.title, "无解")
        XCTAssertTrue(none.solution.isEmpty)
        XCTAssertTrue(none.residuals.isEmpty)

        let dependent = try AutomationService().execute(EquationSystemDraft(equations: ["x+y=1", "2*x+2*y=2"]).request(in: WorkspaceDocument()))
        XCTAssertEqual(dependent["status"], .string("infinite"))
        XCTAssertEqual(try dependent["nullspaceBasis"].decode([[MathValue]].self), [[.integer(-1), .integer(1)]])
        let infinite = EquationSystemResultPresentation(dependent)
        XCTAssertEqual(infinite.title, "无穷多解")
        XCTAssertEqual(infinite.solutionLabel, "一组特解")
    }

    func testUnknownDetectionUsesLexicalScopeAndDocumentParametersWithoutEvaluatingThem() throws {
        let workspace = WorkspaceDocument(blocks: [MathBlock(source: "a=2"), MathBlock(source: "f(t)=t+z")])
        let draft = EquationSystemDraft(equations: ["f(y)+sum(k,k,1,3)=a", "θ+y=pi"])
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["theta", "y", "z"])

        // An unfinished/uncomputable document value is a separate context error;
        // detecting identifiers must never try to evaluate it on every keystroke.
        let uncomputable = WorkspaceDocument(blocks: [MathBlock(source: "a=1/0")])
        XCTAssertEqual(try EquationSystemDraft(equations: ["x+a=2"]).detectedUnknowns(in: uncomputable), ["x"])
    }

    func testManualUnknownOrderAndCanonicalAliasesReachTheSolver() throws {
        let workspace = WorkspaceDocument()
        var draft = EquationSystemDraft(equations: ["θ+y=1/3", "theta-y=1/5"], automaticallyDetectUnknowns: false, unknowns: "y， θ")
        let request = try draft.request(in: workspace)
        XCTAssertEqual(try request.arguments["unknowns"]?.decode([String].self), ["y", "theta"])
        let response = try AutomationService().execute(request)
        XCTAssertEqual(EquationSystemResultPresentation(response).solution, ["y = 1/15", "theta = 4/15"])
        draft.unknowns = "θ, theta"
        XCTAssertThrowsError(try draft.request(in: workspace))
        draft.unknowns = "x, pi"
        XCTAssertThrowsError(try draft.request(in: workspace))
        draft.unknowns = "x+1"
        XCTAssertThrowsError(try draft.request(in: workspace))
    }

    func testRowDeletionKeepsSurvivingIdentityAndBlankRowsDoNotBecomeEquations() throws {
        var draft = EquationSystemDraft(equations: ["x=2", "y=3"])
        let firstID = try XCTUnwrap(draft.equations.first?.id)
        let secondID = draft.equations[1].id
        draft.addEquation()
        draft.removeEquation(id: firstID)
        XCTAssertEqual(draft.equations[0].id, secondID)
        XCTAssertEqual(draft.equations[0].source, "y=3")
        let request = try draft.request(in: WorkspaceDocument())
        XCTAssertEqual(try request.arguments["equations"]?.decode([String].self), ["y=3"])
        let response = try AutomationService().execute(request)
        XCTAssertEqual(try response["solution"]["y"].decode(MathValue.self), .integer(3))
        draft.removeEquation(id: draft.equations[1].id)
        draft.removeEquation(id: secondID)
        XCTAssertEqual(draft.equations.count, 1)
        XCTAssertEqual(draft.equations[0].id, secondID)
    }

    func testIncompleteAndEmptyRowsFailBeforeSubmittingAnInventedSystem() throws {
        XCTAssertThrowsError(try EquationSystemDraft().request(in: WorkspaceDocument()))
        XCTAssertThrowsError(try EquationSystemDraft(equations: ["x+y=", "x-y=1"]).request(in: WorkspaceDocument())) {
            XCTAssertTrue($0.localizedDescription.contains("第 1 行"))
        }
        XCTAssertThrowsError(try EquationSystemDraft(equations: ["1=1"]).request(in: WorkspaceDocument()))
    }

    func testRetainedRowEditingAndUndoWritebackRemainOnTheSameIdentityAfterDeletion() throws {
        var draft = EquationSystemDraft(equations: ["x=1", "y=2", "x+y=3"])
        let removedID = draft.equations[0].id
        let editedID = draft.equations[1].id
        let remainingID = draft.equations[2].id
        let previousSource = try XCTUnwrap(draft.equationSource(id: editedID))
        // This is the shared setter retained by FormulaEditor's local history.
        // Replaying it tests the writeback path, not AppKit's UndoManager on Linux.
        let writeEditedRow: (String) -> Bool = { draft.setEquationSource($0, id: editedID) }
        draft.removeEquation(id: removedID)
        XCTAssertEqual(draft.equations.map(\.id), [editedID, remainingID])
        XCTAssertTrue(writeEditedRow("y=4"))
        XCTAssertEqual(draft.equationSource(id: editedID), "y=4")
        XCTAssertEqual(draft.equationSource(id: remainingID), "x+y=3")
        let edited = try AutomationService().execute(draft.request(in: WorkspaceDocument()))
        XCTAssertEqual(try edited["solution"]["x"].decode(MathValue.self), .integer(-1))
        XCTAssertEqual(try edited["solution"]["y"].decode(MathValue.self), .integer(4))

        XCTAssertTrue(writeEditedRow(previousSource))
        let undone = try AutomationService().execute(draft.request(in: WorkspaceDocument()))
        XCTAssertEqual(try undone["solution"]["x"].decode(MathValue.self), .integer(1))
        XCTAssertEqual(try undone["solution"]["y"].decode(MathValue.self), .integer(2))
        draft.removeEquation(id: editedID)
        let remaining = draft.equations
        XCTAssertFalse(writeEditedRow("y=99"))
        XCTAssertFalse(writeEditedRow(previousSource))
        XCTAssertNil(draft.equationSource(id: editedID))
        XCTAssertEqual(draft.equations, remaining)
    }

    func testNativeNonlinearInitialValuesUseTheActualEngineAndStayLocalCandidates() throws {
        let draft = EquationSystemDraft(equations: ["x^2+y^2=5", "x-y=1"], initialValues: "9/5, 4/5")
        let request = try draft.request(in: WorkspaceDocument())
        XCTAssertEqual(try request.arguments["initial"]?.decode([Double].self), [1.8, 0.8])
        let response = try AutomationService().execute(request)
        XCTAssertEqual(response["status"], .string("candidate"))
        XCTAssertFalse(EquationSystemResultPresentation(response).complete)
        XCTAssertEqual(EquationSystemResultPresentation(response).title, "局部数值候选")
        XCTAssertEqual(try XCTUnwrap(response["solution"]["x"].numberValue), 2, accuracy: 1e-7)
        XCTAssertEqual(try XCTUnwrap(response["solution"]["y"].numberValue), 1, accuracy: 1e-7)
        var invalid = draft
        invalid.initialValues = "1"
        XCTAssertThrowsError(try invalid.request(in: WorkspaceDocument()))
        invalid.initialValues = "1/0, 2"
        XCTAssertThrowsError(try invalid.request(in: WorkspaceDocument()))
    }

    func testFailedNumericalSearchCannotBeDisplayedAsNoSolution() throws {
        let request = try EquationSystemDraft(equations: ["x^2+1=0"], initialValues: "0").request(in: WorkspaceDocument())
        let response = try AutomationService().execute(request)
        XCTAssertEqual(response["status"], .string("undetermined"))
        XCTAssertEqual(EquationSystemResultPresentation(response).title, "未能确定解集")
        XCTAssertEqual(EquationSystemResultPresentation(response).solutionLabel, "最后一次迭代值（未通过验算）")
    }

    func testGuardedFamilyIsNotRenderedAsAnUnqualifiedParticularSolution() throws {
        let workspace = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=1")])
        let request = try EquationSystemDraft(equations: ["f(1/x)=1", "x+y=0"]).request(in: workspace)
        let response = try AutomationService().execute(request)
        XCTAssertEqual(response["status"], .string("infinite"))
        XCTAssertNotEqual(response["solutionSet"], .null)
        XCTAssertTrue(EquationSystemResultPresentation(response).solution.isEmpty)
        XCTAssertTrue(EquationSystemResultPresentation(response).residuals.isEmpty)
    }
}
