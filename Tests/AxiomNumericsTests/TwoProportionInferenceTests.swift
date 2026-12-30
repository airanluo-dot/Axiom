import XCTest
@testable import AxiomNumerics

final class TwoProportionInferenceTests: XCTestCase {
    func testConstrainedScoreMatchesIndependentHighPrecisionReferences() throws {
        // Concave binomial likelihood independently maximized by SciPy bounded
        // minimization, then refined with mpmath at 70 decimal places. The
        // reference p values use arbitrary-precision erfc, not this library.
        let fixtures: [(Int, Int, Int, Int, Double, Double, Double)] = [
            (45, 80, 50, 100, 0.1, -0.5040099028835537643, 0.6142544180642627878),
            (5, 20, 19, 30, -0.1, -1.979463749872984897, 0.04776381711481094068),
            (60, 100, 35, 100, 0, 3.539961627023943463, 0.0004001852145546764007),
            (0, 20, 4, 25, 0.1, -2.524848709919534663, 0.01157481070443332512)
        ]
        for (x1, n1, x2, n2, difference, score, pValue) in fixtures {
            let result = try Statistics.twoProportionScoreTest(firstSuccesses: x1, firstTrials: n1, secondSuccesses: x2, secondTrials: n2, nullDifference: difference)
            XCTAssertEqual(result.statistic, score, accuracy: 2e-12)
            XCTAssertEqual(result.pValue / pValue, 1, accuracy: 2e-11)
            XCTAssertEqual(result.nullValue, difference)
        }
    }

    func testReversingGroupsReversesTailAndConfidenceIntervalIgnoresNull() throws {
        let first = try Statistics.twoProportionScoreTest(firstSuccesses: 45, firstTrials: 80, secondSuccesses: 50, secondTrials: 100, nullDifference: 0.1, alternative: .less)
        let reversed = try Statistics.twoProportionScoreTest(firstSuccesses: 50, firstTrials: 100, secondSuccesses: 45, secondTrials: 80, nullDifference: -0.1, alternative: .greater)
        XCTAssertEqual(first.statistic, -reversed.statistic, accuracy: 1e-13)
        XCTAssertEqual(first.pValue, reversed.pValue, accuracy: 1e-13)
        let zero = try Statistics.twoProportionZTest(firstSuccesses: 45, firstTrials: 80, secondSuccesses: 50, secondTrials: 100)
        let interval = try XCTUnwrap(first.confidenceInterval), zeroInterval = try XCTUnwrap(zero.confidenceInterval)
        XCTAssertEqual(interval.lower, zeroInterval.lower)
        XCTAssertEqual(interval.upper, zeroInterval.upper)
        XCTAssertTrue(interval.method.contains("Newcombe"))
        XCTAssertGreaterThanOrEqual(interval.lower, -1)
        XCTAssertLessThanOrEqual(interval.upper, 1)
    }

    func testDegenerateNullAndInvalidCountsDoNotProduceNaN() throws {
        XCTAssertThrowsError(try Statistics.twoProportionScoreTest(firstSuccesses: 0, firstTrials: 10, secondSuccesses: 0, secondTrials: 20))
        XCTAssertThrowsError(try Statistics.twoProportionScoreTest(firstSuccesses: 11, firstTrials: 10, secondSuccesses: 1, secondTrials: 20))
        XCTAssertThrowsError(try Statistics.twoProportionScoreTest(firstSuccesses: 5, firstTrials: 10, secondSuccesses: 1, secondTrials: 20, nullDifference: 1))
        let boundary = try Statistics.twoProportionScoreTest(firstSuccesses: 0, firstTrials: 10, secondSuccesses: 0, secondTrials: 20, nullDifference: 0.1)
        XCTAssertTrue(boundary.statistic.isFinite)
        XCTAssertTrue(boundary.method.contains("boundary"))
        XCTAssertGreaterThan(try XCTUnwrap(boundary.confidenceInterval).upper, 0)
        XCTAssertLessThan(try XCTUnwrap(boundary.confidenceInterval).lower, 0)
    }
}
