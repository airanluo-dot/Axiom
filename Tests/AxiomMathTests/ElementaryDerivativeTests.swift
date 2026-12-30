import XCTest
@testable import AxiomMath

final class ElementaryDerivativeTests: XCTestCase {
    func testInverseAndHyperbolicChainRulesAgainstIndependentDifferences() throws {
        let cases: [(String, Double)] = [
            ("asec", 2), ("asec", -2), ("acsc", 2), ("acsc", -2),
            ("acot", 0), ("acot", -2), ("sech", 0.7), ("csch", -0.7),
            ("coth", 0.7), ("asinh", -0.7), ("acosh", 2), ("atanh", 0.4),
            ("asech", 0.5), ("acsch", -2), ("acsch", 2), ("acoth", -2),
            ("acoth", 2), ("erf", 0.4)
        ]
        for mode in [AngleMode.radians, .degrees] {
            let engine = MathEngine(angleMode: mode)
            for (name, input) in cases {
                let source = "\(name)(2*x)", x = input / 2, h = 1e-6
                let derived = try engine.derivative(source)
                let actual = try engine.evaluateReal(derived, variables: ["x": x])
                let upper = try engine.evaluateReal(source, variables: ["x": x + h])
                let lower = try engine.evaluateReal(source, variables: ["x": x - h])
                let difference = (upper - lower) / (2 * h)
                XCTAssertEqual(actual, difference, accuracy: 1e-6 * max(1, abs(actual)), "\(source) at \(x), \(mode)")
            }
        }
    }

    func testInverseDerivativesRetainRealDomainsAndSingularBoundaries() throws {
        let engine = MathEngine()
        let invalid: [(String, [Double])] = [
            ("asin", [-2, -1, 1, 2]), ("acos", [-2, -1, 1, 2]),
            ("asec", [-1, 0, 1]), ("acsc", [-1, 0, 1]),
            ("acosh", [-2, 0, 1]), ("atanh", [-2, -1, 1, 2]),
            ("asech", [-0.5, 0, 1, 2]), ("acsch", [0]), ("acoth", [-1, 0, 1])
        ]
        for (name, points) in invalid {
            let derived = try engine.derivative("\(name)(x)")
            for point in points { XCTAssertThrowsError(try engine.evaluate(derived, variables: ["x": point]), "\(name) at \(point)") }
        }
        XCTAssertEqual(try engine.evaluateReal(engine.derivative("acot(x)"), variables: ["x": 0]), -1)
        XCTAssertEqual(try engine.evaluateReal(engine.derivative("asec(x)"), variables: ["x": -2]), 1 / (2 * sqrt(3)), accuracy: 1e-14)
    }

    func testIntegerRootRulesPreserveNegativeOddRoots() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluateReal(engine.derivative("nthroot(x,3)"), variables: ["x": -8]), 1.0 / 12, accuracy: 1e-14)
        XCTAssertEqual(try engine.evaluateReal(engine.derivative("nthroot(x,-3)"), variables: ["x": -8]), -1.0 / 48, accuracy: 1e-14)
        XCTAssertEqual(try engine.evaluateReal(engine.derivative("nthroot(x,4)"), variables: ["x": 16]), 1.0 / 32, accuracy: 1e-14)
        XCTAssertEqual(try engine.evaluateReal(engine.derivative("nthroot(x,1)"), variables: ["x": 0]), 1)
        XCTAssertThrowsError(try engine.evaluate(engine.derivative("nthroot(x,3)"), variables: ["x": 0]))
        XCTAssertThrowsError(try engine.evaluate(engine.derivative("nthroot(x,4)"), variables: ["x": -16]))
        XCTAssertThrowsError(try engine.derivative("nthroot(x,x)"))
    }
}
