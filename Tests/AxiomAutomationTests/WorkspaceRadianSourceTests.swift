import Foundation
import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

/// These use the existing document/action APIs; a raw real with the same bits
/// as a projected turn is a separate control, not evidence for pi provenance.
final class WorkspaceRadianSourceTests: XCTestCase {
    func testDefinitionsAndAliasesRetainSourcesForFunctionsAndComponents() throws {
        let document = WorkspaceDocument(blocks: [
            MathBlock(source: "a=pi/2"),
            MathBlock(source: "b=a"),
            MathBlock(source: "f(t)=tan(t)")
        ])
        for reopened in [document, try roundTrip(document)] {
            let engine = try WorkspaceEvaluator.makeEngine(reopened).0
            for expression in ["tan(a)", "f(b)", "with(f(u),u,a)"] {
                XCTAssertThrowsError(try engine.evaluate(expression), expression) {
                    XCTAssertEqual(($0 as? MathError)?.code, "domain_error")
                }
                let plan = try engine.componentPlan(expression, independentVariables: []).makeSession()
                XCTAssertThrowsError(try plan.evaluate(path: .init()), expression) {
                    XCTAssertEqual(($0 as? MathError)?.code, "domain_error")
                }
            }
        }
    }

    func testPreviousAnswerKeepsItsExecutedSource() throws {
        for first in ["pi/2", "a=pi/2", "if(true,pi/2,1/0)"] {
            let input = MathBlock(source: first), consumer = MathBlock(source: "tan(ans)")
            let result = WorkspaceEvaluator.evaluate(WorkspaceDocument(blocks: [input, consumer]))
            XCTAssertNil(result.results[input.id]?.error, first)
            XCTAssertNotNil(result.results[consumer.id]?.error, first)
            XCTAssertNil(result.results[consumer.id]?.value, first)
        }
        let raw = MathBlock(source: "real(complex(pi/2,0))"), consumer = MathBlock(source: "tan(ans)")
        let control = WorkspaceEvaluator.evaluate(WorkspaceDocument(blocks: [raw, consumer]))
        XCTAssertNil(control.results[consumer.id]?.error)
        let actual = try XCTUnwrap(control.results[consumer.id]?.value)
        let expected = Foundation.tan(Double.pi / 2)
        XCTAssertEqual(try actual.requireReal(), expected, accuracy: 2 * expected.ulp)
    }

    func testNamedActionParametersPreserveSourcesWithoutChangingRawInputs() throws {
        let document = WorkspaceDocument(blocks: [
            MathBlock(kind: .action, source: "Apply(t)=a->tan(t)")
        ], variables: ["raw": Double.pi / 2])
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("Apply(pi/2)", in: document)) {
            XCTAssertEqual(($0 as? MathError)?.code, "domain_error")
        }
        let result = try WorkspaceEvaluator.performAction("Apply(raw)", in: document)
        let expected = Foundation.tan(Double.pi / 2)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(result).0.evaluateReal("a"),
                       expected, accuracy: 2 * expected.ulp)
        XCTAssertNil(document.actionState)
    }

    func testActionSourceSurvivesRoundTripAndLaterPiShadowing() throws {
        let assigned = try WorkspaceEvaluator.performAction("a->pi/2", in: WorkspaceDocument())
        let reopened = try roundTrip(assigned)
        var changed = reopened
        changed.blocks.append(MathBlock(source: "pi=0"))
        _ = try changed.validated()
        for document in [assigned, reopened, changed] {
            let engine = try WorkspaceEvaluator.makeEngine(document).0
            XCTAssertEqual(try engine.evaluateReal("a"), Double.pi / 2)
            XCTAssertThrowsError(try engine.evaluate("tan(a)")) {
                XCTAssertEqual(($0 as? MathError)?.code, "domain_error")
            }
        }
        let source = WorkspaceEvaluator.sourceDefinitions(reopened)["a"]
        XCTAssertNotNil(source)
        XCTAssertTrue(source?.contains("builtin(pi)") == true)
    }

    func testIndexedAssignmentRetainsUnchangedLeafSources() throws {
        let original = WorkspaceDocument(blocks: [MathBlock(source: "L=[pi,pi/2]")])
        let changed = try WorkspaceEvaluator.performAction("L[2]->1", in: original)
        let reopened = try roundTrip(changed)
        let engine = try WorkspaceEvaluator.makeEngine(reopened).0
        XCTAssertEqual(try engine.evaluate("sin(L[1])"), .real(0))
        XCTAssertEqual(try engine.evaluate("L[2]"), .integer(1))
        let plan = try engine.componentPlan("sin(L)", independentVariables: []).makeSession()
        XCTAssertEqual(try plan.evaluate(path: .init(indices: [1])), .real(0))
        XCTAssertEqual(try plan.evaluate(path: .init(indices: [2])).requireReal(), Foundation.sin(1.0),
                       accuracy: 2 * Foundation.sin(1.0).ulp)
    }

    func testActionRoundTripPreservesProjectedValueAndMathematicalSource() throws {
        let expression = "(pi+10000000000000000)-10000000000000000"
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate(expression), .real(4))
        XCTAssertEqual(try engine.evaluate("sin(" + expression + ")"), .real(0))
        let result = try WorkspaceEvaluator.performAction("a->" + expression, in: WorkspaceDocument())
        let reopened = try roundTrip(result)
        let after = try WorkspaceEvaluator.makeEngine(reopened).0
        XCTAssertEqual(try after.evaluate("a"), .real(4))
        XCTAssertEqual(try after.evaluate("sin(a)"), .real(0))
    }

    func testRawBindingReplacementClearsSourceEvenWhenTheBitsAreIdentical() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=pi")])
        let original = try WorkspaceEvaluator.makeEngine(document).0
        let expected = Foundation.sin(Double.pi)
        for mode in 0..<3 {
            var engine = original
            if mode == 0 { engine.setVariable(name: "a", value: .real(.pi)) }
            if mode == 1 { engine.constants["a"] = .real(.pi) }
            let overrides: [String: MathValue] = mode == 2 ? ["a": .real(.pi)] : [:]
            XCTAssertEqual(try engine.evaluate("sin(a)", bindings: overrides).requireReal(),
                           expected, accuracy: 2 * expected.ulp)
            let plan = try engine.componentPlan("sin(a)", independentVariables: []).makeSession()
            XCTAssertEqual(try plan.evaluate(path: .init(), bindings: overrides).requireReal(),
                           expected, accuracy: 2 * expected.ulp)
        }
    }

    func testDegreeModeAndUserOverridesStillOwnTheirDispatch() throws {
        let degrees = WorkspaceDocument(blocks: [MathBlock(source: "a=pi")],
                                        settings: .init(angleMode: "degrees"))
        let engine = try WorkspaceEvaluator.makeEngine(degrees).0
        XCTAssertEqual(try engine.evaluate("sin(a)"),
                       try MathEngine(angleMode: .degrees).evaluate("sin(pi)"))
        let custom = WorkspaceDocument(blocks: [
            MathBlock(source: "a=pi/2"),
            MathBlock(source: "tan(t)=7")
        ])
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(custom).0.evaluate("tan(a)"), .integer(7))
    }

    private func roundTrip(_ document: WorkspaceDocument) throws -> WorkspaceDocument {
        try JSONDecoder().decode(WorkspaceDocument.self, from: JSONEncoder().encode(document)).validated()
    }
}
