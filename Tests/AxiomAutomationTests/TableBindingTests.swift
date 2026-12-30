import XCTest
import AxiomDocument
import AxiomMath
@testable import AxiomAutomation

final class TableBindingTests: XCTestCase {
    func testTwoCSVTablesDiagnoseBothNamesInsteadOfUsingLastTable() throws {
        let firstData = try DelimitedText.decode("x,y\n1,2\n3,4\n")
        let secondData = try DelimitedText.decode("x,y\n10,20\n30,40\n")
        let first = MathBlock(kind: .table, title: "First CSV", table: firstData)
        let second = MathBlock(kind: .table, title: "Second CSV", table: secondData)
        let dependent = MathBlock(source: "sum(x)+sum(y)")
        let unrelated = MathBlock(source: "2+2")
        let document = WorkspaceDocument(blocks: [first, second, dependent, unrelated])
        let evaluation = WorkspaceEvaluator.evaluate(document)
        XCTAssertEqual(evaluation.diagnostics.count, 2)
        for table in [first, second] {
            let error = try XCTUnwrap(evaluation.results[table.id]?.error)
            XCTAssertTrue(error.contains("'x'"))
            XCTAssertTrue(error.contains("'y'"))
            XCTAssertTrue(error.contains("Rename"))
        }
        XCTAssertNotNil(evaluation.results[dependent.id]?.error)
        XCTAssertNil(evaluation.results[dependent.id]?.value)
        XCTAssertEqual(evaluation.results[unrelated.id]?.value?.realValue, 4)
        XCTAssertThrowsError(try WorkspaceEvaluator.makeEngine(document))

        let reversed = WorkspaceDocument(blocks: [second, first, dependent])
        let reverseEvaluation = WorkspaceEvaluator.evaluate(reversed)
        XCTAssertEqual(reverseEvaluation.diagnostics.count, 2)
        XCTAssertNil(reverseEvaluation.results[dependent.id]?.value)

        let response = try AutomationService().execute(.init(operation: "document.evaluate", arguments: ["document": .from(document)]))
        XCTAssertEqual(response["diagnostics"].arrayValue?.count, 2)
        XCTAssertNotNil(response["results"][first.id.uuidString]["error"].stringValue)
        XCTAssertNotNil(response["results"][second.id.uuidString]["error"].stringValue)
        XCTAssertThrowsError(try AutomationService().execute(.init(operation: "evaluate", arguments: ["document": .from(document), "expression": .string("sum(x)")])))
    }

    func testSingleTableUnicodeAliasesRequireRenameBeforeBinding() throws {
        let table = MathBlock(kind: .table, table: TableData(columns: ["θ", "theta"], rows: [["1", "100"], ["2", "200"]]))
        let expression = MathBlock(source: "sum(theta)")
        var document = WorkspaceDocument(blocks: [table, expression])
        let ambiguous = WorkspaceEvaluator.evaluate(document)
        XCTAssertEqual(ambiguous.diagnostics.count, 1)
        XCTAssertTrue(try XCTUnwrap(ambiguous.results[table.id]?.error).contains("'theta'"))
        XCTAssertNil(ambiguous.results[expression.id]?.value)

        document.blocks[0].table?.columns[1] = "phi"
        let renamed = WorkspaceEvaluator.evaluate(document)
        XCTAssertTrue(renamed.diagnostics.isEmpty)
        XCTAssertNil(renamed.results[table.id]?.error)
        XCTAssertEqual(renamed.results[expression.id]?.value?.realValue, 3)
        let engine = try WorkspaceEvaluator.makeEngine(document).0
        XCTAssertEqual(try engine.evaluateReal("sum(θ)+sum(phi)"), 303)
    }

    func testColumnsCannotShadowExplicitScalarOrFunctionDefinitions() throws {
        let table = MathBlock(kind: .table, table: TableData(columns: ["a", "f"], rows: [["20", "100"], ["30", "200"]]))
        let scalar = MathBlock(source: "a=5")
        let function = MathBlock(source: "f(t)=2*t")
        let expression = MathBlock(source: "a+f(3)")
        let document = WorkspaceDocument(blocks: [table, scalar, function, expression], variables: ["a": 5])
        let evaluation = WorkspaceEvaluator.evaluate(document)
        XCTAssertEqual(evaluation.diagnostics.count, 2)
        let error = try XCTUnwrap(evaluation.results[table.id]?.error)
        XCTAssertTrue(error.contains("'a'"))
        XCTAssertTrue(error.contains("'f'"))
        XCTAssertNil(evaluation.results[scalar.id]?.error)
        XCTAssertNil(evaluation.results[function.id]?.error)
        XCTAssertEqual(evaluation.results[expression.id]?.value?.realValue, 11)
        XCTAssertEqual(evaluation.variables["a"], 5)
        XCTAssertThrowsError(try WorkspaceEvaluator.makeEngine(document))
    }

    func testVariableAndSliderConflictsKeepExistingScalarSynchronization() throws {
        let table = MathBlock(kind: .table, table: TableData(columns: ["θ", "b"], rows: [["100", "200"]]))
        let definition = MathBlock(source: "θ=8")
        let slider = MathBlock(kind: .slider, slider: SliderConfiguration(variable: "b", value: 4))
        let expression = MathBlock(source: "theta+b")
        let document = WorkspaceDocument(blocks: [table, definition, slider, expression], variables: ["theta": 8])
        let conflicted = WorkspaceEvaluator.evaluate(document)
        XCTAssertEqual(conflicted.diagnostics.count, 2)
        XCTAssertNotNil(conflicted.results[table.id]?.error)
        XCTAssertEqual(conflicted.results[expression.id]?.value?.realValue, 12)

        var renamed = document
        renamed.blocks[0].table?.columns = ["theta_samples", "b_samples"]
        XCTAssertTrue(WorkspaceEvaluator.evaluate(renamed).diagnostics.isEmpty)
        let changed = try WorkspaceEvaluator.performAction("θ -> theta+1; b -> b+1", in: renamed)
        let evaluation = WorkspaceEvaluator.evaluate(changed)
        XCTAssertTrue(evaluation.diagnostics.isEmpty)
        XCTAssertEqual(changed.variables["theta"], 9)
        XCTAssertEqual(changed.variables["b"], 5)
        XCTAssertEqual(changed.blocks[2].slider?.value, 5)
        XCTAssertEqual(evaluation.results[definition.id]?.value?.realValue, 9)
        XCTAssertEqual(evaluation.results[expression.id]?.value?.realValue, 14)
    }

    func testTextAndDisabledColumnsDoNotConflictWithNumericBindings() throws {
        let text = MathBlock(kind: .table, table: TableData(columns: ["theta", "label"], rows: [["first", "alpha"], ["second", "beta"]]))
        let numeric = MathBlock(kind: .table, table: TableData(columns: ["θ", "samples"], rows: [["1", "2"], ["3", "4"]]))
        let disabled = MathBlock(kind: .table, enabled: false, table: TableData(columns: ["theta", "samples"], rows: [["100", "200"]]))
        let definition = MathBlock(source: "label=7")
        let expression = MathBlock(source: "sum(theta)+sum(samples)+label")
        let document = WorkspaceDocument(blocks: [text, numeric, disabled, definition, expression])
        let evaluation = WorkspaceEvaluator.evaluate(document)
        XCTAssertTrue(evaluation.diagnostics.isEmpty)
        XCTAssertEqual(evaluation.results[expression.id]?.value?.realValue, 17)
        XCTAssertNil(evaluation.results[text.id]?.error)
        XCTAssertNil(evaluation.results[disabled.id])
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(document).0.evaluateReal("sum(θ)"), 4)
    }
}
