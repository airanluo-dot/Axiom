import XCTest
import AxiomNumerics
@testable import AxiomAutomation

final class StatisticalSummaryInputTests: XCTestCase {
    private let service = AutomationService()
    private func run(_ arguments: [String: JSONValue]) throws -> HypothesisTestResult {
        try service.execute(.init(operation: "statistics", arguments: arguments)).decode(HypothesisTestResult.self)
    }
    func testSummaryTMatchesOriginalObservationsWithoutSynthesizingSamples() throws {
        let raw = try run(["op": .string("ttest"), "data": .from([1,2,3,4,5]), "null": .number(2), "confidence": .number(0.9), "alternative": .string("less")])
        let summary = try run(["op": .string("ttest"), "summary": .object(["count": .number(5), "mean": .number(3), "sd": .number(sqrt(2.5))]), "null": .number(2), "confidence": .number(0.9), "alternative": .string("less")])
        XCTAssertEqual(summary.statistic, raw.statistic, accuracy: 1e-13)
        XCTAssertEqual(summary.pValue, raw.pValue, accuracy: 1e-13)
        let summaryInterval = try XCTUnwrap(summary.confidenceInterval)
        let rawInterval = try XCTUnwrap(raw.confidenceInterval)
        XCTAssertEqual(summaryInterval.lower, rawInterval.lower, accuracy: 1e-13)
        XCTAssertEqual(summary.degreesOfFreedom, 4)
    }
    func testMixedInputsAndKnownSigmaRetainTheirStatisticalMeaning() throws {
        let result = try run(["op": .string("twoSampleT"), "x": .from([1,2,4,5]), "summaryY": .object(["count": .number(5), "mean": .number(6.2), "sd": .number(sqrt(6.7))]), "null": .number(1)])
        let expected = try Statistics.twoSampleTTest([1,2,4,5], [3,4,7,8,9], nullDifference: 1)
        XCTAssertEqual(result.statistic, expected.statistic, accuracy: 1e-13)
        XCTAssertEqual(result.pValue, expected.pValue, accuracy: 1e-13)
        let z = try run(["op": .string("ztest"), "summary": .object(["count": .number(4), "mean": .number(1), "sd": .number(2)])])
        XCTAssertEqual(z.statistic, 1, accuracy: 1e-14)
        XCTAssertEqual(z.pValue, 0.31731050786291415, accuracy: 1e-13)
        XCTAssertNil(z.degreesOfFreedom)
    }
    func testAmbiguousOrInsufficientSummariesFailExplicitly() throws {
        let summary: JSONValue = .object(["count": .number(5), "mean": .number(3), "sd": .number(1)])
        XCTAssertThrowsError(try run(["op": .string("ttest"), "data": .from([1,2,3]), "summary": summary]))
        XCTAssertThrowsError(try run(["op": .string("ztest"), "sigma": .number(2), "summary": summary]))
        XCTAssertThrowsError(try run(["op": .string("pairedT"), "summaryX": summary, "summaryY": summary]))
        XCTAssertThrowsError(try run(["op": .string("ttest"), "summary": .object(["count": .number(2.5), "mean": .number(1), "sd": .number(1)])]))
        XCTAssertThrowsError(try run(["op": .string("twoSampleT"), "summary": summary, "x": .from([1,2,3]), "y": .from([2,4,5])]))
    }
}
