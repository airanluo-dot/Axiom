import Foundation
import XCTest
@testable import AxiomMath

final class ConicAreaTests: XCTestCase {
    private func area(_ source: String) throws -> Double {
        let value = try MathEngine().evaluate(source)
        XCTAssertFalse(value.isExact, "An area involving pi must not be relabeled exact")
        return try value.requireReal()
    }

    func testGeneralConicMatchesAnAxisEllipse() throws {
        XCTAssertEqual(try area("area(conic(1/4,0,1,0,0,-1))"), 2 * Double.pi)
        XCTAssertEqual(try area("area(ellipse((0,0),2,1))"), 2 * Double.pi)
    }

    func testCrossTermAndEquationSignRetainEnclosedArea() throws {
        XCTAssertEqual(try area("area(conic(5,6,5,-16,-16,0))"), 4 * Double.pi)
        let positive = try area("area(conic(1,1,1,0,0,-1))")
        XCTAssertEqual(positive, 3.6275987284684357)
        XCTAssertEqual(try area("area(conic(-1,-1,-1,0,0,1))"), positive)
        XCTAssertEqual(try area("signedarea(conic(-1,-1,-1,0,0,1))"), positive)
    }

    func testExactScaleAndNearRankCancellationPrecedeProjection() throws {
        for scale in ["2^2000", "2^(-2000)", "-2^2000"] {
            XCTAssertEqual(try area("area(conic(\(scale),0,\(scale),0,0,-(\(scale))))"), Double.pi)
        }
        XCTAssertEqual(try area("area(conic(2^2000,0,2^(-2000),0,0,-1))"), Double.pi)
        XCTAssertEqual(try area("area(conic(1,2,1+2^(-2000),0,0,-2^(-1000)))"), Double.pi)
        XCTAssertEqual(try area("area(conic(1/4,0,1,-2^999,0,2^1998-1))"), 2 * Double.pi)
    }

    func testStoredBinary64CoefficientsDoNotAcquireExactProvenance() throws {
        let object = try MathGeometryObject(kind: .conic,
            parameters: [.real(0x1p1000), .real(0), .real(0x1p-1000), .real(-0.0), .real(0), .real(-1)])
        let result = try MathEngine().evaluate("area(c)", bindings: ["c": .geometry(object)])
        XCTAssertFalse(result.isExact)
        XCTAssertEqual(try result.requireReal(), Double.pi)
        let restored = try JSONDecoder().decode(MathGeometryObject.self, from: JSONEncoder().encode(object))
        XCTAssertEqual(restored, object)
        XCTAssertEqual(try MathEngine().evaluate("area(c)", bindings: ["c": .geometry(restored)]), result)
    }

    func testPointEmptyAndUnboundedLociRemainDomainErrors() {
        for coefficients in ["1,0,1,0,0,1", "1,0,1,0,0,0", "1,0,-1,0,0,-1",
                             "0,0,1,-4,0,0", "1,0,0,0,0,-1", "1,0,0,0,0,0"] {
            XCTAssertThrowsError(try MathEngine().evaluate("area(conic(\(coefficients)))")) { error in
                XCTAssertEqual((error as? MathError)?.code, "domain_error")
            }
        }
    }

    func testOnlyCompleteAreaIsProjectedToBinary64() throws {
        XCTAssertEqual(try area("area(conic(1,0,1,0,0,-2^(-1074)))"), 3 * Double.leastNonzeroMagnitude)
        XCTAssertEqual(try area("area(conic(1,0,1,0,0,-2^(-1076)))"), Double.leastNonzeroMagnitude)
        XCTAssertEqual(try area("area(conic(1,0,1,0,0,-2^1022))"), Double.pi * 0x1p1022)
        for exponent in [-1078, 1024] {
            XCTAssertThrowsError(try MathEngine().evaluate("area(conic(1,0,1,0,0,-2^(\(exponent))))")) { error in
                XCTAssertEqual((error as? MathError)?.code, "resource_limit")
                XCTAssertTrue(error.localizedDescription.contains("binary64"))
            }
        }
    }

    func testExistingDirectCircleEllipseAndPolygonContractsRemain() throws {
        XCTAssertEqual(try area("area(circle((0,0),3))"), 28.274333882308138)
        XCTAssertEqual(try area("area(circle((0,0),0))"), 0)
        XCTAssertEqual(try area("area(ellipse((0,0),2,1))"), 2 * Double.pi)
        XCTAssertEqual(try MathEngine().evaluate("area(polygon((0,0),(4,0),(0,3)))"), .integer(6))
    }

    func testNonfiniteCoefficientsRemainRejectedAtConstruction() {
        for value in [Double.infinity, -.infinity, .nan] {
            XCTAssertThrowsError(try MathGeometryObject(kind: .conic,
                parameters: [.real(value), .integer(0), .integer(1), .integer(0), .integer(0), .integer(-1)]))
        }
    }
}
