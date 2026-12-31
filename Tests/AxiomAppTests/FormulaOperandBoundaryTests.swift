import Foundation
import XCTest
import AxiomMath
@testable import AxiomApp

final class FormulaOperandBoundaryTests: XCTestCase {
    func testNestedInsertionEdgeRemainsEditableWithoutRetargetingCalls() throws {
        var tree = FormulaTree.fromSource("sqrt(9)").withInsertionEdges
        let id = try XCTUnwrap(tree.firstAtomID)
        var left = try XCTUnwrap(tree.node(id: id))
        for (prefix, expected) in [("α_2", "α_2*sqrt(9)"), ("g'", "g'*sqrt(9)"),
                                   ("a+", "a+sqrt(9)"), ("a*", "a*sqrt(9)"), ("", "sqrt(9)")] {
            left.text = prefix
            XCTAssertTrue(tree.replace(id: id, with: left))
            XCTAssertEqual(tree.source, expected)
            XCTAssertEqual(tree.firstAtomID, id)
        }
        var inner = FormulaTree.fromSource("sqrt(16)+1").withInsertionEdges
        let destination = try XCTUnwrap(inner.firstAtomID)
        _ = try inner.insert(.atom("x"), at: .init(id: destination, range: NSRange(location: 0, length: 0)))
        XCTAssertEqual(inner.source, "x*sqrt(16)+1")
    }

    func testParenthesizedStructuralOperandsDoNotCaptureAUserCall() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["x"], expression: "100")
        for source in ["1/2", "3^2"] {
            var tree = FormulaTree.atom("f ")
            let selection = FormulaTextSelection(id: tree.id, range: NSRange(location: 2, length: 0))
            _ = try tree.insert(.fromSource(source), at: selection)
            XCTAssertEqual(try engine.parse(tree.source), try engine.parse("f*(" + source + ")"))
        }
        let written = "f(sqrt(4))"
        let original = FormulaTree.fromSource(written, knownFunctions: engine.functionNames,
                                              customFunctions: engine.customFunctionNames)
        XCTAssertEqual(try engine.evaluate(original.source), .integer(100))
    }

    func testWordOperatorsAndPlainNameEditsKeepTheirTokenBoundaries() throws {
        for prefix in ["not", "not ", "0 or ", "1 and"] {
            var tree = FormulaTree.atom(prefix)
            _ = try tree.insert(.fromSource("sqrt(1)"), at: .init(id: tree.id,
                range: NSRange(location: prefix.utf16.count, length: 0)))
            XCTAssertEqual(try MathEngine().parse(tree.source), try MathEngine().parse(prefix + " sqrt(1)"))
        }
        var name = FormulaTree.atom("β")
        _ = try name.insert(.atom("_2"), at: .init(id: name.id, range: NSRange(location: 1, length: 0)))
        XCTAssertEqual(name.source, "β_2")
    }
}
