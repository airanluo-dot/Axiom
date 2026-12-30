import XCTest
@testable import AxiomMath

final class ExpressionSourceRoundTripTests: XCTestCase {
    func testUnaryPowerBasesPreserveASTAndMathematicalPrecedence() throws {
        let engine = MathEngine()
        let cases: [(String, Double)] = [
            ("(-z)^2", 4), ("(-(z+1))^2", 9), ("(-z)^-2", 0.25),
            ("((-z)^2)^3", 64), ("(-2)^2", 4), ("-z^2", -4)
        ]
        for (source, expected) in cases {
            let expression = try engine.parse(source)
            let roundTrip = try engine.parse(expression.description)
            XCTAssertEqual(roundTrip, expression, source)
            XCTAssertEqual(try engine.evaluateReal(roundTrip, variables: ["z": 2]), expected, source)
        }
    }

    func testNegativeConstantsAndRationalOperandsRetainExactValues() throws {
        let engine = MathEngine()
        let half = try Rational(1, 2), twoThirds = try Rational(2, 3), fourNinths = try Rational(4, 9)
        let cases: [(MathExpression, Rational)] = [
            (.binary("^", .number(-1), .number(2)), 1),
            (.binary("^", .number(-2), .number(3)), -8),
            (.binary("^", .number(twoThirds), .number(2)), fourNinths),
            (.binary("^", .number(-twoThirds), .number(2)), fourNinths),
            (.binary("/", .number(1), .number(half)), 2),
            (.binary("/", .number(1), .number(-half)), -2)
        ]
        for (expression, expected) in cases {
            let roundTrip = try engine.parse(expression.description)
            XCTAssertEqual(try engine.evaluate(roundTrip), .exact(expected), expression.description)
            XCTAssertEqual(try engine.highPrecisionBinary64(expression.description), try expected.roundedBinary64())
        }
        // Programmatically constructed real atoms have the same precedence
        // obligation even though parsing source numbers yields exact atoms.
        let realBase = MathExpression.binary("^", .real(-2), .number(2))
        XCTAssertEqual(try engine.evaluateReal(realBase.description), 4)
    }
}
