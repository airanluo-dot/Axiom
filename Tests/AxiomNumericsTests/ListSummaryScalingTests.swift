import Foundation
import XCTest
import AxiomMath
@testable import AxiomNumerics

final class ListSummaryScalingTests: XCTestCase {
    func testVarianceRangeDoesNotDiscardRepresentableStandardDeviations() throws {
        // Independent references: Decimal.from_float inputs, 1400 digits;
        // two-point population SD=|b-a|/2, sample SD=|b-a|/sqrt(2).
        for (data, expected, sampleSD) in [([1e-200, 3e-200], 1e-200, 1.414213562373095e-200),
                                          ([1e200, 3e200], 1e200, 1.414213562373095e200)] {
            let summary = try Statistics.summary(data)
            XCTAssertNil(summary.populationVariance)
            XCTAssertNil(summary.sampleVariance)
            XCTAssertEqual(summary.populationStandardDeviation, expected)
            XCTAssertEqual(summary.sampleStandardDeviation, sampleSD)
            XCTAssertEqual(summary.mean, 2 * expected)
            XCTAssertEqual(summary.median, summary.mean)
            XCTAssertEqual(summary.notes.filter { $0.contains("variance") }.count, 2)
            XCTAssertFalse(summary.notes.contains { $0.contains("standard deviation") })
            let encoded = try JSONEncoder().encode(summary)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            XCTAssertNil(json["populationVariance"])
            XCTAssertNil(json["sampleVariance"])
            XCTAssertEqual(json["populationStandardDeviation"] as? Double, expected)
            let decoded = try JSONDecoder().decode(StatisticalSummary.self, from: encoded)
            XCTAssertEqual(decoded.sampleStandardDeviation, sampleSD)
            XCTAssertEqual(decoded.notes, summary.notes)
        }
    }

    func testSubnormalAndLargestScaleRetainIndependentDeviationRange() throws {
        let tiny = Double.leastNonzeroMagnitude
        let small = try Statistics.summary([tiny, 3 * tiny])
        XCTAssertEqual(small.populationStandardDeviation, tiny)
        XCTAssertEqual(small.sampleStandardDeviation, tiny)
        XCTAssertNil(small.populationVariance)
        XCTAssertNil(small.sampleVariance)
        let large = Double.greatestFiniteMagnitude
        let opposite = try Statistics.summary([-large, large])
        XCTAssertEqual(opposite.populationStandardDeviation, large)
        XCTAssertNil(opposite.sampleStandardDeviation)
        XCTAssertEqual(opposite.mean, 0)
        XCTAssertEqual(opposite.median, 0)
        XCTAssertNil(opposite.populationVariance)
        XCTAssertTrue(opposite.notes.contains { $0.contains("sample standard deviation") && $0.contains("exceeds") })
    }

    func testTrueZeroAndInsufficientSampleRemainDifferentFromRangeLoss() throws {
        let constant = try Statistics.summary([1e-200, 1e-200])
        XCTAssertEqual(constant.populationVariance, 0)
        XCTAssertEqual(constant.sampleVariance, 0)
        XCTAssertEqual(constant.populationStandardDeviation, 0)
        XCTAssertEqual(constant.sampleStandardDeviation, 0)
        XCTAssertTrue(constant.notes.isEmpty)
        let single = try Statistics.summary([1e-200])
        XCTAssertEqual(single.populationVariance, 0)
        XCTAssertEqual(single.populationStandardDeviation, 0)
        XCTAssertNil(single.sampleVariance)
        XCTAssertNil(single.sampleStandardDeviation)
        XCTAssertTrue(single.notes.contains { $0.contains("two observations") })
        XCTAssertFalse(single.notes.contains { $0.contains("binary64") })
    }

    func testQuantilesUseOneExactInterpolationAndMatchExpressionInputs() throws {
        let engine = MathEngine(), data = [-1e308, 1e308]
        let bindings: [String: MathValue] = ["xs": .list(data.map(MathValue.real))]
        for (p, expected) in [(0.0, -1e308), (0.25, -5e307), (0.5, 0), (0.75, 5e307), (1.0, 1e308)] {
            XCTAssertEqual(try Statistics.quantile(data, probability: p), expected)
            XCTAssertEqual(try engine.evaluate("quantile(xs,p)", bindings: bindings.merging(["p": .real(p)]) { _, new in new }).requireReal(), expected)
        }
        XCTAssertEqual(try Statistics.quantile([1e308, 1e308], probability: 0.5), 1e308)
        XCTAssertEqual(try Statistics.quantile([0, 10, 20, 30], probability: 0.25), 7.5)
        XCTAssertThrowsError(try Statistics.quantile([0, Double.leastNonzeroMagnitude], probability: 0.5))
        XCTAssertThrowsError(try Statistics.quantile([1, 2], probability: .nan))
    }

    func testLegacyVarianceOnlySummaryDecodesWithItsPreviousDeviation() throws {
        let data = Data(#"{"count":3,"sum":6,"mean":2,"minimum":1,"maximum":3,"median":2,"firstQuartile":1.5,"thirdQuartile":2.5,"populationVariance":0.6666666666666666,"sampleVariance":1}"#.utf8)
        let old = try JSONDecoder().decode(StatisticalSummary.self, from: data)
        XCTAssertEqual(old.populationStandardDeviation, sqrt(2.0 / 3))
        XCTAssertEqual(old.sampleStandardDeviation, 1)
        XCTAssertTrue(old.notes.isEmpty)
    }
}
