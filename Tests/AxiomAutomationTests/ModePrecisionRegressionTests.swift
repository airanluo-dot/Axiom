import XCTest
import AxiomDocument
@testable import AxiomAutomation

final class ModePrecisionRegressionTests: XCTestCase {
    func testActualEvaluationRestoresFiftyDigitsAfterLearningRoundTrip() throws {
        let block = MathBlock(source: "pi")
        var document = WorkspaceDocument(mode: .professional, blocks: [block], settings: .init(precision: 50))
        let expected = "3.14159265358979323846264338327950288419716939937511"
        XCTAssertEqual(WorkspaceEvaluator.evaluate(document).results[block.id]?.text, expected)
        document.mode = .learning
        document.setEffectivePrecision(6)
        XCTAssertEqual(WorkspaceEvaluator.evaluate(document).results[block.id]?.text, "3.14159")
        let request = AutomationRequest(operation: "evaluate", arguments: [
            "expression": .string("pi"), "document": try .from(document)
        ])
        XCTAssertEqual(try AutomationService().execute(request)["text"].stringValue, "3.14159")
        document = try DocumentCodec.decode(DocumentCodec.encode(document))
        document.mode = .professional
        XCTAssertEqual(document.settings.precision, 50)
        XCTAssertEqual(WorkspaceEvaluator.evaluate(document).results[block.id]?.text, expected)
    }

    func testLearningDisplayPreferenceDoesNotRoundExactFractions() {
        let block = MathBlock(source: "1/3+1/5")
        let document = WorkspaceDocument(blocks: [block], settings: .init(precision: 50, learningPrecision: 2))
        XCTAssertEqual(WorkspaceEvaluator.evaluate(document).results[block.id]?.text, "8/15")
    }
}
