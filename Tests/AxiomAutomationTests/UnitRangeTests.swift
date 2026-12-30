import XCTest
@testable import AxiomAutomation

final class UnitRangeTests: XCTestCase {
    func testFinalRepresentableValuesSurviveIntermediateRange() throws {
        for unit in ["km", "Wh", "kWh", "day", "ha"] {
            XCTAssertEqual(try UnitConversions.convert(1e308, from: unit, to: unit), 1e308)
            XCTAssertEqual(try UnitConversions.convert(-1e308, from: unit, to: unit), -1e308)
        }
        XCTAssertEqual(try UnitConversions.convert(1e308, from: "Wh", to: "kWh"), 1e305)
        XCTAssertEqual(try UnitConversions.convert(Double.leastNonzeroMagnitude, from: "mm", to: "mm"), Double.leastNonzeroMagnitude)
        XCTAssertThrowsError(try UnitConversions.convert(1e308, from: "km", to: "m"))
        XCTAssertThrowsError(try UnitConversions.convert(Double.leastNonzeroMagnitude, from: "mm", to: "km"))
    }

    func testExactDefinedRatiosAndAbsoluteZero() throws {
        XCTAssertEqual(try UnitConversions.convert(32, from: "F", to: "C"), 0)
        XCTAssertEqual(try UnitConversions.convert(212, from: "F", to: "C"), 100)
        XCTAssertEqual(try UnitConversions.convert(-459.67, from: "F", to: "K"), 0)
        XCTAssertEqual(try UnitConversions.convert(-273.15, from: "C", to: "K"), 0)
        XCTAssertThrowsError(try UnitConversions.convert((-459.67).nextDown, from: "F", to: "K"))
        XCTAssertThrowsError(try UnitConversions.convert(-1e-100, from: "K", to: "K"))
        XCTAssertEqual(try UnitConversions.convert(36, from: "km/h", to: "m/s"), 10)
        XCTAssertEqual(try UnitConversions.convert(1, from: "turn", to: "deg"), 360)
        XCTAssertThrowsError(try UnitConversions.convert(1, from: "kg", to: "s"))
    }
}
