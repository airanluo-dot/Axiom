import XCTest
import Foundation
@testable import AxiomApp

final class TraceTonePulseTests: XCTestCase {
    private func stereo(_ x: Double, _ y: Double) throws -> ([Double], [Double]) {
        let pulse = try TraceTonePulse(normalizedY: y, normalizedX: x)
        var left = [Double](), right = [Double]()
        pulse.render { index, a, b in
            XCTAssertEqual(index, left.count)
            left.append(Double(a))
            right.append(Double(b))
        }
        XCTAssertEqual(left.count, 2640)
        for channel in [left, right] {
            XCTAssertEqual(channel.first, 0)
            XCTAssertEqual(channel.last, 0)
            XCTAssertTrue(channel.allSatisfy { $0.isFinite && abs($0) <= 0.120001 })
        }
        return (left, right)
    }

    func testPositionControlsBothChannelsWithoutChangingPowerOrPitch() throws {
        let (left, silentRight) = try stereo(0, 0.4)
        let (silentLeft, right) = try stereo(1, 0.4)
        let (middleLeft, middleRight) = try stereo(0.5, 0.4)
        XCTAssertTrue(silentLeft.allSatisfy { $0 == 0 })
        XCTAssertTrue(silentRight.allSatisfy { $0 == 0 })
        XCTAssertEqual(left, right)
        XCTAssertEqual(middleLeft, middleRight)
        let energy = left.reduce(0) { $0 + $1 * $1 }
        XCTAssertGreaterThan(energy, 1)
        for x in [0.15, 0.5, 0.8] {
            let (l, r) = try stereo(x, 0.4)
            let le = l.reduce(0) { $0 + $1 * $1 }, re = r.reduce(0) { $0 + $1 * $1 }
            XCTAssertEqual(le + re, energy, accuracy: 1e-6)
            XCTAssertEqual(re / energy, (1 - cos(.pi * x)) / 2, accuracy: 1e-8)
        }
    }

    func testOrdinatePitchMeasuredFromRisingZeroCrossings() throws {
        for (y, target) in [(0.0, 220.0), (0.4, 440.0), (0.8, 880.0), (1.0, 880 * sqrt(2.0))] {
            let (samples, _) = try stereo(0, y)
            let crossings = (2..<(samples.count - 1)).filter { samples[$0 - 1] <= 0 && samples[$0] > 0 }
            let start = try XCTUnwrap(crossings.first), end = try XCTUnwrap(crossings.last)
            XCTAssertGreaterThan(crossings.count, 10)
            let cycles = Double(crossings.count - 1)
            // Integer sample indices bound the total measured span to one frame.
            XCTAssertEqual(Double(end - start), cycles * 48_000 / target, accuracy: 1)
        }
    }

    func testInvalidCoordinatesCannotBecomeAnUnrelatedAudiblePosition() {
        for value in [Double.nan, .infinity, -.infinity, -0.01, 1.01] {
            XCTAssertThrowsError(try TraceTonePulse(normalizedY: value, normalizedX: 0.5))
            XCTAssertThrowsError(try TraceTonePulse(normalizedY: 0.5, normalizedX: value))
        }
    }
}
