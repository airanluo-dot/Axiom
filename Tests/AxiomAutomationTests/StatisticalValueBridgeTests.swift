import XCTest
import AxiomMath
import AxiomNumerics
import AxiomDocument
@testable import AxiomAutomation

final class StatisticalValueBridgeTests: XCTestCase {
    private func engine(seed: UInt64 = 0) -> MathEngine {
        var engine = MathEngine(randomSeed: seed)
        NumericalFunctionBridge.install(into: &engine)
        return engine
    }

    func testDistributionMembersPreserveDiscreteEndpointAndMassSemantics() throws {
        let e = engine()
        XCTAssertEqual(try e.evaluateReal("normaldist().cdf(0)"), 0.5, accuracy: 1e-15)
        XCTAssertEqual(try e.evaluateReal("binomialdist(10,.5).cdf(5,5)"), 252.0 / 1024, accuracy: 1e-12)
        XCTAssertEqual(try e.evaluateReal("binomialdist(10,.5).pdf(5.2)"), 252.0 / 1024, accuracy: 1e-12)
        XCTAssertEqual(try e.evaluateReal("binomialdist(10,.5).pmf(5.2)"), 0)
        XCTAssertEqual(try e.evaluateReal("discretedist([.25,1.5],[1,3]).pmf(1.5)"), 0.75)
        XCTAssertEqual(try e.evaluateReal("discretedist([.25,1.5],[1,3]).pdf(1.5)"), 0)
        XCTAssertEqual(try e.evaluateReal("normaldist(3,2).var"), 4, accuracy: 1e-14)
        XCTAssertThrowsError(try e.evaluate("tdist(1).mean"))
        XCTAssertThrowsError(try e.evaluate("normaldist().cdf(2,1)"))
        let values = try e.evaluate("normaldist().cdf([-1,0,1])").requireList()
        XCTAssertEqual(values.count, 3)
        XCTAssertEqual(try values[1].requireReal(), 0.5)
    }

    func testInferenceNullAndConfidenceRecomputeWithSummaryEquivalence() throws {
        let e = engine()
        XCTAssertEqual(try e.evaluateReal("ztest([1,2,3],.5).null(2).score"), 0, accuracy: 1e-14)
        XCTAssertEqual(try e.evaluateReal("ztest([1,2,3],.5).null(2).p"), 1, accuracy: 1e-14)
        let raw = try e.evaluate("ttest([1,2,3,4,5]).null(2)")
        let summary = try e.evaluate("ttest(5,3,sqrt(2.5)).null(2)")
        let a = try XCTUnwrap(raw.inferenceTestValue), b = try XCTUnwrap(summary.inferenceTestValue)
        XCTAssertEqual(a.statistic, b.statistic, accuracy: 1e-13)
        XCTAssertEqual(a.pValue, b.pValue, accuracy: 1e-13)
        XCTAssertEqual(a.degreesOfFreedom, 4)
        let narrow = try XCTUnwrap(e.evaluate("ttest([1,2,3,4,5]).conf(.9)").confidenceIntervalValue)
        let wide = try XCTUnwrap(e.evaluate("ttest([1,2,3,4,5]).conf(.99)").confidenceIntervalValue)
        XCTAssertGreaterThan(narrow.lower, wide.lower)
        XCTAssertLessThan(narrow.upper, wide.upper)
        XCTAssertEqual(try e.evaluateReal("ttest([1,2,3,4,5]).conf(.9).lower"), narrow.lower)
        XCTAssertThrowsError(try e.evaluate("ttest([1,1,1]).score"))
    }

    func testTwoSampleAndCategoricalTestsUseSharedNumericalResults() throws {
        let e = engine()
        let actual = try XCTUnwrap(e.evaluate("ttest([1,2,4,5],[3,4,7,8,9]).null(1)").inferenceTestValue)
        let reference = try Statistics.twoSampleTTest([1,2,4,5], [3,4,7,8,9], nullDifference: 1)
        XCTAssertEqual(actual.statistic, reference.statistic, accuracy: 1e-13)
        XCTAssertEqual(actual.pValue, reference.pValue, accuracy: 1e-13)
        XCTAssertEqual(try XCTUnwrap(actual.leftPValue) + XCTUnwrap(actual.rightPValue), 1, accuracy: 1e-13)
        let categorical = try XCTUnwrap(e.evaluate("chisqtest([15,5,10,10],[15,15,15,15])").inferenceTestValue)
        let expected = try Statistics.chiSquareIndependence([[15,15],[5,15],[10,15],[10,15]])
        XCTAssertEqual(categorical.statistic, expected.statistic, accuracy: 1e-13)
        XCTAssertEqual(categorical.pValue, expected.pValue, accuracy: 1e-13)
        XCTAssertEqual(try e.evaluateReal("chisqgof([30,20,25,25]).score"), 2, accuracy: 1e-13)
        XCTAssertEqual(try e.evaluateReal("zproptest(45,80,50,100).null(.1).score"), -0.5040099028835537643, accuracy: 2e-12)
        XCTAssertThrowsError(try e.evaluate("chisqtest([1,2],[1,2,3])"))
    }

    func testPersistedSeedAndProfessionalTypedValuesAgreeWithAgentEvaluation() throws {
        var document = WorkspaceDocument(blocks: [MathBlock(kind: .expression, source: "D=normaldist(3,2)"), MathBlock(kind: .expression, source: "D.random(5)")])
        document.mode = .professional; document.settings.precision = 50
        document.settings.randomSeed = "18446744073709551615"
        document = try DocumentCodec.decode(DocumentCodec.encode(document))
        let first = WorkspaceEvaluator.evaluate(document), again = WorkspaceEvaluator.evaluate(document)
        let id = document.blocks[1].id
        XCTAssertNil(first.results[id]?.error)
        let expected = try XCTUnwrap(first.results[id]?.value)
        XCTAssertEqual(expected, again.results[id]?.value)
        let agent = try AutomationService().execute(.init(operation: "evaluate", arguments: ["expression": .string("D.random(5)"), "digits": .number(50), "document": .from(document)]))
        XCTAssertEqual(try agent["value"].decode(MathValue.self), expected)
        let sampleArguments: [String: JSONValue] = ["name": .string("normal"), "op": .string("sample"), "count": .number(5), "document": try .from(document)]
        let fromDocument = try AutomationService().execute(.init(operation: "distribution", arguments: sampleArguments))
        var explicit = sampleArguments
        explicit.removeValue(forKey: "document"); explicit["randomSeed"] = .string("18446744073709551615")
        XCTAssertEqual(fromDocument, try AutomationService().execute(.init(operation: "distribution", arguments: explicit)))
        explicit["seed"] = .number(0)
        XCTAssertThrowsError(try AutomationService().execute(.init(operation: "distribution", arguments: explicit)))
        document.settings.randomSeed = "1"
        XCTAssertNotEqual(WorkspaceEvaluator.evaluate(document).results[id]?.value, expected)
        document.settings.randomSeed = "18446744073709551616"
        XCTAssertThrowsError(try document.validated())
    }
}
