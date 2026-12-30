import XCTest
@testable import AxiomMath

final class BuiltinNotationContextTests: XCTestCase {
    func testWrittenFunctionCallsAndMathematicalNotationKeepDifferentBindings() throws {
        var engine = MathEngine()
        try engine.defineAll([
            .init(name: "sqrt", parameters: ["t"], expression: "t+1"),
            .init(name: "root", parameters: ["t", "n"], expression: "t+n"),
            .init(name: "matrix", parameters: ["values"], expression: "17"),
            .init(name: "abs", parameters: ["t"], expression: "t+10")
        ])
        XCTAssertEqual(try engine.evaluate("sqrt(4)").description, "5")
        XCTAssertEqual(try engine.evaluate("root(8,3)").description, "11")
        XCTAssertEqual(try engine.evaluate("matrix([[1,2]])").description, "17")
        XCTAssertEqual(try engine.evaluate("abs(-3)").description, "7")
        for source in [#"\sqrt{4}"#, "√4", "builtin(sqrt,4)"] {
            XCTAssertEqual(try engine.parse(source), .call("builtin", [.symbol("sqrt"), .number(4)]))
            XCTAssertEqual(try engine.evaluate(source).description, "2")
        }
        XCTAssertEqual(try engine.evaluateReal(#"\sqrt[3]{8}"#), 2)
        XCTAssertEqual(try engine.evaluate("|-3|").description, "3")
        let matrix = try engine.evaluate(#"\begin{bmatrix}1&2\end{bmatrix}"#)
        guard case .matrix(let value) = matrix else { return XCTFail("A matrix glyph must retain the standard matrix operation") }
        XCTAssertEqual(value.values, [[.integer(1), .integer(2)]])
        XCTAssertEqual(try engine.evaluate(#"\operatorname{sqrt}\left(4\right)"#).description, "5")
    }

    func testFunctionBodiesReserveAllOverridesBeforeNormalizingNotation() throws {
        var engine = MathEngine()
        try engine.defineAll([
            .init(name: "f", parameters: ["t"], expression: #"\sqrt{t}+sqrt(t)"#),
            .init(name: "sqrt", parameters: ["t"], expression: #"\sqrt{t}+1"#)
        ])
        XCTAssertEqual(try engine.evaluate("sqrt(9)").description, "4")
        XCTAssertEqual(try engine.evaluate("f(9)").description, "7")
        XCTAssertEqual(try engine.evaluate("builtin(sqrt,9)").description, "3")
    }

    func testNativeFunctionOverridesUseTheSameNotationContext() throws {
        var engine = MathEngine()
        let names = engine.functionNames
        engine.registerFunction(name: "sqrt") { values in .real(try values[0].requireReal() + 100) }
        XCTAssertEqual(engine.functionNames, names, "A union of names alone cannot detect this context change")
        XCTAssertEqual(engine.customFunctionNames, ["sqrt"])
        XCTAssertEqual(try engine.evaluateReal("sqrt(4)"), 104)
        XCTAssertEqual(try engine.evaluateReal(#"\sqrt{4}"#), 2)
    }

    func testUnshadowedNotationKeepsExistingASTAndSourceDiagnostics() throws {
        let parser = MathParser()
        XCTAssertEqual(try parser.parse(#"\sqrt{4}"#), try parser.parse("sqrt(4)"))
        XCTAssertEqual(try parser.parse(#"\sqrt[3]{8}"#), try parser.parse("root(8,3)"))
        XCTAssertEqual(try parser.parse("√4"), try parser.parse("sqrt(4)"))
        XCTAssertEqual(try parser.parse("|-3|"), try parser.parse("abs(-3)"))
        let source = #"\sqrt{1+}"#
        XCTAssertThrowsError(try MathParser(customFunctions: ["sqrt"]).parse(source)) { error in
            guard case MathError.syntax(_, let span) = error else { return XCTFail("Expected an original-source syntax diagnostic") }
            XCTAssertGreaterThanOrEqual(span.start, 0)
            XCTAssertLessThanOrEqual(span.end, source.utf8.count)
        }
    }
}
