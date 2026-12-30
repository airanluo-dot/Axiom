import Foundation
import XCTest
@testable import AxiomNumerics

final class LinearModelInferenceTests: XCTestCase {
    let x = [-2.0, -1, 0, 1, 2, 3, 4, 5]
    let z = [1.0, 0, 2, -1, 1, 3, -2, 2]
    let y = [0.8, 1.1, 3.0, 3.2, 5.4, 7.1, 5.9, 8.6]
    var design: [[Double]] { x.indices.map { [1, x[$0], z[$0]] } }

    func testMultipleRegressionMatchesIndependentNumpyAndScipyValues() throws {
        // NumPy lstsq and inv(X'X) references independently evaluated outside
        // Axiom; p values and confidence limits use scipy.stats.t, df = 5.
        let a = try Statistics.linearModelAnalysis(design: design, observed: y)
        let coefficients = [2.4218215158924212, 1.0982273838630812, 0.42444987775061094]
        let errors = [0.11573142116056298, 0.03948764068534895, 0.05795201295572472]
        for i in coefficients.indices {
            XCTAssertEqual(a.fit.coefficients[i], coefficients[i], accuracy: 3e-13)
            XCTAssertEqual(try XCTUnwrap(a.standardErrors[i]), errors[i], accuracy: 3e-14)
        }
        XCTAssertEqual(a.fit.sumSquaredErrors, 0.327047677261614, accuracy: 5e-14)
        XCTAssertEqual(a.degreesOfFreedom, 5); XCTAssertEqual(a.rank, 3)
        let test = try Statistics.regressionCoefficientTest(design: design, observed: y, coefficientIndex: 2)
        XCTAssertEqual(test.pValue, 0.0007438094303188424, accuracy: 2e-14)
        XCTAssertEqual(try XCTUnwrap(test.confidenceInterval).lower, 0.2754794859080646, accuracy: 3e-13)
        XCTAssertEqual(try XCTUnwrap(test.confidenceInterval).upper, 0.5734202695931573, accuracy: 3e-13)
    }

    func testUnitsLocationAndKnownOffsetPreserveInference() throws {
        let baseline = try Statistics.linearModelAnalysis(design: design, observed: y)
        let shifted = x.indices.map { [2.0, x[$0] + 1e12, z[$0] * 1e-100] }
        let a = try Statistics.linearModelAnalysis(design: shifted, observed: y)
        XCTAssertEqual(a.fit.coefficients[1], baseline.fit.coefficients[1], accuracy: 4e-13)
        XCTAssertEqual(a.fit.coefficients[2] * 1e-100, baseline.fit.coefficients[2], accuracy: 4e-13)
        XCTAssertEqual(try XCTUnwrap(a.standardErrors[1]), try XCTUnwrap(baseline.standardErrors[1]), accuracy: 4e-14)
        XCTAssertEqual(try XCTUnwrap(a.standardErrors[2]) * 1e-100, try XCTUnwrap(baseline.standardErrors[2]), accuracy: 4e-14)
        for i in y.indices { XCTAssertEqual(a.fit.predicted[i], baseline.fit.predicted[i], accuracy: 5e-13) }
        let known = x.map { $0 * $0 + 4 }
        let observed = zip(y, known).map { $0.0 + $0.1 }
        let withOffset = try Statistics.linearModelAnalysis(design: design, observed: observed, offset: known)
        for i in 0..<3 { XCTAssertEqual(withOffset.fit.coefficients[i], baseline.fit.coefficients[i], accuracy: 4e-13) }
    }

    func testNoInterceptAndNonzeroNull() throws {
        let matrix = [[1.0, 2], [2, -1], [3, 1], [4, 0], [5, 3]]
        let data = [3.0, 2, 6, 6.8, 11]
        let a = try Statistics.linearModelAnalysis(design: matrix, observed: data)
        XCTAssertFalse(a.hasIntercept)
        XCTAssertEqual(a.fit.coefficients[0], 1.6646706586826343, accuracy: 3e-14)
        XCTAssertEqual(a.fit.coefficients[1], 0.8690618762475051, accuracy: 3e-14)
        XCTAssertEqual(try XCTUnwrap(a.standardErrors[0]), 0.06456090832710133, accuracy: 3e-14)
        XCTAssertEqual(try XCTUnwrap(a.standardErrors[1]), 0.12362472746747744, accuracy: 3e-14)
        let test = try Statistics.regressionCoefficientTest(design: matrix, observed: data, coefficientIndex: 0, nullValue: 1.5)
        XCTAssertEqual(test.statistic, (a.fit.coefficients[0] - 1.5) / (try XCTUnwrap(a.standardErrors[0])), accuracy: 1e-13)
        XCTAssertEqual(test.degreesOfFreedom, 3)
    }

    func testRankDeficiencyAndUndefinedUncertaintyDoNotProduceCoefficientsOrTTests() throws {
        XCTAssertThrowsError(try Statistics.linearModelAnalysis(design: [[1, 2], [2, 4], [3, 6]], observed: [1, 2, 4]))
        XCTAssertThrowsError(try Statistics.linearModelAnalysis(design: [[1, 2, 3], [2, 3, 4]], observed: [1, 2]))
        let exact = try Statistics.linearModelAnalysis(design: [[1, 0], [0, 1]], observed: [2, 3])
        XCTAssertEqual(exact.degreesOfFreedom, 0)
        XCTAssertTrue(exact.standardErrors.allSatisfy { $0 == nil })
        XCTAssertThrowsError(try Statistics.regressionCoefficientTest(design: [[1], [1], [1]], observed: [2, 2, 2], coefficientIndex: 0))
        XCTAssertThrowsError(try Statistics.regressionCoefficientTest(design: design, observed: y, coefficientIndex: -1))
    }
}
