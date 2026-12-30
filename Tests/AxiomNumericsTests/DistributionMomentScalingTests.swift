import XCTest
@testable import AxiomNumerics

final class DistributionMomentScalingTests: XCTestCase {
    func testSymmetricBetaMomentsSurviveIntermediateOverflow() throws {
        // Independent Decimal.from_float references at 1400 digits. The
        // symmetric mean is also exactly one half for every positive shape.
        for (shape, variance, deviation) in [(1e308, 1.25e-309, 3.5355339059327374e-155),
                                              (1e200, 1.25e-201, 3.5355339059327375e-101)] {
            let result = try Distribution.beta(alpha: shape, beta: shape).summary()
            XCTAssertEqual(result.mean, 0.5)
            XCTAssertEqual(try XCTUnwrap(result.variance), variance)
            XCTAssertEqual(try XCTUnwrap(result.standardDeviation), deviation)
            XCTAssertTrue(result.notes.isEmpty)
        }
    }

    func testBetaRetainsRepresentableDeviationWhenMeanAndVarianceAreTooSmall() throws {
        let result = try Distribution.beta(alpha: 1e-200, beta: 1e200).summary()
        XCTAssertNil(result.mean)
        XCTAssertNil(result.variance)
        XCTAssertEqual(result.standardDeviation, 1e-300)
        XCTAssertTrue(result.notes.contains { $0.contains("nonzero mean") && $0.contains("below") })
        XCTAssertTrue(result.notes.contains { $0.contains("nonzero variance") && $0.contains("below") })
        XCTAssertFalse(result.notes.contains { $0.contains("standard deviation") })
    }

    func testNormalAndExponentialDeviationDoesNotDependOnRepresentableVariance() throws {
        for scale in [1e200, 1e-200, Double.leastNonzeroMagnitude] {
            let result = try Distribution.normal(mean: 0, standardDeviation: scale).summary()
            XCTAssertEqual(result.mean, 0)
            XCTAssertNil(result.variance)
            XCTAssertEqual(result.standardDeviation, scale)
            XCTAssertTrue(result.notes.contains { $0.contains("variance") && $0.contains("binary64") })
        }
        for rate in [1e200, 1e-200] {
            let result = try Distribution.exponential(rate: rate).summary()
            XCTAssertEqual(result.mean, 1 / rate)
            XCTAssertNil(result.variance)
            XCTAssertEqual(result.standardDeviation, 1 / rate)
        }
    }

    func testFVarianceAndLocationScaleStudentDeviationUseOriginalExactInputs() throws {
        let f = try Distribution.f(numeratorDF: 1e200, denominatorDF: 1e200).summary()
        XCTAssertEqual(f.mean, 1)
        XCTAssertEqual(f.variance, 4e-200)
        XCTAssertEqual(f.standardDeviation, 2e-100)
        XCTAssertTrue(f.notes.isEmpty)
        let student = try Distribution.studentTLocationScale(degreesOfFreedom: 3, location: 5, scale: 1e-200).summary()
        XCTAssertEqual(student.mean, 5)
        XCTAssertNil(student.variance)
        let deviation = try XCTUnwrap(student.standardDeviation)
        XCTAssertEqual(deviation, 1.7320508075688772e-200, accuracy: deviation.ulp)
    }

    func testUndefinedMomentsAndGenuineDegenerateDistributionsRemainDistinct() throws {
        for distribution in [Distribution.studentT(degreesOfFreedom: 1), .f(numeratorDF: 5, denominatorDF: 1)] {
            let result = try distribution.summary()
            XCTAssertNil(result.mean)
            XCTAssertNil(result.variance)
            XCTAssertNil(result.standardDeviation)
            XCTAssertFalse(result.notes.isEmpty)
            XCTAssertFalse(result.notes.contains { $0.contains("binary64") })
        }
        for distribution in [Distribution.poisson(rate: 0), .binomial(trials: 10, probability: 0), .geometric(probability: 1)] {
            let result = try distribution.summary()
            XCTAssertEqual(result.mean, 0)
            XCTAssertEqual(result.variance, 0)
            XCTAssertEqual(result.standardDeviation, 0)
            XCTAssertTrue(result.notes.isEmpty)
        }
    }
}

@MainActor
final class DistributionSummaryCancellationTests: XCTestCase {
    func testCancelledSummaryPropagatesCancellation() async {
        let cancelled = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do { _ = try Distribution.beta(alpha: 1e308, beta: 1e308).summary(); return false }
            catch is CancellationError { return true }
            catch { return false }
        }.value
        XCTAssertTrue(cancelled)
    }
}
