import XCTest
import AxiomMath
import AxiomNumerics
import AxiomDocument
@testable import AxiomAutomation

final class DiscreteDistributionBridgeTests: XCTestCase {
    private func engine() -> MathEngine {
        var engine = MathEngine(randomSeed: 0)
        NumericalFunctionBridge.install(into: &engine)
        return engine
    }

    func testExpressionNormalizationAndExactJumpSelectionUseTheSharedMeasure() throws {
        let e = engine()
        XCTAssertEqual(try e.evaluateReal("discretedist([0,1],[1e308,1e308]).cdf(0)"), 0.5)
        XCTAssertEqual(try e.evaluateReal("discretedist([0,1,2],[2^53,1,2^53]).inversecdf(1/2)"), 1)
        XCTAssertEqual(try e.evaluateReal("discretedist([0,1],[2^53,1]).inversecdf(1)"), 1)
        XCTAssertEqual(try e.evaluateReal("discretedist([0,1],[1,2]).inversecdf(1/3+1/10^30)"), 1)
    }

    func testQueryBroadcastingDoesNotSplitTheDistributionDataLists() throws {
        let e = engine()
        let probabilities = try e.evaluate("discretedist([0,1],[1,3]).cdf([-1,0,1])").requireList()
        XCTAssertEqual(try probabilities.map { try $0.requireReal() }, [0, 0.25, 1])
        let quantiles = try e.evaluate("discretedist([0,1],[1,3]).inversecdf([0,1/4,1/2,1])").requireList()
        XCTAssertEqual(try quantiles.map { try $0.requireReal() }, [0, 0, 1, 1])
        XCTAssertEqual(try e.evaluateReal("with(discretedist(L,[1,2,1]).cdf(2),L,[1,2,3])"), 0.75)
    }

    func testStructuredRandomOperationKeepsTheActualSeedAndPositiveSupport() throws {
        let expected: [Double] = [1, 1, 0, 1, 0, 1, 0, 1, 0, 1, 1, 1, 1, 1, 1, 1]
        let reply = try AutomationService().execute(.init(operation: "distribution", arguments: [
            "name": .string("discretedist"), "op": .string("sample"), "count": .number(16),
            "values": .array([.number(-9), .number(0), .number(1), .number(9)]),
            "weights": .array([.number(0), .number(0x1p1022), .number(0x1.8p1023), .number(0)]),
            "randomSeed": .string("0")
        ]))
        XCTAssertEqual(try reply.decode([Double].self), expected)
    }

    func testDocumentListsAndSampleSeedsSurviveSavingAndReopening() throws {
        var document = WorkspaceDocument(blocks: [
            MathBlock(source: "D=discretedist([0,1],[1e308,1e308])"),
            MathBlock(source: "D.random(16)"),
            MathBlock(source: "D.cdf(0)")
        ])
        document.settings.randomSeed = "42"
        let reopened = try DocumentCodec.decode(DocumentCodec.encode(document))
        XCTAssertEqual(reopened.blocks.map(\.source), document.blocks.map(\.source))
        let before = WorkspaceEvaluator.evaluate(document), after = WorkspaceEvaluator.evaluate(reopened)
        let sampleID = document.blocks[1].id, probabilityID = document.blocks[2].id
        XCTAssertNil(before.results[sampleID]?.error)
        XCTAssertNil(after.results[sampleID]?.error)
        let samples = try XCTUnwrap(before.results[sampleID]?.value)
        XCTAssertEqual(after.results[sampleID]?.value, samples)
        XCTAssertEqual(try samples.requireList().count, 16)
        XCTAssertEqual(try XCTUnwrap(after.results[probabilityID]?.value).requireReal(), 0.5)
        let response = try AutomationService().execute(.init(operation: "evaluate", arguments: [
            "expression": .string("D.random(16)"), "document": .from(reopened)
        ]))
        XCTAssertEqual(try response["value"].decode(MathValue.self), samples)
    }

    func testPDFPMFAndDomainConventionsRemainExplicit() throws {
        let e = engine()
        XCTAssertEqual(try e.evaluateReal("discretedist([.25,1.5],[1,3]).pmf(1.5)"), 0.75)
        XCTAssertEqual(try e.evaluateReal("discretedist([.25,1.5],[1,3]).pdf(1.5)"), 0)
        XCTAssertThrowsError(try e.evaluate("discretedist([0,1]).cdf(2,1)"))
        XCTAssertThrowsError(try e.evaluate("discretedist([0,1]).inversecdf(1+1/10^30)"))
        XCTAssertEqual(try e.evaluate("discretedist([7]).random(0)"), .list([]))
    }
}
