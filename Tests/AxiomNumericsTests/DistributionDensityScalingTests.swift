import Foundation
import XCTest
@testable import AxiomNumerics

final class DistributionDensityScalingTests: XCTestCase {
    private struct Arguments: Decodable {
        let name: String
        let x: Double
        let mean: Double?, sd: Double?, df: Double?, shift: Double?, scale: Double?
        let rate: Double?, shape: Double?, df1: Double?, df2: Double?
    }
    private struct Case: Decodable {
        let id: String
        let arguments: Arguments
        let expected: String
        let relativeTolerance: Double
        let subnormalULPTolerance: Double
    }
    private struct Fixture: Decodable { let cases: [Case] }

    func testIndependentScaledDensityValuesRetainRepresentableTails() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let fixture = try JSONDecoder().decode(Fixture.self,
            from: Data(contentsOf: root.appendingPathComponent("Docs/ValidationCases/DistributionDensityScaling.json")))
        for item in fixture.cases {
            let a = item.arguments, distribution: Distribution
            switch a.name {
            case "normal": distribution = .normal(mean: try XCTUnwrap(a.mean), standardDeviation: try XCTUnwrap(a.sd))
            case "t": distribution = .studentTLocationScale(degreesOfFreedom: try XCTUnwrap(a.df), location: try XCTUnwrap(a.shift), scale: try XCTUnwrap(a.scale))
            case "exponential": distribution = .exponential(rate: try XCTUnwrap(a.rate))
            case "gamma": distribution = .gamma(shape: try XCTUnwrap(a.shape), scale: try XCTUnwrap(a.scale))
            case "f": distribution = .f(numeratorDF: try XCTUnwrap(a.df1), denominatorDF: try XCTUnwrap(a.df2))
            default: XCTFail("Unknown reference family \(a.name)"); continue
            }
            let expected = try XCTUnwrap(Double(item.expected)), actual = try distribution.pdf(a.x)
            if expected == 0 { XCTAssertEqual(actual, 0, item.id) }
            else {
                XCTAssertGreaterThan(actual, 0, item.id)
                let accuracy = max(abs(expected) * item.relativeTolerance,
                                   item.subnormalULPTolerance * Double.leastNonzeroMagnitude)
                XCTAssertEqual(actual, expected, accuracy: accuracy, item.id)
            }
        }
    }

    func testExistingSupportAndFiniteParameterContractsRemainExplicit() throws {
        XCTAssertEqual(try Distribution.normal(mean: 0, standardDeviation: 1).pdf(.infinity), 0)
        XCTAssertEqual(try Distribution.exponential(rate: 3).pdf(-1), 0)
        XCTAssertEqual(try Distribution.exponential(rate: 1e300).pdf(0), 1e300)
        XCTAssertThrowsError(try Distribution.normal(mean: 0, standardDeviation: 0).pdf(1))
        XCTAssertThrowsError(try Distribution.studentTLocationScale(degreesOfFreedom: 1, location: 0, scale: -1).pdf(1))
        XCTAssertThrowsError(try Distribution.gamma(shape: 0.5, scale: 1).pdf(0))
        XCTAssertThrowsError(try Distribution.normal(mean: 0, standardDeviation: 1).pdf(.nan))
    }
}
