import Foundation
import XCTest
import AxiomMath
@testable import AxiomNumerics

final class InferenceQuantileTests: XCTestCase {
    private struct Fixture: Decodable {
        struct Row: Decodable {
            struct Expected: Decodable {
                let binary64Hex: String?
                let error: String?
            }
            let id: String
            let family: String
            let df, p, location, scale: Double
            let expected: Expected
        }
        let cases: [Row]
    }

    func testIndependentInverseLawsAndQuantileMidpoints() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let file = root.appendingPathComponent("Docs/ValidationCases/InferenceQuantiles.json")
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: file))
        XCTAssertEqual(fixture.cases.count, 82)
        for item in fixture.cases {
            let law: Distribution = item.family == "t"
                ? .studentTLocationScale(degreesOfFreedom: item.df, location: item.location, scale: item.scale)
                : .chiSquared(degreesOfFreedom: item.df)
            if item.expected.error != nil {
                XCTAssertThrowsError(try law.quantile(item.p), item.id)
            } else {
                let expected = try XCTUnwrap(item.expected.binary64Hex.flatMap(Double.init), item.id)
                let actual = try law.quantile(item.p)
                XCTAssertEqual(actual.bitPattern, expected.bitPattern, item.id)
                if item.family == "t", item.location == 0, item.scale == 1 {
                    let standard = try Distribution.studentT(degreesOfFreedom: item.df).quantile(item.p)
                    XCTAssertEqual(standard.bitPattern, expected.bitPattern, item.id)
                }
            }
        }
    }

    func testEndpointsAndSubnormalAffineResults() throws {
        let tiny = Double.leastNonzeroMagnitude
        let cauchy = Distribution.studentT(degreesOfFreedom: 1)
        XCTAssertThrowsError(try cauchy.quantile(tiny))
        let scaled = Distribution.studentTLocationScale(degreesOfFreedom: 1, location: 0, scale: 1e-20)
        XCTAssertTrue(try scaled.quantile(tiny).isFinite)
        let translated = Distribution.studentTLocationScale(degreesOfFreedom: 1, location: 1e308, scale: 1e308)
        XCTAssertEqual(try translated.quantile(0.25), 0)
        // The unshifted product would overflow. Independent 120/160-digit
        // inversion places the final shifted result in the finite range.
        let affine = Distribution.studentTLocationScale(degreesOfFreedom: 3, location: 1e308, scale: 1.3e308)
        XCTAssertEqual(try affine.quantile(0.1), -0x1.4191b364fd7c4p+1023)
        let minuscule = Distribution.studentTLocationScale(degreesOfFreedom: 3, location: 0, scale: tiny)
        XCTAssertEqual(try minuscule.quantile(Double(0.5).nextDown).bitPattern, (-Double.zero).bitPattern)
        XCTAssertEqual(try minuscule.quantile(Double(0.5).nextUp).bitPattern, Double.zero.bitPattern)
        let median = Distribution.studentTLocationScale(degreesOfFreedom: 4, location: -0.0, scale: 7)
        XCTAssertEqual(try median.quantile(0.5).sign, .minus)
        XCTAssertEqual(try Distribution.chiSquared(degreesOfFreedom: 2).quantile(tiny), tiny * 2)
    }

    func testPositiveSupportAndSymmetryBeyondTheClosedLaws() throws {
        for df in [0.5, 3, 7.25, 250] {
            let law = Distribution.studentT(degreesOfFreedom: df)
            let half = Double(0.5)
            XCTAssertLessThan(try law.quantile(half.nextDown), 0)
            XCTAssertGreaterThan(try law.quantile(half.nextUp), 0)
            XCTAssertEqual(try law.quantile(0.125), try -law.quantile(0.875))
        }
        for df in [1024.0, 1025.0] {
            let law = Distribution.chiSquared(degreesOfFreedom: df)
            let x = try law.quantile(0.975)
            XCTAssertEqual(try law.survival(x), 0.025, accuracy: 3e-12)
            XCTAssertGreaterThan(try law.quantile(Double(1).nextDown), x)
        }
    }
}

@MainActor
final class InferenceQuantileCancellationTests: XCTestCase {
    func testCancellationBeforeInversionAndDuringStandaloneComparison() async {
        let cancelled = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            var observed = 0
            do { _ = try Distribution.chiSquared(degreesOfFreedom: 1024).quantile(0.025) }
            catch is CancellationError { observed += 1 }
            catch {}
            do {
                _ = try NativeInferenceTails.quantileOrder(.studentT, probability: 1e-300, degrees: 1000,
                                                            first: -50, second: -50)
            } catch is CancellationError { observed += 1 }
            catch {}
            return observed
        }.value
        XCTAssertEqual(cancelled, 2)
    }
}
