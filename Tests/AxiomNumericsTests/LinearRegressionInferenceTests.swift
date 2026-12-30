import XCTest
@testable import AxiomNumerics

final class LinearRegressionInferenceTests: XCTestCase {
    private let x = [1.0, 2, 3, 4, 5, 7, 9]
    private let y = [2.1, 4.2, 5.8, 8.3, 9.7, 14.4, 17.9]

    func testSlopeUncertaintyAndInferenceMatchIndependentScipyReference() throws {
        // scipy.stats.linregress / scipy.stats.t, SciPy 1.17.0. The nonzero
        // null is independently evaluated using the returned slope and stderr.
        let analysis = try Statistics.linearRegressionAnalysis(x: x, y: y)
        XCTAssertEqual(analysis.fit.coefficients[0], 0.08233532934131738, accuracy: 3e-14)
        XCTAssertEqual(analysis.fit.coefficients[1], 1.9943113772455088, accuracy: 2e-14)
        XCTAssertEqual(try XCTUnwrap(analysis.slopeStandardError), 0.04173764377924844, accuracy: 2e-14)
        XCTAssertEqual(try XCTUnwrap(analysis.interceptStandardError), 0.21456791067000397, accuracy: 2e-13)
        let baseline = try Statistics.regressionSlopeTest(x: x, y: y)
        XCTAssertEqual(baseline.statistic, 47.782078638494234, accuracy: 3e-11)
        XCTAssertEqual(baseline.pValue / 7.584776074035826e-8, 1, accuracy: 3e-11)
        XCTAssertEqual(baseline.degreesOfFreedom, 5)
        let changed = try Statistics.regressionSlopeTest(x: x, y: y, nullSlope: 2)
        XCTAssertEqual(changed.statistic, -0.13629477467818998, accuracy: 3e-13)
        XCTAssertEqual(changed.pValue, 0.8969059196403731, accuracy: 3e-13)
        let interval = try XCTUnwrap(changed.confidenceInterval)
        XCTAssertEqual(interval.lower, 1.8870213482843137, accuracy: 2e-12)
        XCTAssertEqual(interval.upper, 2.101601406206704, accuracy: 2e-12)
    }

    func testLargeCoordinateTranslationAndUnitScalingPreserveSlopeInference() throws {
        let baseline = try Statistics.regressionSlopeTest(x: x, y: y, nullSlope: 2, alternative: .less)
        let shifted = try Statistics.regressionSlopeTest(x: x.map { $0 + 1e12 }, y: y, nullSlope: 2, alternative: .less)
        XCTAssertEqual(shifted.statistic, baseline.statistic, accuracy: 2e-12)
        XCTAssertEqual(shifted.pValue, baseline.pValue, accuracy: 2e-12)
        let scaled = try Statistics.regressionSlopeTest(x: x.map { $0 * 1e-100 }, y: y.map { $0 * 1e-100 }, nullSlope: 2, alternative: .less)
        XCTAssertEqual(scaled.statistic, baseline.statistic, accuracy: 2e-12)
        XCTAssertEqual(scaled.pValue, baseline.pValue, accuracy: 2e-12)
        let right = try Statistics.regressionSlopeTest(x: x, y: y, nullSlope: 2, alternative: .greater)
        XCTAssertEqual(baseline.pValue + right.pValue, 1, accuracy: 2e-14)
        let fit = try Statistics.linearRegression(x: x, y: y)
        let analyzed = try Statistics.linearRegressionAnalysis(x: x, y: y)
        XCTAssertEqual(fit.coefficients, analyzed.fit.coefficients)
        XCTAssertEqual(fit.residuals, analyzed.fit.residuals)
    }

    func testUndefinedInferenceRetainsValidExactLineFit() throws {
        let fit = try Statistics.linearRegressionAnalysis(x: [0, 1, 2], y: [0, 2, 4])
        XCTAssertEqual(fit.fit.coefficients, [0, 2])
        XCTAssertEqual(fit.slopeStandardError, 0)
        XCTAssertThrowsError(try Statistics.regressionSlopeTest(x: [0, 1, 2], y: [0, 2, 4]))
        let two = try Statistics.linearRegressionAnalysis(x: [0, 1], y: [1, 3])
        XCTAssertNil(two.slopeStandardError)
        XCTAssertThrowsError(try Statistics.regressionSlopeTest(x: [0, 1], y: [1, 3]))
        XCTAssertThrowsError(try Statistics.linearRegressionAnalysis(x: [1, 1, 1], y: [2, 3, 4]))
        XCTAssertThrowsError(try Statistics.regressionSlopeTest(x: [1, 2, 3], y: [2, 3]))
        XCTAssertThrowsError(try Statistics.regressionSlopeTest(x: x, y: y, confidence: 1))
    }
}
