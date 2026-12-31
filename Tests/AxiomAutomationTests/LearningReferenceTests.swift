import Foundation
import XCTest
import AxiomMath
@testable import AxiomAutomation

final class LearningReferenceTests: XCTestCase {
    func testBilingualLookupAndExamplesAreCompleteAndSearchable() throws {
        let all = LearningReference.concepts
        XCTAssertGreaterThanOrEqual(all.count, 32)
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        for term in all {
            XCTAssertTrue(LearningReference.search(term.chinese).contains(term))
            XCTAssertTrue(LearningReference.search(term.english.uppercased()).contains(term))
            XCTAssertEqual(term.title(bilingual: false), term.chinese)
            XCTAssertEqual(term.title(bilingual: true), term.chinese + " / " + term.english)
            XCTAssertTrue(term.explanationChinese.contains { !$0.isASCII })
            XCTAssertFalse(term.explanationEnglish.isEmpty)
            XCTAssertFalse(term.example.isEmpty)
        }
        XCTAssertEqual(LearningReference.search(" ＲＡＮＫ ").map(\.id), ["rank"])
        XCTAssertTrue(LearningReference.search("1/0 + random()").isEmpty)
    }

    func testLookupDoesNotEvaluateTextAndHandlesUnknownFutureRules() throws {
        let service = AutomationService()
        let result = try service.execute(.init(operation: "learning.terms", arguments: [
            "query": .string("solve 1/0"), "rule": .string("future-rule")]))
        XCTAssertEqual(result["count"], .number(0))
        XCTAssertEqual(result["rule"]["known"], .bool(false))
        XCTAssertEqual(result["rule"]["title"], .string("future-rule"))
        XCTAssertThrowsError(try service.execute(.init(operation: "learning.terms", arguments: [
            "query": .string(String(repeating: "长", count: 1024))])))
        let descriptor = try XCTUnwrap(ToolRegistry.tools.first { $0.name == "learning.terms" })
        XCTAssertEqual(descriptor.annotations["readOnlyHint"], .bool(true))
    }

    func testLiveDerivationRulesHaveTitlesWithoutChangingTheMathematicalSteps() throws {
        let engine = MathEngine()
        var results: [DerivationStep] = []
        for expression in ["x^3+2*x", "sin(x^2)", "x/(x+1)", "builtin(cos,x)", "x^x"] {
            results += try engine.explainDerivative(expression).steps
        }
        for expression in ["(3*x+1)^3=0", "(x^2-2)^2=0", "x^4-5*x^2+6=0", "(x^2-1)/(x-1)=0"] {
            results += try engine.explainSolve(expression).steps
        }
        results += try engine.explainAlgebra("(x+1)^2", operation: "expand").steps
        let original = results
        for step in results {
            let title = LearningReference.ruleTitle(step.rule, bilingual: true)
            XCTAssertNotEqual(title, step.rule)
            XCTAssertTrue(title.contains(" / "), title)
            XCTAssertFalse(LearningReference.ruleTitle(step.rule, bilingual: false).contains(" / "))
            XCTAssertFalse(step.explanationChinese.isEmpty)
            XCTAssertFalse(step.explanationEnglish.isEmpty)
        }
        XCTAssertEqual(results, original)
        XCTAssertTrue(results.contains { $0.rule == "original-domain-and-interval-check" })
        XCTAssertTrue(results.contains { $0.rule == "native-exact-polynomial-factorization" })
    }
}
