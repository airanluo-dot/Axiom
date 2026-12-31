import Foundation
import XCTest
@testable import AxiomMath

final class ConicPerimeterTests: XCTestCase {
    private let reference = 9.688448220547675

    private func perimeter(_ source: String) throws -> Double {
        let value = try MathEngine().evaluate(source)
        XCTAssertFalse(value.isExact, "An elliptic integral must retain approximate provenance")
        return try value.requireReal()
    }

    func testDirectEllipseAliasesAndAxisOrderAgree() throws {
        for source in ["perimeter(ellipse((0,0),2,1))", "length(ellipse((0,0),2,1))",
                       "ellipse((0,0),2,1).perimeter", "ellipse((5,-7),1,2).length"] {
            XCTAssertEqual(try perimeter(source), reference)
        }
    }

    func testGeneralConicSignCrossTermAndTranslationHaveSameBoundary() throws {
        for q in ["1/4,0,1,0,0,-1", "73/100,-18/25,13/25,-363/50,158/25,2253/100",
                  "-73,72,-52,726,-632,-2253", "1/4,0,1,-2^999,0,2^1998-1"] {
            XCTAssertEqual(try perimeter("perimeter(conic(\(q)))"), reference)
        }
    }

    func testExactCommonScalesDoNotChangeTheLocus() throws {
        for q in ["2^2000,0,2^2002,0,0,-2^2002", "2^(-2002),0,2^(-2000),0,0,-2^(-2000)"] {
            XCTAssertEqual(try perimeter("perimeter(conic(\(q)))"), reference)
        }
    }

    func testNearCircleAndThinPositiveAxesKeepTheirDomains() throws {
        XCTAssertEqual(try perimeter("perimeter(ellipse((0,0),1+2^(-100),1))"), 2 * Double.pi)
        XCTAssertEqual(try perimeter("perimeter(ellipse((0,0),1,2^(-1074)))"), 4)
        XCTAssertEqual(try perimeter("perimeter(conic(2^(-2000),0,2^2000,0,0,-1))"), 0x1p1002)
    }

    func testOnlyCompletePerimeterIsProjected() throws {
        XCTAssertEqual(try perimeter("perimeter(ellipse((0,0),2^1021,1))"), 0x1p1023)
        XCTAssertEqual(try perimeter("perimeter(ellipse((0,0),2^(-1074),2^(-1074)))"), 6 * Double.leastNonzeroMagnitude)
        XCTAssertEqual(try perimeter("perimeter(ellipse((0,0),2^(-1076),2^(-1076)))"), 2 * Double.leastNonzeroMagnitude)
        for source in ["perimeter(ellipse((0,0),2^1022,1))",
                       "perimeter(ellipse((0,0),2^(-1080),2^(-1080)))"] {
            XCTAssertThrowsError(try MathEngine().evaluate(source)) { error in
                XCTAssertEqual((error as? MathError)?.code, "resource_limit")
                XCTAssertTrue(error.localizedDescription.contains("binary64"))
            }
        }
    }

    func testEmptyPointAndUnboundedLociRemainRejected() {
        for q in ["1,0,1,0,0,1", "1,0,1,0,0,0", "1,0,-1,0,0,-1",
                  "0,0,1,-4,0,0", "1,0,0,0,0,-1"] {
            XCTAssertThrowsError(try MathEngine().evaluate("perimeter(conic(\(q)))")) { error in
                XCTAssertEqual((error as? MathError)?.code, "domain_error")
            }
        }
        for axis in ["0", "-1"] {
            XCTAssertThrowsError(try MathEngine().evaluate("perimeter(ellipse((0,0),2,\(axis)))"))
        }
    }

    func testStoredDoubleCoefficientsRoundTripWithoutExactRelabel() throws {
        let object = try MathGeometryObject(kind: .conic,
            parameters: [.real(0.25), .real(-0.0), .real(1), .real(0), .real(0), .real(-1)])
        let restored = try JSONDecoder().decode(MathGeometryObject.self, from: JSONEncoder().encode(object))
        XCTAssertEqual(restored, object)
        let result = try MathEngine().evaluate("c.perimeter", bindings: ["c": .geometry(restored)])
        XCTAssertFalse(result.isExact)
        XCTAssertEqual(try result.requireReal(), reference)
    }

    func testExistingCircleAndPolygonPerimetersStayUnchanged() throws {
        XCTAssertEqual(try perimeter("perimeter(circle((0,0),3))"), 18.84955592153876)
        XCTAssertEqual(try perimeter("perimeter(circle((0,0),0))"), 0)
        XCTAssertEqual(try MathEngine().evaluate("perimeter(polygon((0,0),(4,0),(0,3)))"), .integer(12))
    }
}
