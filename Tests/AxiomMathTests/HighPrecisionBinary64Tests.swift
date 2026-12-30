import XCTest
@testable import AxiomMath

final class HighPrecisionBinary64Tests: XCTestCase {
    func testTinyRepresentableValuesSurviveDecimalDisplayLimits() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.highPrecisionBinary64("1e-300"), 1e-300)
        XCTAssertEqual(try engine.highPrecisionBinary64("-1e-300"), -1e-300)
        // sin(x)=x-x^3/6+... lies within the same binary64 rounding cell here.
        XCTAssertEqual(try engine.highPrecisionBinary64("sin(1e-300)"), 1e-300)
        XCTAssertEqual(try engine.highPrecisionBinary64("1e-300*sin(1)/sin(1)"), 1e-300)
        XCTAssertEqual(try engine.highPrecisionBinary64("sqrt(2)"), Double(2).squareRoot())
    }

    func testTieToEvenExactZeroAndGenuineRangeErrors() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.highPrecisionBinary64("1+2^-53"), 1)
        XCTAssertEqual(try engine.highPrecisionBinary64("1+3*2^-53"), 1.0.nextUp.nextUp)
        XCTAssertEqual(try engine.highPrecisionBinary64("sin(pi)"), 0)
        XCTAssertEqual(try engine.highPrecisionBinary64("1/3-1/3"), 0)
        for source in ["1e-400", "sin(1e-400)", "1e400"] {
            XCTAssertThrowsError(try engine.highPrecisionBinary64(source), source) { error in
                XCTAssertEqual((error as? MathError)?.code, "resource_limit")
            }
        }
        XCTAssertThrowsError(try engine.highPrecisionBinary64("sqrt(-1)-sqrt(-1)"))
    }

    func testOriginalFunctionScopeAndEagerDomainsRemainShared() throws {
        var engine = MathEngine()
        try engine.defineAll([.init(name: "f", parameters: ["t"], expression: "x+t")])
        XCTAssertEqual(try engine.highPrecisionBinary64("f(2)", bindings: ["x": "3"]), 5)
        try engine.defineAll([.init(name: "f", parameters: ["t"], expression: "1")])
        XCTAssertThrowsError(try engine.highPrecisionBinary64("f(1/0)"))
    }
}
