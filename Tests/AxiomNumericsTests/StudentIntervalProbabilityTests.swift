import Foundation
import XCTest
@testable import AxiomNumerics

final class StudentIntervalProbabilityTests: XCTestCase {
    private func relative(_ actual: Double, _ expected: Double,
                          file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThan(actual, 0, file: file, line: line)
        XCTAssertEqual(actual / expected, 1, accuracy: 5e-15, file: file, line: line)
    }

    func testCentralIntervalsPreservePositiveMassAcrossIntegerDegrees() throws {
        let width = 0x1p-80
        // Full independent elementary primitives. The protocol checker
        // refines these identities with Decimal before an exact IEEE comparison.
        for degrees in [1.0, 2, 3, 5] {
            let length = hypot(width, sqrt(degrees)), z = width / length
            let cosine = sqrt(degrees) / length, angle = atan(width / sqrt(degrees))
            let expected: Double
            switch degrees {
            case 1: expected = angle / Double.pi
            case 2: expected = z / 2
            case 3: expected = (angle + z * cosine) / Double.pi
            default: expected = (angle + z * cosine + 2 * z * pow(cosine, 3) / 3) / Double.pi
            }
            relative(try Distribution.studentT(degreesOfFreedom: degrees)
                .probability(from: 0, through: width), expected)
        }
    }

    func testMirroredAndCrossCenterIntervalsKeepTheSameMass() throws {
        let width = 0x1p-80
        for degrees in [1.0, 2, 3, 5] {
            let d = Distribution.studentT(degreesOfFreedom: degrees)
            let right = try d.probability(from: 0, through: width)
            let left = try d.probability(from: -width, through: 0)
            XCTAssertGreaterThan(right, 0)
            XCTAssertEqual(right, left)
            relative(try d.probability(from: -width, through: width), right * 2)
        }
    }

    func testAdjacentNoncentralEndpointsUseTheirWholeInterval() throws {
        let lower = 1.0, upper = lower.nextUp, width = upper - lower
        let cauchy = Distribution.studentT(degreesOfFreedom: 1)
        let first = atan(width / (1 + lower * upper)) / Double.pi
        relative(try cauchy.probability(from: lower, through: upper), first)
        relative(try cauchy.probability(from: -upper, through: -lower), first)
        let a = hypot(lower, sqrt(2.0)), b = hypot(upper, sqrt(2.0))
        let second = width * (upper + lower) / (a * b * (upper * a + lower * b))
        relative(try Distribution.studentT(degreesOfFreedom: 2).probability(from: lower, through: upper), second)
    }

    func testLocationScaleIsAppliedBeforeTheFinalProbabilityProjection() throws {
        let width = 0x1p-80
        XCTAssertEqual(try Distribution.studentTLocationScale(degreesOfFreedom: 1, location: 0, scale: width)
            .probability(from: 0, through: width), 0.25)
        relative(try Distribution.studentTLocationScale(degreesOfFreedom: 2, location: 0, scale: width)
            .probability(from: 0, through: width), 1 / (2 * sqrt(3.0)))
        let scale = 0x1p+1023
        relative(try Distribution.studentTLocationScale(degreesOfFreedom: 1, location: -scale, scale: scale)
            .probability(from: 0, through: scale), atan(1.0 / 3) / Double.pi)
    }

    func testTwoTinyHalvesAreCombinedBeforeUnderflowRounding() throws {
        let tiny = Double.leastNonzeroMagnitude
        for degrees in [1.0, 2] {
            let d = Distribution.studentT(degreesOfFreedom: degrees)
            XCTAssertEqual(try d.probability(from: 0, through: tiny), 0)
            XCTAssertEqual(try d.probability(from: -tiny, through: tiny), tiny)
            XCTAssertGreaterThan(try d.probability(from: 0, through: Double.leastNormalMagnitude), 0)
        }
    }

    func testEqualReversedAndInvalidParameterSemanticsRemainExplicit() throws {
        for degrees in [1.0, 2] {
            let d = Distribution.studentT(degreesOfFreedom: degrees)
            XCTAssertEqual(try d.probability(from: 1, through: 1), 0)
            XCTAssertEqual(try d.probability(from: -0.0, through: 0.0).bitPattern, 0)
            XCTAssertThrowsError(try d.probability(from: 1, through: 0))
            XCTAssertThrowsError(try d.probability(from: .nan, through: 0))
            XCTAssertThrowsError(try d.probability(from: 0, through: .nan))
        }
        XCTAssertThrowsError(try Distribution.studentT(degreesOfFreedom: 0).probability(from: 1, through: 1))
        XCTAssertThrowsError(try Distribution.studentTLocationScale(degreesOfFreedom: 1, location: 0, scale: 0)
            .probability(from: 0, through: 1))
    }

    func testOriginalInfiniteEndpointAndFullRangeSemanticsRemain() throws {
        for degrees in [1.0, 2, 5] {
            let d = Distribution.studentT(degreesOfFreedom: degrees)
            XCTAssertEqual(try d.probability(from: -.infinity, through: .infinity), 1)
            XCTAssertEqual(try d.probability(from: -.infinity, through: 0), 0.5)
            XCTAssertEqual(try d.probability(from: 0, through: .infinity), 0.5)
            XCTAssertEqual(try d.probability(from: -.infinity, through: -.infinity), 0)
            XCTAssertEqual(try d.probability(from: .infinity, through: .infinity), 0)
            XCTAssertEqual(try d.probability(from: -Double.greatestFiniteMagnitude,
                                            through: Double.greatestFiniteMagnitude), 1)
        }
    }
}
