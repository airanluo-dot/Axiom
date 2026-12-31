import XCTest
@testable import AxiomMath

final class GeometryProjectionTests: XCTestCase {
    // Independent Fraction midpoint comparison gives nearest-even bits
    // 0x3ff3c0ca428c59fb for (1234567890123456789*10^400+1)/10^418.
    // The former 16-leading-digit projection produced ...59f8 (3 ULP low).
    private let expectedX = Double(bitPattern: 0x3ff3c0ca428c59fb)

    func testStandaloneLineIntersectionUsesCertifiedFinalProjection() throws {
        let source = "intersections(linecoefficients(10^418,0,-(1234567890123456789*10^400+1)),linecoefficients(0,a,0))"
        let result = try MathEngine().evaluate(source, variables: ["a": 1])
        let points = try result.requireList()
        XCTAssertEqual(points.count, 1)
        let point = try XCTUnwrap(points.first?.pointValue)
        XCTAssertEqual(point.coordinates, [.real(expectedX), .real(0)])
        XCTAssertFalse(result.isExact)
    }

    func testPointAdditionUsesTheSameProjectionAndPreservesRangeErrors() throws {
        let engine = MathEngine()
        let source = "((1234567890123456789*10^400+1)/10^418,0)+(z,z)"
        let result = try engine.evaluate(source, variables: ["z": 0])
        let point = try XCTUnwrap(result.pointValue)
        XCTAssertEqual(point.coordinates, [.real(expectedX), .real(0)])
        XCTAssertFalse(result.isExact)
        for source in ["(1e-400,0)+(z,z)", "(1e400,0)+(z,z)"] {
            XCTAssertThrowsError(try engine.evaluate(source, variables: ["z": 0])) { error in
                XCTAssertEqual((error as? MathError)?.code, "resource_limit", source)
            }
        }
        XCTAssertEqual(try engine.evaluate("(0,0)+(z,z)", variables: ["z": 0]),
                       .point(try MathPoint([.real(0), .real(0)])))
    }
}
