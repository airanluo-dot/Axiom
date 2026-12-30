import XCTest
@testable import AxiomMath

final class TeXArrayInputTests: XCTestCase {
    // Exact raw model output, including spaces and grouping. The independent
    // reference is the original printed piecewise function, not edited OCR text.
    private let recognizedCases = #"\left\{ \begin{array} { l l } { - \left( x \right) } & { \left( x < 0 \right) } \\ { x } & { \left( x \geq 0 \right) } \end{array} \right."#

    func testOriginalPrintedOutputsPreserveExactStructureAndValues() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.parse(#"\frac { 1 } { 2 }"#), .binary("/", .number(1), .number(2)))
        XCTAssertEqual(try engine.evaluate(#"\frac { 1 } { 2 }"#).description, "1/2")
        XCTAssertEqual(try engine.parse(#"\sqrt [ 3 ] { 8 }"#), .call("root", [.number(8), .number(3)]))
        XCTAssertEqual(try engine.evaluateReal(#"\sqrt [ 3 ] { 8 }"#), 2)
        let matrix = try engine.evaluate(#"\begin{bmatrix} 1 & 2 \\ 3 & 4 \end{bmatrix}"#)
        guard case .matrix(let values) = matrix else { return XCTFail("Expected the printed 2 × 2 matrix") }
        XCTAssertEqual(values.values, [[.integer(1), .integer(2)], [.integer(3), .integer(4)]])
        let x = MathExpression.symbol("x")
        XCTAssertEqual(try engine.parse(recognizedCases), .piecewise([
            (.binary("<", x, .number(0)), .unary("-", x)),
            (.binary(">=", x, .number(0)), x)
        ], otherwise: nil))
        for value in [-2.0, 0, 3] {
            XCTAssertEqual(try engine.evaluateReal(recognizedCases, variables: ["x": value]), abs(value))
        }
    }

    func testSpacedRootNotationKeepsBuiltinAndInnerUserFunctionBindings() throws {
        var engine = MathEngine()
        try engine.defineAll([
            .init(name: "root", parameters: ["t", "n"], expression: "t+n"),
            .init(name: "sqrt", parameters: ["t"], expression: "t+1")
        ])
        XCTAssertEqual(try engine.evaluateReal("root(8,3)"), 11)
        XCTAssertEqual(try engine.evaluateReal("sqrt(7)"), 8)
        for source in [#"\sqrt [ 3 ] { sqrt(7) }"#, "\\sqrt\n\t[3]\n{sqrt(7)}"] {
            XCTAssertEqual(try engine.parse(source), .call("builtin", [
                .symbol("root"), .call("sqrt", [.number(7)]), .number(3)
            ]))
            XCTAssertEqual(try engine.evaluateReal(source), 2)
        }
        XCTAssertEqual(try engine.evaluateReal(#"\sqrt  {4}"#), 2)
        XCTAssertEqual(try engine.evaluateReal(#"\sqrt [ 3 ] { \sqrt { 64 } }"#), 2)
    }

    func testBracedArraysPreserveLazyBranchesAndMissingDomain() throws {
        let engine = MathEngine()
        let source = #"\left\{\begin{array}{|l|r|}{1/x}&{x\ne0}\\{0}&{\text{otherwise}}\end{array}\right."#
        XCTAssertEqual(try engine.evaluateReal(source, variables: ["x": 0]), 0)
        XCTAssertEqual(try engine.evaluateReal(source, variables: ["x": 2]), 0.5)
        XCTAssertEqual(try engine.evaluateReal(source, variables: ["x": -2]), -0.5)
        let restricted = #"\left\{\begin{array}{cc}\sqrt{x}&x>0\end{array}\right."#
        XCTAssertEqual(try engine.evaluateReal(restricted, variables: ["x": 4]), 2)
        XCTAssertThrowsError(try engine.evaluate(restricted, variables: ["x": 0]))
        XCTAssertThrowsError(try engine.evaluate(restricted, variables: ["x": -1]))
        let separatedWords = #"\left\{\begin{array}{ll}7&other wise\end{array}\right."#
        guard case .piecewise(let branches, let otherwise) = try engine.parse(separatedWords) else {
            return XCTFail("Expected a conditional piecewise expression")
        }
        XCTAssertEqual(branches.count, 1); XCTAssertNil(otherwise)
        XCTAssertThrowsError(try engine.evaluate(separatedWords, variables: ["other": 1, "wise": 1]),
                             "Separated identifiers must not become an unconditional otherwise branch")
        // Ordinary Axiom braces retain their original piecewise semantics.
        XCTAssertEqual(try engine.evaluate("{x=0:0,1/x}", variables: ["x": 0]).description, "0")
    }

    func testNestedEnvironmentsOwnTheirRowsAndColumns() throws {
        var engine = MathEngine()
        try engine.define(name: "matrix", parameters: ["values"], expression: "99")
        let source = #"\left\{\begin{array}{ll}{\begin{bmatrix}1&2\\3&4\end{bmatrix}}&x>0\\{\begin{bmatrix}5&6\\7&8\end{bmatrix}}&\text{otherwise}\end{array}\right."#
        for (x, reference) in [(1.0, [[1, 2], [3, 4]]), (-1.0, [[5, 6], [7, 8]])] {
            guard case .matrix(let value) = try engine.evaluate(source, variables: ["x": x]) else {
                return XCTFail("The matrix notation must not call the user's matrix function")
            }
            XCTAssertEqual(value.values, reference.map { $0.map { MathValue.integer(Int64($0)) } })
        }
        let nested = #"\left\{\begin{array}{ll}{\left\{\begin{array}{ll}x&x>0\\-x&\text{otherwise}\end{array}\right.}&x\ne0\\0&\text{otherwise}\end{array}\right."#
        for x in [-2.0, 0, 3] { XCTAssertEqual(try engine.evaluateReal(nested, variables: ["x": x]), abs(x)) }
    }

    func testAmbiguousAndMalformedTablesAreRejected() {
        let invalid = [
            #"\begin{array}{ll}x&x>0\end{array}"#,
            #"\left\{\begin{array}{lll}x&x>0&1\end{array}\right."#,
            #"\left\{\begin{array}{ll}x&x>0&1\end{array}\right."#,
            #"\left\{\begin{array}{ll}x\end{array}\right."#,
            #"\left\{\begin{array}{ll}x&\end{array}\right."#,
            #"\left\{\begin{array}{ll}x&x>0\end{array}"#,
            #"\left\{\begin{array}{ll}x&x>0\end{array}\right)"#,
            #"\left\{\begin{array}{ll}x&x>0\end{cases}\right."#,
            #"\left\{\begin{array}{ll}0&\text{otherwise}\\x&x>0\end{array}\right."#,
            #"\left\{\begin{array}{ll}\end{array}\right."#
        ]
        for source in invalid { XCTAssertThrowsError(try MathParser().parse(source), source) }
    }

    func testArrayDiagnosticsKeepOriginalUTF8OffsetsAndNestingBudget() throws {
        let source = #"π+\left\{\begin{array}{ll}{@}&x>0\\0&\text{otherwise}\end{array}\right."#
        let offset = try XCTUnwrap(Array(source.utf8).firstIndex(of: 64))
        XCTAssertThrowsError(try MathParser().parse(source)) { error in
            guard case MathError.syntax(_, let span) = error else { return XCTFail("Expected an original-source syntax error") }
            XCTAssertEqual(span.start, offset); XCTAssertEqual(span.end, offset + 1)
        }
        let deeplyNested = String(repeating: #"\left\{\begin{array}{ll}"#, count: 130)
            + "1" + String(repeating: #"&true\end{array}\right."#, count: 130)
        XCTAssertThrowsError(try MathParser().parse(deeplyNested)) { error in
            guard case MathError.resourceLimit = error else { return XCTFail("Expected the existing formula nesting budget") }
        }
    }
}
