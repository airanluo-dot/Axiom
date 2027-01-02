import XCTest
import AxiomDocument
import AxiomGeometry
import AxiomMath
@testable import AxiomAutomation

final class EquationSystemWorkspaceBindingTests: XCTestCase {
    private func geometry(symbol: String = "A", parameters: [String: String]? = nil) throws -> MathBlock {
        let source = try WorkspaceGeometryBindings.encode(GeometryDocument(nodes: [
            GeometryNode(id: "point", construction: .freePoint(.init(x: 3, y: 4)),
                         symbol: symbol, parameterExpressions: parameters)
        ]))
        return MathBlock(kind: .geometry, source: source)
    }

    private func table(name: String = "samples", rows: [String] = ["2", "4"]) -> MathBlock {
        MathBlock(kind: .table, table: .init(columns: [name], rows: rows.map { [$0] }))
    }

    private func scalar(_ value: JSONValue) throws -> Double {
        if let number = value.numberValue { return number }
        return try value.decode(MathValue.self).requireReal()
    }

    private func assertSolution(_ result: JSONValue, _ name: String, equals expected: Double,
                                file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(try scalar(result["solution"][name]), expected, accuracy: 1e-8, file: file, line: line)
        XCTAssertNotEqual(result["status"], .string("undetermined"), file: file, line: line)
        if let residuals = result["residuals"].arrayValue {
            for residual in residuals {
                XCTAssertLessThanOrEqual(abs(try scalar(residual)), 1e-9, file: file, line: line)
            }
        } else {
            XCTAssertLessThanOrEqual(try XCTUnwrap(result["maximumResidual"].numberValue, file: file, line: line),
                                    1e-9, file: file, line: line)
        }
    }

    func testGeometrySymbolIsAParameterInTheNativeSystemForm() throws {
        let workspace = WorkspaceDocument(blocks: [try geometry()])
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(workspace).0.evaluateReal("A.x"), 3)
        let draft = EquationSystemDraft(equations: ["x=A.x"], initialValues: "0")
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["x"])
        let request = try draft.request(in: workspace)
        XCTAssertEqual(try request.arguments["unknowns"]?.decode([String].self), ["x"])
        XCTAssertEqual(try request.arguments["initial"]?.decode([Double].self), [0])
        try assertSolution(AutomationService().execute(request), "x", equals: 3)
    }

    func testNumericColumnIsAParameterInTheNativeSystemForm() throws {
        let workspace = WorkspaceDocument(blocks: [table()])
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(workspace).0.evaluateReal("sum(samples)"), 6)
        let draft = EquationSystemDraft(equations: ["x=sum(samples)"], initialValues: "0")
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["x"])
        let request = try draft.request(in: workspace)
        XCTAssertEqual(try request.arguments["unknowns"]?.decode([String].self), ["x"])
        XCTAssertEqual(try request.arguments["initial"]?.decode([Double].self), [0])
        try assertSolution(AutomationService().execute(request), "x", equals: 6)
    }

    func testManualSystemCanUseAScalarFunctionOfANumericColumn() throws {
        // Keep an independent route past automatic name detection so a solver
        // error cannot be mistaken for the form's initial-value count error.
        let workspace = WorkspaceDocument(blocks: [table()])
        let draft = EquationSystemDraft(equations: ["x=sum(samples)"], automaticallyDetectUnknowns: false,
                                        unknowns: "x", initialValues: "0")
        let request = try draft.request(in: workspace)
        try assertSolution(AutomationService().execute(request), "x", equals: 6)
    }

    func testAliasesAndUserFunctionGlobalsUseTheSameWorkspaceBindings() throws {
        let workspace = WorkspaceDocument(blocks: [try geometry(symbol: "θ"), table(name: "β"),
                                                   MathBlock(source: "f(t)=t+theta.x+sum(beta)")])
        let draft = EquationSystemDraft(equations: ["x=f(1)"], initialValues: "0")
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["x"])
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(workspace).0.evaluateReal("f(1)"), 10)
        try assertSolution(AutomationService().execute(draft.request(in: workspace)), "x", equals: 10)
    }

    func testTextInvalidAndDisabledColumnsDoNotBecomeNumericBindings() throws {
        let numeric = MathBlock(kind: .table, table: .init(
            columns: ["θ", "samples", "mixed", "nonfinite", "invalid name"],
            rows: [["1", "2", "4", "inf", "5"], ["3", "4", "text", "1", "6"]]))
        let text = MathBlock(kind: .table, table: .init(columns: ["theta", "samples", "label"],
            rows: [["first", "red", "A"], ["second", "blue", "B"]]))
        var disabled = table(name: "samples", rows: ["100"])
        disabled.enabled = false
        let workspace = WorkspaceDocument(blocks: [numeric, text, disabled])
        let draft = EquationSystemDraft(equations: ["x+theta+samples+mixed+nonfinite+label=0"])
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["label", "mixed", "nonfinite", "x"])
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(workspace).0.evaluateReal("sum(theta)+sum(samples)"), 10)
    }

    func testDuplicateBindingsRemainUnboundAndKeepTheEngineDiagnostic() throws {
        let duplicates = MathBlock(kind: .table, table: .init(columns: ["θ", "theta"], rows: [["2", "4"]]))
        let duplicateTables = WorkspaceDocument(blocks: [duplicates])
        let tableDraft = EquationSystemDraft(equations: ["x+theta=1"], initialValues: "0,0")
        XCTAssertEqual(try tableDraft.detectedUnknowns(in: duplicateTables), ["theta", "x"])
        XCTAssertThrowsError(try tableDraft.request(in: duplicateTables)) {
            XCTAssertTrue($0.localizedDescription.contains("Duplicate numeric table column"))
        }

        let duplicateGeometry = WorkspaceDocument(blocks: [try geometry(symbol: "θ"), try geometry(symbol: "theta")])
        let geometryDraft = EquationSystemDraft(equations: ["x=theta.x"], initialValues: "0,0")
        XCTAssertEqual(try geometryDraft.detectedUnknowns(in: duplicateGeometry), ["theta", "x"])
        XCTAssertThrowsError(try geometryDraft.request(in: duplicateGeometry)) {
            XCTAssertTrue($0.localizedDescription.contains("Duplicate definition or Unicode alias"))
        }

        let conflict = WorkspaceDocument(blocks: [table(), MathBlock(source: "samples=7")])
        let conflictDraft = EquationSystemDraft(equations: ["x=samples"], initialValues: "0")
        XCTAssertEqual(try conflictDraft.detectedUnknowns(in: conflict), ["x"])
        XCTAssertThrowsError(try conflictDraft.request(in: conflict)) {
            XCTAssertTrue($0.localizedDescription.contains("conflicts with an explicit variable"))
        }
    }

    func testInvalidAndCollidingDeclarationsDoNotReserveUnboundValueNames() throws {
        let functionConflict = WorkspaceDocument(blocks: [table(name: "f"), MathBlock(source: "f(t)=t")])
        let functionDraft = EquationSystemDraft(equations: ["x+f=1"], initialValues: "0,0")
        XCTAssertEqual(try functionDraft.detectedUnknowns(in: functionConflict), ["f", "x"],
                       "A function declaration does not bind a scalar, and its colliding table column is rejected")
        XCTAssertThrowsError(try functionDraft.request(in: functionConflict)) {
            XCTAssertTrue($0.localizedDescription.contains("conflicts with an explicit variable"))
        }

        let duplicateScalars = WorkspaceDocument(blocks: [MathBlock(source: "a=1"), MathBlock(source: "a=2")])
        let scalarDraft = EquationSystemDraft(equations: ["x+a=1"], initialValues: "0,0")
        XCTAssertEqual(try scalarDraft.detectedUnknowns(in: duplicateScalars), ["a", "x"])
        XCTAssertThrowsError(try scalarDraft.request(in: duplicateScalars)) {
            XCTAssertTrue($0.localizedDescription.contains("Duplicate definition or Unicode alias"))
        }

        let invalidGeometry = GeometryDocument(nodes: [
            GeometryNode(id: "bad", construction: .line(through: "missingA", and: "missingB"), symbol: "A")
        ])
        let invalid = WorkspaceDocument(blocks: [MathBlock(kind: .geometry,
            source: try WorkspaceGeometryBindings.encode(invalidGeometry))])
        XCTAssertThrowsError(try WorkspaceEvaluator.makeEngine(invalid))
        XCTAssertEqual(try EquationSystemDraft(equations: ["x=A.x"]).detectedUnknowns(in: invalid), ["A", "x"])
    }

    func testEmptyNumericColumnUsesTheExistingTableBindingRule() throws {
        let workspace = WorkspaceDocument(blocks: [table(rows: [])])
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(workspace).0.evaluateReal("sum(samples)"), 0)
        let draft = EquationSystemDraft(equations: ["x=sum(samples)"], initialValues: "1")
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["x"])
        try assertSolution(AutomationService().execute(draft.request(in: workspace)), "x", equals: 0)
    }

    func testBindingEditsWithTheSameRevisionDoNotReuseOldUnknowns() throws {
        let point = try geometry(), samples = table()
        var workspace = WorkspaceDocument(blocks: [point, samples])
        let original = workspace
        let draft = EquationSystemDraft(equations: ["x=A.x+sum(samples)"])
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["x"])
        workspace.blocks[0].enabled = false
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["A", "x"])
        workspace.blocks.removeLast()
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["A", "samples", "x"])
        XCTAssertEqual(try draft.detectedUnknowns(in: original), ["x"], "Another window's snapshot stays independent")

        workspace.blocks = [point, samples]
        workspace.blocks[1].table?.rows[0][0] = "text"
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["samples", "x"])
        workspace.blocks[0].source = try WorkspaceGeometryBindings.encode(GeometryDocument())
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["A", "samples", "x"])
        workspace.blocks[0] = point
        workspace.blocks[1] = samples
        XCTAssertEqual(workspace.revision, original.revision)
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["x"])
    }

    func testManualUnknownOrderIsPreservedWithGeometryAndTableParameters() throws {
        let workspace = WorkspaceDocument(blocks: [try geometry(), table()])
        let draft = EquationSystemDraft(equations: ["y+x=A.x", "y-x=sum(samples)"],
                                        automaticallyDetectUnknowns: false, unknowns: "y, x", initialValues: "0,0")
        let request = try draft.request(in: workspace)
        XCTAssertEqual(try request.arguments["unknowns"]?.decode([String].self), ["y", "x"])
        let result = try AutomationService().execute(request)
        XCTAssertEqual(try result["unknowns"].decode([String].self), ["y", "x"])
        try assertSolution(result, "y", equals: 4.5)
        try assertSolution(result, "x", equals: -1.5)
    }

    func testUnknownDetectionDoesNotExecuteUncomputableWorkspaceDeclarations() throws {
        let workspace = WorkspaceDocument(blocks: [MathBlock(source: "a=1/0"),
            try geometry(parameters: ["x": "missingCoordinate", "y": "1/0"]), table()])
        XCTAssertThrowsError(try WorkspaceEvaluator.makeEngine(workspace))
        let draft = EquationSystemDraft(equations: ["x+a=A.x+sum(samples)"])
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["x"],
                       "Syntax-only detection must not resolve geometry coordinates or evaluate scalar definitions")
    }

    func testScalarCallsDoNotFoldHiddenUnknownFunctionGlobals() throws {
        let workspace = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=x+t")], variables: ["x": 100])
        let draft = EquationSystemDraft(equations: ["x+sum([f(1)])=7"], automaticallyDetectUnknowns: false,
                                        unknowns: "x", initialValues: "0")
        let result = try AutomationService().execute(draft.request(in: workspace))
        try assertSolution(result, "x", equals: 3)
        XCTAssertEqual(result["status"], .string("candidate"))
        XCTAssertEqual(result["isComplete"], .bool(false), "A list that depends on an unknown uses the checked local solver")
    }

    func testClosedLexicalBindingIsEvaluatedInItsOriginalScope() throws {
        let workspace = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=x+t")], variables: ["x": 100])
        let draft = EquationSystemDraft(equations: ["x+sum([with(f(1),x,2)])=6"],
                                        automaticallyDetectUnknowns: false, unknowns: "x")
        let result = try AutomationService().execute(draft.request(in: workspace))
        try assertSolution(result, "x", equals: 3)
        XCTAssertEqual(result["status"], .string("unique"))
        XCTAssertEqual(result["isComplete"], .bool(true))
    }

    func testClosedCallOptimizationDoesNotEraseEagerHiddenDomains() throws {
        let workspace = WorkspaceDocument(blocks: [MathBlock(source: "ignore(t)=1"),
            MathBlock(source: "g(t)=ignore(1/x)")], variables: ["x": 2])
        let draft = EquationSystemDraft(equations: ["sum([g(0)])=1", "x+y=1"],
                                        automaticallyDetectUnknowns: false, unknowns: "x,y")
        // The line includes x=0, where the original eager argument is undefined.
        // The compiler must not claim this whole affine line from the document's
        // fixed x=2 value; this structured variable-dependent case needs an
        // explicitly requested local search and must retain that weaker claim.
        XCTAssertThrowsError(try AutomationService().execute(draft.request(in: workspace))) {
            XCTAssertTrue($0.localizedDescription.contains("Supply one initial value"))
        }
        var local = draft
        local.initialValues = "1,0"
        let result = try AutomationService().execute(local.request(in: workspace))
        XCTAssertEqual(result["status"], .string("candidate"))
        XCTAssertEqual(result["isComplete"], .bool(false))
        let engine = try WorkspaceEvaluator.makeEngine(workspace).0
        XCTAssertThrowsError(try engine.evaluateReal("sum([g(0)])", variables: ["x": 0]))
    }
}
