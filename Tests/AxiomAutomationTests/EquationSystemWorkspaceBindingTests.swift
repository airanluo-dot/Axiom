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

    func testAutomaticUnknownsRespectGlobalsBoundAtTheFunctionCallSite() throws {
        let workspace = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=t+z")])
        var draft = EquationSystemDraft(equations: ["x+with(f(1),z,2)=6"])
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["x"])
        let request = try draft.request(in: workspace)
        XCTAssertEqual(try request.arguments["unknowns"]?.decode([String].self), ["x"])
        let result = try AutomationService().execute(request)
        XCTAssertEqual(result["status"], .string("unique"))
        XCTAssertEqual(result["isComplete"], .bool(true))
        XCTAssertEqual(result["solution"]["z"], .null, "A locally bound name must not become a spurious free direction")
        try assertSolution(result, "x", equals: 3)

        draft.initialValues = "0"
        let initialized = try draft.request(in: workspace)
        XCTAssertEqual(try initialized.arguments["initial"]?.decode([Double].self), [0])
        try assertSolution(AutomationService().execute(initialized), "x", equals: 3)
    }

    func testEveryFunctionCallRetainsItsOwnLocalOrExternalScope() throws {
        let workspace = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=t+z")])
        let cases: [([String], [String], Double)] = [
            (["x+with(f(1),z,2)+with(f(2),z,4)=12"], ["x"], 3),
            (["x+with(f(1),z,2)+f(2)=10", "z=1"], ["x", "z"], 4),
            (["x+f(2)+with(f(1),z,2)=10", "z=1"], ["x", "z"], 4)
        ]
        for (equations, unknowns, solution) in cases {
            let draft = EquationSystemDraft(equations: equations)
            XCTAssertEqual(try draft.detectedUnknowns(in: workspace), unknowns, equations.joined(separator: "; "))
            let result = try AutomationService().execute(draft.request(in: workspace))
            XCTAssertEqual(result["status"], .string("unique"))
            XCTAssertEqual(try result["unknowns"].decode([String].self), unknowns)
            try assertSolution(result, "x", equals: solution)
            if unknowns.contains("z") { try assertSolution(result, "z", equals: 1) }
        }
    }

    func testNestedFunctionsUseWithGlobalsWithoutCapturingCallerParameters() throws {
        let workspace = WorkspaceDocument(blocks: [MathBlock(source: "f(z)=g(z)"), MathBlock(source: "g(u)=u+z")])
        // f's parameter z is local to f. g sees the global z supplied by with,
        // while its argument captures f's parameter value (1).
        let bound = EquationSystemDraft(equations: ["x+with(f(1),z,2)=6"])
        XCTAssertEqual(try bound.detectedUnknowns(in: workspace), ["x"])
        let boundResult = try AutomationService().execute(bound.request(in: workspace))
        XCTAssertEqual(boundResult["status"], .string("unique"))
        try assertSolution(boundResult, "x", equals: 3)

        // Outside with, that same transitive global remains an unknown. An
        // ordinary caller parameter must not silently bind a callee's globals.
        let external = EquationSystemDraft(equations: ["x+f(1)=6", "z=2"])
        XCTAssertEqual(try external.detectedUnknowns(in: workspace), ["x", "z"])
        let externalResult = try AutomationService().execute(external.request(in: workspace))
        XCTAssertEqual(externalResult["status"], .string("unique"))
        try assertSolution(externalResult, "x", equals: 3)
        try assertSolution(externalResult, "z", equals: 2)
    }

    func testWithBindingRightHandSidesRemainSimultaneousAndManualOrderSurvives() throws {
        let workspace = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=t+z")])
        var draft = EquationSystemDraft(equations: ["x+with(f(1),z,q,q,2)=10", "q=4"])
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["q", "x"],
                       "The new local q=2 cannot capture q in the simultaneous z=q right-hand side")
        let noInitial = try draft.request(in: workspace)
        XCTAssertThrowsError(try AutomationService().execute(noInitial)) {
            XCTAssertTrue($0.localizedDescription.contains("Supply one initial value"))
        }
        draft.initialValues = "0, 0"
        let result = try AutomationService().execute(draft.request(in: workspace))
        XCTAssertEqual(result["status"], .string("candidate"))
        XCTAssertEqual(result["isComplete"], .bool(false), "Unknown-dependent with keeps the existing local-solver contract")
        try assertSolution(result, "x", equals: 5)
        try assertSolution(result, "q", equals: 4)

        draft.automaticallyDetectUnknowns = false
        draft.unknowns = "x, q"
        draft.initialValues = "0, 0"
        let manual = try draft.request(in: workspace)
        XCTAssertEqual(try manual.arguments["unknowns"]?.decode([String].self), ["x", "q"])
        let manualResult = try AutomationService().execute(manual)
        XCTAssertEqual(manualResult["status"], .string("candidate"))
        XCTAssertEqual(manualResult["isComplete"], .bool(false))
        try assertSolution(manualResult, "x", equals: 5)
        try assertSolution(manualResult, "q", equals: 4)
    }

    func testComprehensionAndSequenceLocalsDoNotBindFunctionGlobals() throws {
        let workspace = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=t+z")])
        let engine = try WorkspaceEvaluator.makeEngine(workspace).0
        for source in ["sum(for(f(1),z,[2,4]))", "sum(f(1),z,1,2)", "sum(sequence(f(1),z,1,2))"] {
            XCTAssertEqual(try engine.evaluateReal(source, variables: ["z": 2]), 6, source)
            let unbound = EquationSystemDraft(equations: ["x+\(source)=10"])
            XCTAssertEqual(try unbound.detectedUnknowns(in: workspace), ["x", "z"], source)

            var bound = EquationSystemDraft(equations: ["x+with(\(source),z,2)=10"])
            XCTAssertEqual(try bound.detectedUnknowns(in: workspace), ["x"], source)
            let noInitial = try bound.request(in: workspace)
            XCTAssertThrowsError(try AutomationService().execute(noInitial), source) {
                XCTAssertTrue($0.localizedDescription.contains("Supply one initial value"), source)
            }
            bound.initialValues = "0"
            let result = try AutomationService().execute(bound.request(in: workspace))
            XCTAssertEqual(result["status"], .string("candidate"), source)
            XCTAssertEqual(result["isComplete"], .bool(false), "Opaque indexed forms require checked local solving: \(source)")
            try assertSolution(result, "x", equals: 4)
        }
    }

    func testUnusedOrShadowedBadFunctionBodiesDoNotRunDuringDetection() throws {
        let workspace = WorkspaceDocument(blocks: [
            MathBlock(source: "f(t)=t+z"), MathBlock(source: "unfinished(t)=t+"),
            MathBlock(source: "if(t)=t+"), MathBlock(source: "member(t)=t+"),
            MathBlock(source: "spearman(t)=t+"), MathBlock(source: "a=1/0")
        ])
        XCTAssertThrowsError(try WorkspaceEvaluator.makeEngine(workspace))
        let draft = EquationSystemDraft(equations: [
            "x+with(f(1),z,2)+if(true,1,0)+point(1,2).x+spearman([1,2],[2,4])=10"
        ])
        XCTAssertEqual(try draft.detectedUnknowns(in: workspace), ["x"])
        XCTAssertEqual(try draft.request(in: workspace).arguments["unknowns"]?.decode([String].self), ["x"],
                       "Preparing a form request without initials must remain declaration-only")
    }

    func testPrimeFunctionPreparationUsesLongestPrefixAndSpecialDispatch() throws {
        let workspace = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=a*t"), MathBlock(source: "f'(t)=b*t"),
            MathBlock(source: "if(t)=z*t"), MathBlock(source: "member(t)=z*t")])
        let cases = [
            ("with(f''(1),b,2)", 2.0),
            ("with(if'(1),z,2)+if(true,1,0)", 3.0),
            ("with(member'(1),z,2)+point(1,2).x", 3.0)
        ]
        let engine = try WorkspaceEvaluator.makeEngine(workspace).0
        for (source, expected) in cases {
            XCTAssertEqual(try engine.evaluateReal(source), expected, accuracy: 1e-12, source)
            XCTAssertEqual(try EquationSystemDraft(equations: ["x+\(source)=4"]).detectedUnknowns(in: workspace), ["x"], source)
        }
        XCTAssertEqual(try EquationSystemDraft(equations: ["x+f''(1)=4"]).detectedUnknowns(in: workspace), ["b", "x"])
    }

    func testCancelledUnknownDetectionPreservesCancellation() async throws {
        let workspace = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=t+z")])
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try EquationSystemDraft(equations: ["x+with(f(1),z,2)=6"]).detectedUnknowns(in: workspace)
        }
        do { _ = try await task.value; XCTFail("Cancelled input analysis must stop") }
        catch is CancellationError { }
    }
}
