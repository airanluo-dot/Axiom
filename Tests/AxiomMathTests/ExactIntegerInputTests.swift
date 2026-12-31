import XCTest
@testable import AxiomMath

final class ExactIntegerInputTests: XCTestCase {
    func testExactFractionsCannotBecomeIntegerArgumentsByRounding() throws {
        let engine = MathEngine()
        for source in [
            "gcd(5+1e-80,15)", "lcm(3-1e-80,6)", "nCr(8+1e-70,2)", "nPr(8,2+1e-70)",
            "round(1.234,2-1e-40)", "round(123,-2+1e-40)", "[4,5][1+1e-100]",
            "sum(k,k,1-1e-100,2)", "product(k,k,-1+1e-100,2)", "sequence(k,k,1,2,1e-500)"
        ] {
            XCTAssertThrowsError(try engine.evaluate(source), source) {
                XCTAssertEqual(($0 as? MathError)?.code, "domain_error", source)
            }
        }
        XCTAssertEqual(try engine.evaluate("gcd(10^100,5*10^99)"), try engine.evaluate("5*10^99"))
        XCTAssertEqual(try engine.evaluate("nCr(16/2,6/3)"), .integer(28))
    }

    func testExactIntegerRangeIsCheckedBeforeConversion() throws {
        for number in [Int64.min, -9_007_199_254_740_993, 0, 9_007_199_254_740_993, Int64.max] {
            XCTAssertEqual(try BuiltinFunctions.integer(.integer(number)), Int(exactly: number))
        }
        for value in ["9223372036854775808", "-9223372036854775809", "1e400"] {
            let rational = try Rational(decimal: value)
            XCTAssertThrowsError(try BuiltinFunctions.integer(.exact(rational))) {
                XCTAssertEqual(($0 as? MathError)?.code, "resource_limit")
            }
        }
        XCTAssertEqual(try BuiltinFunctions.integer(.real(-9_007_199_254_740_991)), -9_007_199_254_740_991)
        for value in [Double(9_007_199_254_740_992), -1.5, .infinity, .nan] {
            XCTAssertThrowsError(try BuiltinFunctions.integer(.real(value)))
        }
    }
}
