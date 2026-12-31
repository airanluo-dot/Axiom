import XCTest
import AxiomMath
@testable import AxiomNumerics

final class DiscreteMeasureTests: XCTestCase {
    func testFiniteWeightsNormalizeWhenTheirSumExceedsBinary64() throws {
        let distribution = Distribution.discrete(values: [0, 1],
            weights: [Double.greatestFiniteMagnitude, Double.greatestFiniteMagnitude])
        try distribution.validate()
        XCTAssertEqual(try distribution.pdf(0), 0.5)
        XCTAssertEqual(try distribution.cdf(0), 0.5)
        XCTAssertEqual(try distribution.survival(0), 0.5)
        XCTAssertEqual(try distribution.probability(from: 1, through: 1), 0.5)
        XCTAssertEqual(try distribution.quantile(0.75), 1)
    }

    func testCumulativeWeightsRetainEveryPositiveAtomAtQuantileBoundaries() throws {
        let middle = Distribution.discrete(values: [-9, 0, 1, 2, 9],
            weights: [0, 0x1p53, 1, 0x1p53, 0])
        XCTAssertEqual(try middle.quantile(0), 0)
        XCTAssertEqual(try middle.quantile(0.5), 1)
        XCTAssertEqual(try middle.quantile(1), 2)
        let last = Distribution.discrete(values: [0, 1], weights: [0x1p53, 1])
        XCTAssertEqual(try last.quantile(1), 1)
    }

    func testProbabilitiesRoundOnlyAfterTheFullWeightSum() throws {
        let distribution = Distribution.discrete(values: [0, 1, 2],
            weights: [0x1p53, 1, 1])
        XCTAssertEqual(try distribution.pdf(0), 0x1.ffffffffffffep-1)
        XCTAssertEqual(try distribution.cdf(0), 0x1.ffffffffffffep-1)
        XCTAssertEqual(try distribution.survival(0), 0x1.ffffffffffffep-53)
        XCTAssertEqual(try distribution.probability(from: 1, through: 2), 0x1.ffffffffffffep-53)
        let tiny = Distribution.discrete(values: [0, 1],
            weights: [.leastNonzeroMagnitude, .leastNonzeroMagnitude])
        XCTAssertEqual(try tiny.pdf(0), 0.5)
    }

    func testRepeatedPointsAndClosedIntervalsRetainTheirCombinedMass() throws {
        let distribution = Distribution.discrete(values: [5, 2, 2], weights: [4, 1, 3])
        XCTAssertEqual(try distribution.pdf(2), 0.5)
        XCTAssertEqual(try distribution.cdf(2), 0.5)
        XCTAssertEqual(try distribution.survival(2), 0.5)
        XCTAssertEqual(try distribution.probability(from: 2, through: 2), 0.5)
        XCTAssertEqual(try distribution.quantile(0.5), 2)
        XCTAssertEqual(try distribution.quantile(Double(0.5).nextUp), 5)
        XCTAssertEqual(try distribution.probability(from: 3, through: 4), 0)
    }

    func testExactProbabilitiesDoNotCrossAJumpDuringProjection() throws {
        let distribution = Distribution.discrete(values: [0, 1], weights: [1, 2])
        let boundary = try Rational(1, 3)
        let above = try boundary + Rational(decimal: "1e-30")
        XCTAssertEqual(try distribution.quantile(exactDiscreteProbability: boundary), 0)
        XCTAssertEqual(try distribution.quantile(exactDiscreteProbability: above), 1)
        XCTAssertThrowsError(try distribution.quantile(exactDiscreteProbability: -1))
        XCTAssertThrowsError(try distribution.quantile(exactDiscreteProbability: 2))
    }

    func testExistingRoundedPDFAndFiniteSupportBoundaryRulesAreUnchanged() throws {
        let distribution = Distribution.discrete(values: [0.25, 1.5], weights: [1, 3])
        XCTAssertEqual(try distribution.pdf(1.5), 0.75)
        XCTAssertEqual(try distribution.pdfRounded(1.5), 0)
        XCTAssertEqual(try distribution.pdf(.infinity), 0)
        XCTAssertEqual(try distribution.cdf(-.infinity), 0)
        XCTAssertEqual(try distribution.cdf(.infinity), 1)
        XCTAssertEqual(try distribution.probability(from: -.infinity, through: .infinity), 1)
        XCTAssertEqual(try distribution.probability(from: .infinity, through: .infinity), 0)
        XCTAssertThrowsError(try distribution.pdf(.nan))
        XCTAssertThrowsError(try distribution.cdf(.nan))
        XCTAssertThrowsError(try distribution.quantile(.nan))
        XCTAssertThrowsError(try distribution.probability(from: 2, through: 1))
    }

    func testInvalidDataAndZeroWeightsRemainExplicit() throws {
        for distribution in [
            Distribution.discrete(values: [], weights: []),
            .discrete(values: [0, 1], weights: [1]),
            .discrete(values: [0, 1], weights: [0, 0]),
            .discrete(values: [0, 1], weights: [1, -1]),
            .discrete(values: [0, .infinity], weights: [1, 0]),
            .discrete(values: [0, 1], weights: [1, .infinity])
        ] {
            XCTAssertThrowsError(try distribution.validate())
        }
        let distribution = Distribution.discrete(values: [5, 9], weights: [0, 1])
        XCTAssertEqual(try distribution.sample(count: 16, seed: 0), Array(repeating: 9, count: 16))
        XCTAssertEqual(try distribution.sample(count: 0, seed: 0), [])
        XCTAssertThrowsError(try distribution.sample(count: -1, seed: 0))
    }

    func testTheExistingSeedStreamAndScaleInvariantSamplingArePreserved() throws {
        // Fixed SplitMix64 seed-zero words begin e220a8397b1dcdaf,
        // 6e789e6aa1b965f4, 06c45d188009454f, f88bb8a8724c81ec.
        // Map the existing open midpoint uniforms through the exact 1:3 mass.
        let expected: [Double] = [1, 1, 0, 1, 0, 1, 0, 1, 0, 1, 1, 1, 1, 1, 1, 1]
        let ordinary = Distribution.discrete(values: [0, 1], weights: [1, 3])
        let scaled = Distribution.discrete(values: [0, 1], weights: [0x1p1022, 0x1.8p1023])
        XCTAssertEqual(try ordinary.sample(count: expected.count, seed: 0), expected)
        XCTAssertEqual(try scaled.sample(count: expected.count, seed: 0), expected)
        let zeroEnds = Distribution.discrete(values: [-9, 0, 1, 9], weights: [0, 1, 3, 0])
        XCTAssertEqual(try zeroEnds.sample(count: expected.count, seed: 0), expected)
    }

    func testSignedZeroSupportEntriesKeepTheirStableOrder() throws {
        let distribution = Distribution.discrete(values: [0.0, -0.0], weights: [1, 1])
        XCTAssertEqual(try distribution.quantile(0).bitPattern, 0.0.bitPattern)
        XCTAssertEqual(try distribution.quantile(1).bitPattern, (-0.0).bitPattern)
        XCTAssertEqual(try distribution.pdf(0), 1)
    }

    func testWeightedMomentsKeepFiniteDeviationWhenVarianceCannotFit() throws {
        let ordinary = try Distribution.discrete(values: [0, 1], weights: [1, 3]).summary()
        XCTAssertEqual(try XCTUnwrap(ordinary.mean), 0.75)
        XCTAssertEqual(try XCTUnwrap(ordinary.variance), 0.1875)
        XCTAssertEqual(try XCTUnwrap(ordinary.standardDeviation), 0.4330127018922193)
        let extreme = try Distribution.discrete(values: [-1e308, 1e308], weights: [1e308, 1e308]).summary()
        XCTAssertEqual(try XCTUnwrap(extreme.mean), 0)
        XCTAssertNil(extreme.variance)
        XCTAssertEqual(try XCTUnwrap(extreme.standardDeviation), 1e308)
        XCTAssertFalse(extreme.notes.isEmpty)
    }

    func testCancellationReachesTheExactMeasure() async throws {
        let distribution = Distribution.discrete(values: [0, 1], weights: [1, 3])
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try distribution.quantile(exactDiscreteProbability: Rational(1))
        }
        do { try await task.value; XCTFail("Cancelled discrete work completed") }
        catch is CancellationError {}
    }
}
