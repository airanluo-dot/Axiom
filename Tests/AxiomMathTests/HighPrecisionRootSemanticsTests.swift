import XCTest
@testable import AxiomMath

final class HighPrecisionRootSemanticsTests: XCTestCase {
    func testUserOverridesExplicitBuiltinsAndOriginalArgumentDomains() throws {
        var engine = MathEngine()
        try engine.defineAll([
            UserFunctionSource(name: "root", parameters: ["x", "n"], expression: "x+n"),
            UserFunctionSource(name: "cbrt", parameters: ["x"], expression: "x+10"),
            UserFunctionSource(name: "coth", parameters: ["x"], expression: "1"),
        ])
        XCTAssertEqual(try engine.highPrecision("root(8,3)", digits: 20).decimal, "11.00000000000000000000")
        XCTAssertEqual(try engine.highPrecision("builtin(root,8,3)", digits: 20).decimal, "2.00000000000000000000")
        XCTAssertEqual(try engine.highPrecision("cbrt(8)", digits: 20).decimal, "18.00000000000000000000")
        XCTAssertEqual(try engine.highPrecision("builtin(cbrt,8)", digits: 20).decimal, "2.00000000000000000000")
        XCTAssertEqual(try engine.highPrecision("coth(0)", digits: 20).decimal, "1.00000000000000000000")
        XCTAssertThrowsError(try engine.highPrecision("coth(1/0)", digits: 20))
        XCTAssertThrowsError(try engine.highPrecision("builtin(coth,0)", digits: 20))
        XCTAssertEqual(try engine.highPrecision("if(1=1,builtin(root,-8,3),builtin(root,-8,2))", digits: 20).decimal, "-2.00000000000000000000")
    }

    func testExactRationalRootProofsDoNotChangeAnglesOrHideInvalidBranches() throws {
        for mode in [AngleMode.radians, .degrees] {
            let engine = MathEngine(angleMode: mode)
            XCTAssertEqual(try engine.highPrecision("if(root(-2,3)^3=-2,1,0)", digits: 20).decimal, "1.00000000000000000000")
            XCTAssertEqual(try engine.highPrecision("root(1/64,-3)", digits: 20).decimal, "4.00000000000000000000")
            XCTAssertThrowsError(try engine.highPrecision("root(-1,2)-root(-1,2)", digits: 20))
            XCTAssertThrowsError(try engine.highPrecision("root(0,0)", digits: 20))
        }
    }
}
