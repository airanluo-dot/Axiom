import XCTest
@testable import AxiomMath

final class SegmentZeroSignTests: XCTestCase {
    func testSpatialInterpolationDistinguishesEndpointSignsAndInteriorCancellation() throws {
        let first = try MathPoint([.real(-0.0), .integer(-1), .real(-0.0)])
        let last = try MathPoint([.real(0.0), .integer(1), .real(-0.0)])
        let segment = try MathSegment(start: first, end: last)
        let reversed = try MathSegment(start: last, end: first)
        let midpoint = try segment.interpolated(at: .exact(Rational(1, 2)))
        XCTAssertEqual(try midpoint.coordinates.map { try $0.requireReal().bitPattern },
                       [Double(0).bitPattern, Double(0).bitPattern, (-0.0).bitPattern])
        for t in [0, 1] {
            let direct = try segment.interpolated(at: .real(Double(t)))
            let backward = try reversed.interpolated(at: .real(Double(1 - t)))
            XCTAssertEqual(try direct.coordinates.map { try $0.requireReal().bitPattern },
                           try backward.coordinates.map { try $0.requireReal().bitPattern })
            XCTAssertEqual(try direct.x.requireReal().sign, t == 0 ? .minus : .plus)
        }
    }

    func testNonzeroUnderflowDoesNotAcquireAnEndpointZeroSign() throws {
        let first = try MathPoint([.real(-0.0), .real(-0.0)])
        let last = try MathPoint([.real(Double.leastNonzeroMagnitude), .real(-0.0)])
        let segment = try MathSegment(start: first, end: last)
        XCTAssertThrowsError(try segment.interpolated(at: .real(0.5))) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
    }
}
