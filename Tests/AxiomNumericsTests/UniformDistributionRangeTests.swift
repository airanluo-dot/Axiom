import Foundation
import XCTest
import AxiomMath
@testable import AxiomNumerics

final class UniformDistributionRangeTests: XCTestCase {
    func testFiniteWideEndpointsDoNotRequireARepresentableIntermediateWidth() throws {
        let extent = 1e308
        let distribution = Distribution.uniform(minimum: -extent, maximum: extent)
        XCTAssertNoThrow(try distribution.validate())
        XCTAssertEqual(try distribution.cdf(0), 0.5)
        XCTAssertEqual(try distribution.survival(0), 0.5)
        XCTAssertEqual(try distribution.probability(from: 0, through: extent), 0.5)
        XCTAssertEqual(try distribution.probability(from: -extent, through: extent), 1)
        XCTAssertEqual(try distribution.probability(from: 0, through: .leastNonzeroMagnitude), 0)
        XCTAssertEqual(try distribution.quantile(0), -extent)
        XCTAssertEqual(try distribution.quantile(0.25), -extent / 2)
        XCTAssertEqual(try distribution.quantile(0.5), 0)
        XCTAssertEqual(try distribution.quantile(0.75), extent / 2)
        XCTAssertEqual(try distribution.quantile(1), extent)
    }

    func testRoundedWidthIsNotTheFinalProbabilityOrDensity() throws {
        let lower = -0x1p-53
        let distribution = Distribution.uniform(minimum: lower, maximum: 1)
        // Exact width is 1 + 2^-53; independently rounding it to 1 changes
        // all three results even at ordinary coordinates.
        XCTAssertEqual(try distribution.pdf(0), 1.0.nextDown)
        XCTAssertEqual(try distribution.cdf(0), 0x1.fffffffffffffp-54)
        XCTAssertEqual(try distribution.survival(0), 1.0.nextDown)
        XCTAssertEqual(try distribution.probability(from: 0, through: 1), 1.0.nextDown)
    }

    func testSubnormalAffineQuantilesRoundOnlyTheCompleteCoordinate() throws {
        let tiny = Double.leastNonzeroMagnitude
        let distribution = Distribution.uniform(minimum: -tiny, maximum: tiny)
        XCTAssertEqual(try distribution.cdf(0), 0.5)
        XCTAssertEqual(try distribution.survival(0), 0.5)
        XCTAssertEqual(try distribution.quantile(0.25).bitPattern, (-Double.zero).bitPattern)
        XCTAssertEqual(try distribution.quantile(0.5).bitPattern, Double.zero.bitPattern)
        XCTAssertEqual(try distribution.quantile(0.75).bitPattern, Double.zero.bitPattern)
        XCTAssertEqual(try Distribution.uniform(minimum: -2 * tiny, maximum: tiny)
            .quantile(0.5).bitPattern, (-Double.zero).bitPattern)
        XCTAssertEqual(try Distribution.uniform(minimum: -1, maximum: -0.0)
            .quantile(1).bitPattern, (-Double.zero).bitPattern)
        // Retain the existing IEEE endpoint convention for this input.
        XCTAssertEqual(try Distribution.uniform(minimum: -0.0, maximum: 1)
            .quantile(0).bitPattern, Double.zero.bitPattern)
    }

    func testDensityRejectsOnlyAnUnrepresentableFinalDensity() throws {
        let wide = Distribution.uniform(minimum: -1e308, maximum: 1e308)
        XCTAssertEqual(try wide.pdf(0), 5e-309)
        XCTAssertEqual(try wide.pdf(.greatestFiniteMagnitude), 0)
        XCTAssertEqual(try wide.pdf(.infinity), 0)
        let tiny = Distribution.uniform(minimum: -.leastNonzeroMagnitude, maximum: .leastNonzeroMagnitude)
        XCTAssertThrowsError(try tiny.pdf(0))
        XCTAssertEqual(try tiny.pdf(1), 0)
    }

    func testMomentFieldsKeepFiniteDeviationWhenVarianceCannotBeStored() throws {
        let wide = try Distribution.uniform(minimum: -1e308, maximum: 1e308).summary()
        XCTAssertEqual(wide.mean, 0)
        XCTAssertEqual(wide.median, 0)
        XCTAssertNil(wide.variance)
        let deviation = try XCTUnwrap(wide.standardDeviation)
        XCTAssertGreaterThan(deviation, 5e307)
        XCTAssertLessThan(deviation, 1e308)
        XCTAssertTrue(wide.notes.contains { $0.contains("variance") && $0.contains("binary64") })
        XCTAssertFalse(wide.notes.contains { $0.contains("standard deviation") })
        let tiny = Double.leastNonzeroMagnitude
        let narrow = try Distribution.uniform(minimum: -tiny, maximum: tiny).summary()
        XCTAssertEqual(narrow.mean, 0)
        XCTAssertEqual(narrow.median, 0)
        XCTAssertNil(narrow.variance)
        // Existing optional summaries classify the original magnitude before
        // projection. tiny/sqrt(3) is below the permitted nonzero range.
        XCTAssertNil(narrow.standardDeviation)
        XCTAssertTrue(narrow.notes.contains { $0.contains("variance") })
        XCTAssertTrue(narrow.notes.contains { $0.contains("standard deviation") && $0.contains("below") })
    }

    func testOriginalEndpointNonfiniteAndInvalidParameterContractsRemain() throws {
        let distribution = Distribution.uniform(minimum: -3, maximum: 5)
        XCTAssertEqual(try distribution.cdf(-.infinity), 0)
        XCTAssertEqual(try distribution.cdf(.infinity), 1)
        XCTAssertEqual(try distribution.survival(-.infinity), 1)
        XCTAssertEqual(try distribution.survival(.infinity), 0)
        XCTAssertEqual(try distribution.probability(from: -.infinity, through: .infinity), 1)
        XCTAssertEqual(try distribution.probability(from: -.infinity, through: -.infinity), 0)
        XCTAssertEqual(try distribution.probability(from: .infinity, through: .infinity), 0)
        XCTAssertEqual(try distribution.probability(from: 1, through: 1), 0)
        XCTAssertEqual(try distribution.pdf(-3), 0.125)
        XCTAssertEqual(try distribution.pdf(5), 0.125)
        XCTAssertThrowsError(try distribution.pdf(.nan))
        XCTAssertThrowsError(try distribution.cdf(.nan))
        XCTAssertThrowsError(try distribution.survival(.nan))
        XCTAssertThrowsError(try distribution.probability(from: .nan, through: 1))
        XCTAssertThrowsError(try distribution.probability(from: 2, through: 1))
        XCTAssertThrowsError(try distribution.quantile(.nan))
        XCTAssertThrowsError(try distribution.quantile(-0.25))
        XCTAssertThrowsError(try distribution.quantile(1.25))
        for invalid in [Distribution.uniform(minimum: 1, maximum: 1),
                        .uniform(minimum: 2, maximum: 1),
                        .uniform(minimum: -.infinity, maximum: 1),
                        .uniform(minimum: 0, maximum: .infinity)] {
            XCTAssertThrowsError(try invalid.validate())
            XCTAssertThrowsError(try invalid.sample(count: 0, seed: 42))
        }
    }

    func testSamplingKeepsTheOriginalOpenGridAndFiniteSupport() throws {
        var generator = SimulationRandom(seed: 42)
        let expected = (0..<16).map { _ in generator.uniform() }
        XCTAssertEqual(try Distribution.uniform(minimum: 0, maximum: 1).sample(count: 16, seed: 42), expected)
        let distribution = Distribution.uniform(minimum: -1e308, maximum: 1e308)
        let values = try distribution.sample(count: 16, seed: 42)
        XCTAssertEqual(values.count, 16)
        XCTAssertEqual(values, try distribution.sample(count: 16, seed: 42))
        XCTAssertTrue(values.allSatisfy { $0.isFinite && $0 >= -1e308 && $0 <= 1e308 })
        XCTAssertEqual(try distribution.sample(count: 0, seed: 42), [])
        XCTAssertThrowsError(try distribution.sample(count: -1, seed: 42))
    }

    func testTypedUniformValidationAndRoundTripPreserveFiniteEndpoints() throws {
        let law = try MathDistribution(family: .uniform, parameters: [-1e308, 1e308])
        let encoded = try JSONEncoder().encode(law)
        let reopened = try JSONDecoder().decode(MathDistribution.self, from: encoded)
        XCTAssertEqual(law, reopened)
        XCTAssertEqual(reopened.parameters.map(\.bitPattern), [-1e308, 1e308].map(\.bitPattern))
        XCTAssertThrowsError(try MathDistribution(family: .uniform, parameters: [1, 1]))
        XCTAssertThrowsError(try MathDistribution(family: .uniform, parameters: [2, 1]))
        XCTAssertThrowsError(try MathDistribution(family: .uniform, parameters: [0, .infinity]))
    }
}
