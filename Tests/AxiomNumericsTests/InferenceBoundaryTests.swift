import Foundation
import XCTest
@testable import AxiomNumerics

final class InferenceBoundaryTests: XCTestCase {
    func testCancellationAndTheExactDistanceFromANearlyEqualNull() throws {
        for data in [[1e200, 3, -1e200], [1e200, -1e200, 3], [-1e200, 3, 1e200]] {
            let test = try Statistics.zTest(data, populationMean: 0, populationStandardDeviation: 1)
            XCTAssertEqual(test.estimate, 1)
            XCTAssertEqual(test.statistic, sqrt(3.0))
            XCTAssertEqual(test.standardError, 0.5773502691896257)
        }
        // The displayed mean rounds to the null, but the original observations
        // have mean 10^16+2/3 and standard error 2/3.
        let near = try Statistics.tTest([1e16, 1e16, 1e16 + 2], populationMean: 1e16)
        XCTAssertEqual(near.estimate, 1e16)
        XCTAssertEqual(near.statistic, 1)
        let two = try Statistics.twoSampleZTest([1e16], [1], firstPopulationSD: 2,
                                                 secondPopulationSD: 2, nullDifference: 1e16)
        XCTAssertEqual(two.statistic, -sqrt(0.125))
    }

    func testWelchDegreesAndConfidenceRemainMeaningfulAfterChangingUnits() throws {
        let tiny = Double.leastNonzeroMagnitude
        let test = try Statistics.twoSampleTTest(firstCount: 2, firstMean: tiny, firstSampleSD: tiny,
                                                  secondCount: 2, secondMean: 0, secondSampleSD: tiny)
        XCTAssertEqual(test.standardError, tiny)
        XCTAssertEqual(test.statistic, 1)
        XCTAssertEqual(test.degreesOfFreedom, 2)
        XCTAssertEqual(test.pValue, 0.4226497308103742)
        XCTAssertEqual(test.confidenceInterval?.lower, -3 * tiny)
        XCTAssertEqual(test.confidenceInterval?.upper, 5 * tiny)
        let paired = try Statistics.pairedTTest([1e308, -1e308, 0], [-1e308, 1e308, 0], confidence: 0.1)
        XCTAssertEqual(paired.statistic, 0)
        XCTAssertEqual(paired.estimate, 0)
        XCTAssertEqual(try XCTUnwrap(paired.standardError) / 1e308, 2 / sqrt(3), accuracy: 3e-16)
    }

    func testTwoStudentTailsRoundOnlyAfterCombining() throws {
        let test = try Statistics.tTest(count: 3, mean: 0, sampleStandardDeviation: sqrt(3),
                                         populationMean: -4.6e161)
        XCTAssertEqual(test.rightPValue, 0)
        XCTAssertEqual(test.leftPValue, 1)
        XCTAssertEqual(test.pValue, Double.leastNonzeroMagnitude)
        let reversed = try Statistics.tTest(count: 3, mean: 0, sampleStandardDeviation: sqrt(3),
                                             populationMean: 4.6e161, alternative: .less)
        XCTAssertEqual(reversed.pValue, 0)
        XCTAssertEqual(reversed.leftPValue, 0)
        XCTAssertEqual(reversed.rightPValue, 1)
    }

    func testWilsonBoundariesAndTinyButNondegenerateBinomialNull() throws {
        let left = try Statistics.proportionInterval(successes: 0, trials: 5)
        let right = try Statistics.proportionInterval(successes: 5, trials: 5)
        XCTAssertEqual(left.lower, 0)
        XCTAssertEqual(right.upper, 1)
        XCTAssertEqual(left.upper + right.lower, 1, accuracy: 2e-16)
        XCTAssertThrowsError(try Statistics.proportionInterval(successes: 1, trials: 5, confidence: 1e-30))
        let result = try Statistics.proportionZTest(successes: 0, trials: 1_000_000, nullProportion: .leastNonzeroMagnitude)
        XCTAssertEqual(try XCTUnwrap(result.standardError), sqrt(Double.leastNonzeroMagnitude) / 1000)
        XCTAssertEqual(result.statistic, -sqrt(Double.leastNonzeroMagnitude) * 1000)
        XCTAssertNoThrow(try JSONEncoder().encode(result))
        XCTAssertThrowsError(try Statistics.proportionZTest(successes: 0, trials: 5, nullProportion: 0))
    }

    func testConstrainedBinomialFitIsSymmetricAtTheLastInteriorNull() throws {
        let d = Double(1).nextDown
        let a = try Statistics.twoProportionScoreTest(firstSuccesses: 4, firstTrials: 5, secondSuccesses: 1,
                                                       secondTrials: 2, nullDifference: d)
        let b = try Statistics.twoProportionScoreTest(firstSuccesses: 1, firstTrials: 2, secondSuccesses: 4,
                                                       secondTrials: 5, nullDifference: -d)
        XCTAssertEqual(a.statistic, -112294607.86982332)
        XCTAssertEqual(a.standardError, 6.2336029599165586e-9)
        XCTAssertEqual(a.statistic, -b.statistic)
        XCTAssertEqual(a.standardError, b.standardError)
        XCTAssertFalse(a.method.contains("probability boundary"))
        let endpoint = try Statistics.twoProportionScoreTest(firstSuccesses: 1, firstTrials: 1, secondSuccesses: 1,
                                                              secondTrials: 1, nullDifference: 1e-30)
        XCTAssertEqual(endpoint.standardError, 1e-15)
        XCTAssertTrue(endpoint.method.contains("probability boundary"))
    }

    func testPearsonStatisticsDoNotRequireFiniteTotalsOrSquaredResiduals() throws {
        let huge = try Statistics.chiSquareGoodnessOfFit(observed: [1e200,3e200], expected: [2e200,2e200])
        XCTAssertEqual(huge.statistic / 1e200, 1, accuracy: 2e-15)
        XCTAssertEqual(huge.pValue, 0)
        let tiny = try Statistics.chiSquareGoodnessOfFit(observed: [1e-300,3e-300], expected: [2e-300,2e-300])
        XCTAssertGreaterThan(tiny.statistic, 0)
        XCTAssertGreaterThan(try XCTUnwrap(tiny.leftPValue), 0)
        XCTAssertEqual(try Statistics.chiSquareGoodnessOfFit(observed: [1e308,1e308,1e308]).statistic, 0)
        XCTAssertEqual(try Statistics.chiSquareIndependence([[1e308,1e308],[1e308,1e308]]).statistic, 0)
        XCTAssertEqual(try Statistics.chiSquareIndependence([[1e-250,0],[0,1e250]]).statistic, 1e250)
        XCTAssertThrowsError(try Statistics.chiSquareGoodnessOfFit(observed: [0,0], expected: [1e-30,1e-30]))
        XCTAssertThrowsError(try Statistics.chiSquareGoodnessOfFit(observed: [1e-30,2e-30], expected: [1e-30,1e-30]))
        XCTAssertThrowsError(try Statistics.chiSquareGoodnessOfFit(observed: [1,1], estimatedParameters: .max))
        XCTAssertThrowsError(try Statistics.chiSquareIndependence([[0,0],[2,3]]))
    }
}
