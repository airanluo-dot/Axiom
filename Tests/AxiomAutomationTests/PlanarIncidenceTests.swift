import XCTest
import AxiomMath
@testable import AxiomAutomation

final class PlanarIncidenceTests: XCTestCase {
    private func value(_ source: String) throws -> MathValue {
        let result = try AutomationService().execute(.init(operation: "evaluate",
            arguments: ["expression": .string(source), "angleMode": .string("degrees")]))
        return try result["value"].decode(MathValue.self)
    }

    func testBisectorsIncludeOnlyTheCorrectHalfOfTheirSupportingLines() throws {
        for (source, included, excluded) in [
            ("anglebisector(angle((1,0),(0,0),(0,1)))","(1,1)","(-1,-1)"),
            ("anglebisector(angle((1,0),(0,0),(0,-1)))","(1,-1)","(-1,1)"),
            ("anglebisector(angle((1,0),(0,0),(0,1)),true)","(-1,1)","(1,-1)"),
            ("anglebisector(coterminal(directedangle((1,0),(0,0),(0,-1))))","(-1,1)","(1,-1)"),
            ("anglebisector(angle((4,2),(3,2),(3,9)))","(4,3)","(2,1)"),
            ("anglebisector(angle((1,0),(0,0),(-1,0)))","(0,1)","(0,-1)")
        ] {
            XCTAssertEqual(try value("intersections(\(source),\(included))"), try value("[\(included)]"))
            XCTAssertEqual(try value("intersections(\(excluded),\(source))"), .list([]))
        }
    }

    func testAFlatButNonstraightAngleDoesNotAcquireAnAxisOrLoseItsSide() throws {
        for sign in ["", "-"] {
            let source = "glider(anglebisector(angle((1,0),(0,0),(-1,\(sign)1e-20))),1)"
            let point = try XCTUnwrap(value(source).pointValue)
            XCTAssertEqual(try point.x.requireReal(),5e-21,accuracy: 1e-35)
            XCTAssertEqual(try point.y.requireReal(),sign.isEmpty ? 1 : -1)
        }
    }
}
