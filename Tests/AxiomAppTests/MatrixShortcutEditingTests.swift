import Foundation
import XCTest
import AxiomMath
@testable import AxiomApp

final class MatrixShortcutEditingTests: XCTestCase {
    func testExplicitMatrixCommandExpandsOnlyTheRequestedTextAndFocusesFirstCell() throws {
        var engine = MathEngine()
        try engine.define(name: "matrix", parameters: ["x"], expression: "99")
        for (spelling, width) in [("matrix", 2), ("#24", 4)] {
            var tree = FormulaTree.atom("A=" + spelling)
            let selection = FormulaTextSelection(id: tree.id, range: NSRange(location: tree.text.utf16.count, length: 0))
            let expansion = try XCTUnwrap(tree.matrixShortcut(at: selection))
            XCTAssertEqual(expansion.selection.range, NSRange(location: 2, length: spelling.utf16.count))
            let target = try tree.insertTemplate(.matrix, at: selection, customFunctions: engine.customFunctionNames)
            let grid = try XCTUnwrap(tree.children.first { $0.kind == .matrix })
            XCTAssertEqual(grid.children.map { $0.children.count }, [width, width])
            XCTAssertTrue(grid.isBuiltinCall)
            XCTAssertEqual(grid.firstAtomID, target.id)
            XCTAssertEqual(target.caret, .selectAll)
            XCTAssertTrue(grid.atomIDs.allSatisfy { grid.node(id: $0)?.text == "0" })
            XCTAssertTrue(tree.source.hasPrefix("A="))
            XCTAssertEqual(try engine.evaluate(grid.source), .matrix(try MathMatrix.zeros(rows: 2, columns: width)))
            XCTAssertTrue(tree.replace(id: target.id, with: .atom("2/3")))
            let edited = try engine.evaluate(String(tree.source.dropFirst(2))).requireMatrix()
            XCTAssertEqual(edited[0, 0], .exact(try Rational(2, 3)))
            XCTAssertEqual(edited[1, width - 1], .integer(0))
        }
    }

    func testShortcutRenderingPreservesMeaningAndNeverFillsUnfinishedGrids() throws {
        let engine = MathEngine()
        let grid = FormulaTree.fromSource("#32")
        XCTAssertEqual(grid.kind, .matrix)
        XCTAssertEqual(grid.children.map { $0.children.count }, [2, 2, 2])
        XCTAssertEqual(try engine.parse(grid.source), try engine.parse("#32"))
        XCTAssertEqual(FormulaTree.fromSource("matrix").kind, .atom)
        let blank = FormulaTree.template(.matrix)
        XCTAssertNotNil(blank.firstEmptyAtomID)
        XCTAssertThrowsError(try engine.evaluate(blank.source))
        for source in ["prematrix", "a_matrix", "matrix(1,2)", "#20", "#2", "#240", "α#23"] {
            let tree = FormulaTree.atom(source)
            XCTAssertNil(tree.matrixShortcut(at: .init(id: tree.id, range: NSRange(location: source.utf16.count, length: 0))), source)
        }
        let call = FormulaTree.atom("matrix (1,2)")
        XCTAssertNil(call.matrixShortcut(at: .init(id: call.id, range: NSRange(location: 6, length: 0))))
        let fractional = FormulaTree.atom("#12.3")
        XCTAssertNil(fractional.matrixShortcut(at: .init(id: fractional.id, range: NSRange(location: 3, length: 0))))
        let composed = FormulaTree.atom("😀+#23")
        XCTAssertNil(composed.matrixShortcut(at: .init(id: composed.id, range: NSRange(location: 1, length: 3))))
    }

    func testSelectedShortcutKeepsSiblingOperandsAndGridNavigation() throws {
        var tree = FormulaTree.atom("2*#23+zeros(2,3)")
        let target = try tree.insertTemplate(.matrix, at: .init(id: tree.id, range: NSRange(location: 2, length: 3)))
        XCTAssertTrue(tree.source.hasPrefix("2*"))
        XCTAssertTrue(tree.source.hasSuffix("+zeros(2,3)"))
        XCTAssertEqual(try MathEngine().evaluate(tree.source), .matrix(try MathMatrix.zeros(rows: 2, columns: 3)))
        let grid = try XCTUnwrap(tree.children.first { $0.kind == .matrix })
        XCTAssertEqual(grid.navigationTarget(from: target.id, direction: .next, caretOffset: 0)?.id, grid.children[0].children[1].id)
        XCTAssertEqual(grid.navigationTarget(from: target.id, direction: .next, caretOffset: 0)?.caret, .selectAll)
        XCTAssertEqual(grid.navigationTarget(from: target.id, direction: .right, caretOffset: 1)?.caret, .start)
        XCTAssertEqual(grid.navigationTarget(from: grid.children[0].children[1].id, direction: .previous, caretOffset: 0)?.caret, .selectAll)
        XCTAssertEqual(grid.navigationTarget(from: target.id, direction: .down, caretOffset: 0)?.id, grid.children[1].children[0].id)
    }
}

#if os(macOS)
import AppKit
import Testing

@Test @MainActor func nativeMatrixShortcutTabUsesCommittedTextAndLeavesIdentifiersAlone() {
    _ = NSApplication.shared
    let controller = FormulaKeyboardController()
    let field = NativeFormulaTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 48))
    field.configure(fontSize: 22)
    let token = FormulaTree.atom("#24")
    controller.configure(token)
    controller.register(field, id: token.id)
    field.applyModelText(token.text)
    field.setSelectedRange(NSRange(location: 3, length: 0))
    var inserted: [FormulaTree.Kind] = []
    controller.insertTemplate = { kind, _, _ in inserted.append(kind) }
    controller.setComposing(true, id: token.id)
    #expect(!controller.navigate(from: token.id, direction: .next, caretOffset: 3))
    controller.setComposing(false, id: token.id)
    #expect(controller.navigate(from: token.id, direction: .next, caretOffset: 3))
    #expect(inserted == [.matrix])
    var variable = token
    variable.text = "matrix"
    controller.configure(variable)
    field.applyModelText(variable.text)
    field.setSelectedRange(NSRange(location: 6, length: 0))
    #expect(!controller.navigate(from: token.id, direction: .next, caretOffset: 6))
    #expect(inserted == [.matrix])
    field.applyModelText("0")
    controller.focus(.init(id: token.id, caret: .selectAll))
    #expect(field.selectedRange() == NSRange(location: 0, length: 1))
    controller.unregister(field, id: token.id)
}
#endif
