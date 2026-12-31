import XCTest
import AxiomMath
@testable import AxiomNumerics

final class NormalIntervalAccuracyTests: XCTestCase {
    private let normal = Distribution.normal(mean: 0, standardDeviation: 1)

    func testEqualAndUnequalRoundedTailsDoNotDecideIntervalMass() throws {
        let tiny = Double.leastNonzeroMagnitude
        // Both tails round to the same Double but their difference rounds up.
        XCTAssertEqual(try normal.survival(38.46), tiny)
        XCTAssertEqual(try normal.survival(38.48), tiny)
        // Conversely these rounded tails differ although the mass rounds down.
        XCTAssertEqual(try normal.survival(38.49), 0)
        for (a, b, expected) in [(38.46, 38.48, tiny), (38.48, 38.49, 0.0),
                                 (38.4, 38.401, tiny), (38.45, 38.49, 2 * tiny),
                                 (37.874, 37.875, 259576681 * tiny), (39, 40, 0.0)] {
            XCTAssertEqual(try normal.probability(from: a, through: b).bitPattern, expected.bitPattern)
            XCTAssertEqual(try normal.probability(from: -b, through: -a).bitPattern, expected.bitPattern)
        }
        let shifted = Distribution.normal(mean: 100, standardDeviation: 2)
        XCTAssertEqual(try shifted.probability(from: 176.92, through: 176.96), tiny)
    }

    func testShortIntervalsKeepTheirOriginalWidthAndFinalRounding() throws {
        // Exact binary64 inputs and independent 400-digit reference in NormalIntervalAccuracy.json.
        let tiny = Double.leastNonzeroMagnitude
        let scaled = Distribution.normal(mean: 0, standardDeviation: 3)
        XCTAssertEqual(try scaled.probability(from: 0, through: 4 * tiny), tiny)
        XCTAssertEqual(try normal.probability(from: 0, through: tiny).bitPattern, Double.zero.bitPattern)
        XCTAssertEqual(try normal.probability(from: -tiny, through: tiny), tiny)
        XCTAssertEqual(try normal.probability(from: 0, through: 1e-300), 0x1.1194b2f793d21p-998)
        XCTAssertEqual(try normal.probability(from: 1.0.nextDown, through: 1), 0x1.ef8e58e331738p-56)
        XCTAssertEqual(try normal.probability(from: 8, through: 8.0.nextUp), 0x1.6c0df3a094807p-97)
        XCTAssertEqual(try normal.probability(from: 37, through: 37.0.nextUp).bitPattern, 0x46fcd7965b)
        let extreme = Distribution.normal(mean: 1e308, standardDeviation: 1e308)
        XCTAssertEqual(try extreme.probability(from: -1e308, through: 1e308), 0x1.e8b4307d3627ap-2)
        let narrow = Distribution.normal(mean: 0, standardDeviation: tiny)
        XCTAssertEqual(try narrow.probability(from: -tiny, through: tiny), 0x1.5d897a241a6fap-1)
        XCTAssertEqual(try narrow.probability(from: 1, through: 2).bitPattern, Double.zero.bitPattern)
    }

    func testEndpointsAreHandledBeforeTheFiniteNativeOperation() throws {
        for x in [-Double.infinity, -38.48, -1.0, -0.0, 1, 8, 38.48, Double.infinity] {
            XCTAssertEqual(try normal.probability(from: x, through: x).bitPattern, Double.zero.bitPattern)
            XCTAssertEqual(try normal.probability(from: -.infinity, through: x), try normal.cdf(x))
            XCTAssertEqual(try normal.probability(from: x, through: .infinity), try normal.survival(x))
        }
        XCTAssertThrowsError(try normal.probability(from: 2, through: 1))
        XCTAssertThrowsError(try normal.probability(from: .nan, through: 1))
        XCTAssertThrowsError(try normal.probability(from: 0, through: .nan))
        XCTAssertThrowsError(try Distribution.normal(mean: 0, standardDeviation: 0).probability(from: 1, through: 1))
        XCTAssertThrowsError(try NativeNormal.intervalProbability(from: -.infinity, through: 1, mean: 0, standardDeviation: 1))
        XCTAssertThrowsError(try NativeNormal.intervalProbability(from: 1, through: 0, mean: 0, standardDeviation: 1))
    }
}
