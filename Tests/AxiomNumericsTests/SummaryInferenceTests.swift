import Foundation
import XCTest
@testable import AxiomNumerics

final class SummaryInferenceTests: XCTestCase {
    private func equivalent(_ first: HypothesisTestResult, _ second: HypothesisTestResult,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(first.statistic, second.statistic, accuracy: 1e-11, file: file, line: line)
        XCTAssertEqual(first.pValue, second.pValue, accuracy: 1e-11, file: file, line: line)
        XCTAssertEqual(first.alternative, second.alternative, file: file, line: line)
        XCTAssertEqual(first.method, second.method, file: file, line: line)
        if first.degreesOfFreedom != nil || second.degreesOfFreedom != nil {
            XCTAssertEqual(try XCTUnwrap(first.degreesOfFreedom), try XCTUnwrap(second.degreesOfFreedom), accuracy: 1e-11, file: file, line: line)
        }
        XCTAssertEqual(try XCTUnwrap(first.standardError), try XCTUnwrap(second.standardError), accuracy: 1e-11, file: file, line: line)
        XCTAssertEqual(try XCTUnwrap(first.estimate), try XCTUnwrap(second.estimate), accuracy: 1e-11, file: file, line: line)
        XCTAssertEqual(first.nullValue, second.nullValue, file: file, line: line)
        let firstCI = try XCTUnwrap(first.confidenceInterval), secondCI = try XCTUnwrap(second.confidenceInterval)
        XCTAssertEqual(firstCI.lower, secondCI.lower, accuracy: 1e-10, file: file, line: line)
        XCTAssertEqual(firstCI.upper, secondCI.upper, accuracy: 1e-10, file: file, line: line)
        XCTAssertEqual(firstCI.method, secondCI.method, file: file, line: line)
        XCTAssertTrue(firstCI.method.contains("two-sided"), file: file, line: line)
    }

    func testRawSamplesAndSummariesAgreeForAllAlternativesAndVarianceModes() throws {
        let first = [1.0, 2, 4, 8], second = [3.0, 5, 6, 9, 10]
        let a = try Statistics.summary(first), b = try Statistics.summary(second)
        let firstSD = try XCTUnwrap(a.sampleStandardDeviation), secondSD = try XCTUnwrap(b.sampleStandardDeviation)
        for alternative in [TestAlternative.twoSided, .less, .greater] {
            try equivalent(Statistics.zTest(first, populationMean: 2, populationStandardDeviation: 3, alternative: alternative),
                           Statistics.zTest(count: a.count, mean: a.mean, populationMean: 2, populationStandardDeviation: 3, alternative: alternative))
            try equivalent(Statistics.tTest(first, populationMean: 2, alternative: alternative),
                           Statistics.tTest(count: a.count, mean: a.mean, sampleStandardDeviation: firstSD, populationMean: 2, alternative: alternative))
            try equivalent(Statistics.twoSampleZTest(first, second, firstPopulationSD: 2, secondPopulationSD: 3, nullDifference: 0.5, alternative: alternative),
                           Statistics.twoSampleZTest(firstCount: a.count, firstMean: a.mean, firstPopulationSD: 2, secondCount: b.count, secondMean: b.mean, secondPopulationSD: 3, nullDifference: 0.5, alternative: alternative))
            for pooled in [false, true] {
                try equivalent(Statistics.twoSampleTTest(first, second, nullDifference: 1, equalVariances: pooled, alternative: alternative),
                               Statistics.twoSampleTTest(firstCount: a.count, firstMean: a.mean, firstSampleSD: firstSD, secondCount: b.count, secondMean: b.mean, secondSampleSD: secondSD, nullDifference: 1, equalVariances: pooled, alternative: alternative))
            }
        }
    }

    func testPooledAndWelchResultsMatchIndependentPublishedAndSciPyFixtures() throws {
        // NIST AUTO83 two-sample example, using its published rounded summaries.
        // Independent SciPy ttest_ind_from_stats gives -12.620585000444759 and
        // 5.273218316047391e-30 for these exact summary inputs.
        let pooled = try Statistics.twoSampleTTest(firstCount: 249, firstMean: 20.14458, firstSampleSD: 6.41470,
                                                   secondCount: 79, secondMean: 30.48101, secondSampleSD: 6.10771, equalVariances: true)
        XCTAssertEqual(pooled.statistic, -12.620585000444759, accuracy: 2e-12)
        XCTAssertEqual(pooled.degreesOfFreedom, 326)
        XCTAssertEqual(pooled.pValue / 5.273218316047391e-30, 1, accuracy: 2e-10)
        let welch = try Statistics.twoSampleTTest(firstCount: 4, firstMean: 14, firstSampleSD: 2,
                                                  secondCount: 6, secondMean: 10, secondSampleSD: 5, nullDifference: 1)
        XCTAssertEqual(try XCTUnwrap(welch.standardError), sqrt(31.0 / 6), accuracy: 1e-14)
        XCTAssertEqual(try XCTUnwrap(welch.degreesOfFreedom), 961.0 / 137, accuracy: 1e-12)
        XCTAssertEqual(welch.statistic, 1.3198240351921797, accuracy: 2e-14)
        XCTAssertEqual(welch.pValue, 0.22833407558440477, accuracy: 2e-12)
        let interval = try XCTUnwrap(welch.confidenceInterval)
        XCTAssertEqual((interval.lower + interval.upper) / 2, 4, accuracy: 1e-12, "A nonzero null difference does not shift the estimated difference's CI")
    }

    func testStandardErrorsAndWelchDegreesAreInvariantToExtremeUnitChanges() throws {
        let reference = try Statistics.twoSampleTTest(firstCount: 4, firstMean: 14, firstSampleSD: 2,
                                                       secondCount: 6, secondMean: 10, secondSampleSD: 5, nullDifference: 1)
        for scale in [1e-200, 1e200] {
            let result = try Statistics.twoSampleTTest(firstCount: 4, firstMean: 14 * scale, firstSampleSD: 2 * scale,
                                                        secondCount: 6, secondMean: 10 * scale, secondSampleSD: 5 * scale, nullDifference: scale)
            XCTAssertEqual(result.statistic, reference.statistic, accuracy: 2e-14)
            XCTAssertEqual(result.pValue, reference.pValue, accuracy: 2e-12)
            XCTAssertEqual(try XCTUnwrap(result.degreesOfFreedom), try XCTUnwrap(reference.degreesOfFreedom), accuracy: 1e-12)
            XCTAssertEqual(try XCTUnwrap(result.standardError) / scale, try XCTUnwrap(reference.standardError), accuracy: 2e-14)
        }
        for sigma in [1e-300, 1e308] {
            let result = try Statistics.twoSampleZTest(firstCount: 4, firstMean: 0, firstPopulationSD: sigma,
                                                       secondCount: 4, secondMean: 0, secondPopulationSD: sigma)
            XCTAssertEqual(try XCTUnwrap(result.standardError) / sigma, 1 / sqrt(2), accuracy: 3e-16)
            XCTAssertEqual(result.statistic, 0)
            XCTAssertEqual(result.pValue, 1)
            XCTAssertNoThrow(try JSONEncoder().encode(result))
        }
    }

    func testRawInferenceDoesNotRequireRepresentableSumOrVariance() throws {
        let large = [1e200, 2e200, 3e200]
        let result = try Statistics.tTest(large, populationMean: 2e200)
        let summarized = try Statistics.tTest(count: 3, mean: 2e200, sampleStandardDeviation: 1e200, populationMean: 2e200)
        XCTAssertEqual(result.statistic, 0, accuracy: 1e-14)
        XCTAssertEqual(result.pValue, summarized.pValue, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(result.standardError) / 1e200, 1 / sqrt(3), accuracy: 2e-15)
        let repeated = try Statistics.zTest([1e308, 1e308], populationMean: 1e308, populationStandardDeviation: 1e307)
        XCTAssertEqual(repeated.estimate, 1e308)
        XCTAssertEqual(repeated.statistic, 0)
        let opposite = try Statistics.inferenceMoments([-1e308, 1e308], standardDeviation: true)
        XCTAssertEqual(opposite.mean, 0)
        XCTAssertEqual(try XCTUnwrap(opposite.standardDeviation) / 1e308, sqrt(2), accuracy: 4e-16)
    }

    func testSmallTailProbabilitiesAvoidSubtractionFromOne() throws {
        let normal = try Statistics.zTest(count: 1, mean: 0, populationMean: -10, populationStandardDeviation: 1, alternative: .greater)
        XCTAssertGreaterThan(normal.pValue, 0)
        XCTAssertEqual(normal.pValue / 7.61985302416047e-24, 1, accuracy: 2e-14)
        let normalTwoSided = try Statistics.zTest(count: 1, mean: 0, populationMean: -10, populationStandardDeviation: 1)
        XCTAssertEqual(normalTwoSided.pValue, 2 * normal.pValue, accuracy: 1e-36)
        // df=1 is Cauchy: the upper tail is atan(1/t)/pi, even for enormous t.
        let student = try Statistics.tTest(count: 2, mean: 1, sampleStandardDeviation: sqrt(2), populationMean: -1e100, alternative: .greater)
        XCTAssertGreaterThan(student.pValue, 0)
        XCTAssertEqual(student.pValue * 1e100, 1 / Double.pi, accuracy: 2e-15)
    }

    func testZeroVarianceAndUnrepresentableOutputBoundariesAreExplicit() throws {
        XCTAssertThrowsError(try Statistics.tTest(count: 1, mean: 0, sampleStandardDeviation: 1, populationMean: 0))
        XCTAssertThrowsError(try Statistics.tTest(count: 2, mean: 0, sampleStandardDeviation: 0, populationMean: 0))
        XCTAssertThrowsError(try Statistics.twoSampleTTest(firstCount: 2, firstMean: 0, firstSampleSD: 0, secondCount: 2, secondMean: 0, secondSampleSD: 0))
        let oneConstant = try Statistics.twoSampleTTest(firstCount: 4, firstMean: 1, firstSampleSD: 0, secondCount: 6, secondMean: 0, secondSampleSD: 2)
        XCTAssertEqual(try XCTUnwrap(oneConstant.degreesOfFreedom), 5, accuracy: 1e-13)
        XCTAssertEqual(try XCTUnwrap(oneConstant.standardError), 2 / sqrt(6), accuracy: 1e-15)
        XCTAssertThrowsError(try Statistics.zTest(count: 0, mean: 0, populationMean: 0, populationStandardDeviation: 1))
        XCTAssertThrowsError(try Statistics.zTest(count: 2, mean: .nan, populationMean: 0, populationStandardDeviation: 1))
        XCTAssertThrowsError(try Statistics.zTest(count: 2, mean: 0, populationMean: 0, populationStandardDeviation: -1))
        XCTAssertThrowsError(try Statistics.zTest(count: 4, mean: 1, populationMean: 1, populationStandardDeviation: 1e-200))
        XCTAssertThrowsError(try Statistics.zTest(count: 2, mean: 0, populationMean: 0, populationStandardDeviation: 1, confidence: 1e-30))
        XCTAssertThrowsError(try Statistics.twoSampleZTest(firstCount: 2, firstMean: 1e308, firstPopulationSD: 1, secondCount: 2, secondMean: -1e308, secondPopulationSD: 1))
        // A one-sample statistic can remain finite even when mean - null overflows.
        let scaled = try Statistics.zTest(count: 1, mean: 1e308, populationMean: -1e308, populationStandardDeviation: 1e308, confidence: 0.1)
        XCTAssertEqual(scaled.statistic, 2)
        XCTAssertEqual(scaled.pValue, 0.0455002638963584, accuracy: 2e-15)
        let largeCounts = try Statistics.twoSampleZTest(firstCount: Int.max, firstMean: 0, firstPopulationSD: 1,
                                                         secondCount: Int.max, secondMean: 0, secondPopulationSD: 1)
        XCTAssertEqual(largeCounts.pValue, 1)
        XCTAssertGreaterThan(try XCTUnwrap(largeCounts.standardError), 0)
    }
}
