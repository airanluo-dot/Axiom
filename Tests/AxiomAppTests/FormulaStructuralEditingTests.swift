import Foundation
import XCTest
import AxiomMath
@testable import AxiomApp

final class FormulaStructuralEditingTests: XCTestCase {
    func testMixedNotationPreservesTheSharedParserAST() throws {
        let parser = MathParser()
        let inputs = ["2+1/3", "1/2+3", "1/2/3", "1/2x", "2x^2", "-2^2", "(-2)^2", "2^-3^2",
                      "2^(3^2)", "(2^3)^2", "2*(3+4)", "1e-3+2e+2", "sin(x/2)", "f(x)^2", "f(x/2)",
                      "0<x/2<1", "x^2{x>0}", "[1/2,3]", "(cos(t),sin(t))",
                      #"\frac{1+\sqrt{9}}{2}+x^{3}"#, #"\sqrt[3]{8}"#]
        for input in inputs {
            let original = try parser.parse(input)
            let presentation = FormulaTree.fromSource(input)
            let rendered = try parser.parse(presentation.source)
            XCTAssertEqual(rendered, original, "Layout changed the meaning of \(input)")
        }
        let fraction = FormulaTree.fromSource(#"\frac{1+\sqrt{9}}{2}"#)
        XCTAssertEqual(fraction.kind, .fraction)
        XCTAssertTrue(fraction.children[0].source.contains("sqrt"))
        XCTAssertEqual(FormulaTree.fromSource(#"\sqrt[3]{8}"#).kind, .indexedRoot)
    }

    func testTypedMatrixAndPiecewiseLaTeXBecomeEditableStructures() throws {
        let matrix = FormulaTree.fromSource(#"\begin{bmatrix}1 & \frac{2}{3} \\ 4 & 5\end{bmatrix}"#)
        XCTAssertEqual(matrix.kind, .matrix)
        XCTAssertEqual(matrix.children.count, 2)
        XCTAssertEqual(matrix.children[0].children.count, 2)
        XCTAssertEqual(matrix.children[0].children[1].kind, .fraction)
        XCTAssertNotNil(try MathEngine().evaluate(matrix.source).matrixValue)
        XCTAssertEqual(FormulaTree.fromSource("[[1,2],[3,4]]").kind, .atom)
        let cases = FormulaTree.fromSource(#"\begin{cases}x^2 & x<0 \\ x+1 & \text{otherwise}\end{cases}"#)
        XCTAssertEqual(cases.kind, .cases)
        XCTAssertEqual(cases.children.last?.children.count, 1)
        XCTAssertEqual(try MathEngine().evaluateReal(cases.source, variables: ["x": -2]), 4)
        XCTAssertEqual(try MathEngine().evaluateReal(cases.source, variables: ["x": 2]), 3)
    }

    func testTemplateInsertionUsesOnlyTheActualUTF16Selection() throws {
        var tree = FormulaTree.atom("3*(1+2)+7")
        let originalID = tree.id
        let target = try tree.insertTemplate(.fraction, at: FormulaTextSelection(id: originalID, range: NSRange(location: 3, length: 3)))
        XCTAssertEqual(tree.kind, .row)
        XCTAssertEqual(tree.children[0].text, "3*(")
        XCTAssertEqual(tree.children[1].children[0].text, "1+2")
        XCTAssertEqual(tree.children[2].text, ")+7")
        XCTAssertEqual(tree.node(id: target.id)?.text, "")
        XCTAssertTrue(tree.replace(id: target.id, with: .atom("2")))
        XCTAssertEqual(try MathEngine().evaluateReal(tree.source), 11.5)

        var insertion = FormulaTree.atom("12+34")
        let selection = FormulaTextSelection(id: insertion.id, range: NSRange(location: 3, length: 0))
        _ = try insertion.insertTemplate(.root, at: selection)
        XCTAssertEqual(insertion.children[0].text, "12+")
        XCTAssertEqual(insertion.children[1].children[0].text, "")
        XCTAssertEqual(insertion.children[2].text, "34")
    }

    func testUnicodeEditsRefuseSplitSurrogatesAndComposedCharacters() throws {
        var tree = FormulaTree.atom("a😀e\u{301}b")
        let untouched = tree
        XCTAssertThrowsError(try tree.insertTemplate(.root, at: FormulaTextSelection(id: tree.id, range: NSRange(location: 2, length: 0))))
        XCTAssertEqual(tree, untouched)
        XCTAssertThrowsError(try tree.insertTemplate(.root, at: FormulaTextSelection(id: tree.id, range: NSRange(location: 4, length: 0))))
        XCTAssertEqual(tree, untouched)
        _ = try tree.insertTemplate(.root, at: FormulaTextSelection(id: tree.id, range: NSRange(location: 1, length: 2)))
        XCTAssertEqual(tree.children[0].source, "a")
        XCTAssertEqual(tree.children[1].children[0].text, "😀")
        XCTAssertEqual(tree.children[2].text, "e\u{301}b")
    }

    func testGridEditsUseFocusedCellAndRetainUnchangedIdentities() throws {
        var tree = FormulaTree.fromSource("matrix([[1,2],[3,4]])")
        let gridID = tree.id
        let a = tree.children[0].children[0].id, b = tree.children[0].children[1].id
        let c = tree.children[1].children[0].id, d = tree.children[1].children[1].id
        let added = try tree.editGrid(.columnBefore, nodeID: gridID, focusedAtom: d)
        XCTAssertEqual(tree.children.map { $0.children.count }, [3, 3])
        XCTAssertEqual(tree.children[0].children[0].id, a)
        XCTAssertEqual(tree.children[0].children[2].id, b)
        XCTAssertEqual(tree.children[1].children[0].id, c)
        XCTAssertEqual(tree.children[1].children[2].id, d)
        XCTAssertEqual(tree.children[1].children[1].id, added.id)
        _ = try tree.editGrid(.deleteColumn, nodeID: gridID, focusedAtom: added.id)
        XCTAssertEqual(tree.atomIDs, [a, b, c, d])
        let inserted = try tree.editGrid(.rowBefore, nodeID: gridID, focusedAtom: c)
        XCTAssertEqual(tree.children.count, 3)
        XCTAssertEqual(tree.children[1].children[0].id, inserted.id)
        _ = try tree.editGrid(.deleteRow, nodeID: gridID, focusedAtom: inserted.id)
        XCTAssertEqual(tree.atomIDs, [a, b, c, d])
    }

    func testGridDeletionAndOtherwiseAreAtomicAndValid() throws {
        var single = FormulaTree.fromSource("matrix([[3]])")
        let original = single
        XCTAssertThrowsError(try single.editGrid(.deleteRow, nodeID: single.id, focusedAtom: single.firstAtomID))
        XCTAssertThrowsError(try single.editGrid(.deleteColumn, nodeID: single.id, focusedAtom: single.firstAtomID))
        XCTAssertEqual(single, original)
        var pieces = FormulaTree.fromSource("{x<0:-x,x>=0:x}")
        let otherwise = try pieces.editGrid(.otherwise, nodeID: pieces.id, focusedAtom: pieces.firstAtomID)
        // Ordinary input changes the existing $node.text binding in the UI.
        // Replacing it with .atom("7") would instead create a different node
        // and intentionally invalidate the old structural selection ID.
        var editedCell = try XCTUnwrap(pieces.node(id: otherwise.id))
        editedCell.text = "7"
        XCTAssertTrue(pieces.replace(id: otherwise.id, with: editedCell))
        XCTAssertEqual(pieces.node(id: otherwise.id)?.text, "7")
        XCTAssertEqual(pieces.children.last?.children.first?.id, otherwise.id)
        XCTAssertEqual(pieces.children.last?.children.count, 1)
        let before = pieces
        XCTAssertThrowsError(try pieces.editGrid(.otherwise, nodeID: pieces.id, focusedAtom: otherwise.id))
        XCTAssertEqual(pieces, before)
        _ = try pieces.editGrid(.rowAfter, nodeID: pieces.id, focusedAtom: otherwise.id)
        XCTAssertEqual(pieces.children.last?.children.first?.id, otherwise.id)
        XCTAssertEqual(pieces.children[2].children.count, 2)
    }

    func testMathMLPasteAndCopyUseRegisteredFunctionsAndPreserveExactRationals() throws {
        let xml = "<math><mfrac><mn>1</mn><mn>3</mn></mfrac></math>"
        let source = try FormulaClipboard.importedSource(xml)
        XCTAssertEqual(try MathEngine().evaluate(source).description, "1/3")
        let copied = try FormulaClipboard.exported(source, format: .mathML)
        let recovered = try FormulaClipboard.importedSource(copied, format: .mathML)
        XCTAssertEqual(try MathEngine().evaluate(recovered).description, "1/3")
        let custom = "<math><apply><ci>myFunction</ci><ci>x</ci></apply></math>"
        XCTAssertThrowsError(try FormulaClipboard.importedSource(custom, format: .mathML))
        let registered = MathEngine.builtinFunctionNames.union(["myFunction"])
        let customSource = try FormulaClipboard.importedSource(custom, knownFunctions: registered)
        let customRoundTrip = try FormulaClipboard.exported(customSource, format: .mathML, knownFunctions: registered)
        XCTAssertTrue(customRoundTrip.contains("myFunction"))
        XCTAssertThrowsError(try FormulaClipboard.importedSource("<!DOCTYPE math><math><mi>x</mi></math>", format: .mathML))
        XCTAssertThrowsError(try FormulaClipboard.importedSource("<math><mfrac><mn>1</mn></mfrac></math>"))
    }

    func testClipboardPasteInsertsAWholeEditableMatrixAtTheCaret() throws {
        let source = try FormulaClipboard.importedSource(#"$$\begin{bmatrix}1 & 2 \\ 3 & 4\end{bmatrix}$$"#)
        let matrix = FormulaTree.fromSource(source)
        var tree = FormulaTree.atom("2+")
        let target = try tree.insert(matrix, at: FormulaTextSelection(id: tree.id, range: NSRange(location: 2, length: 0)))
        XCTAssertEqual(tree.children[1].kind, .matrix)
        XCTAssertEqual(tree.node(id: target.id)?.text, "")
        XCTAssertEqual(tree.children[0].text, "2+")
        XCTAssertEqual(tree.children[1].children[1].children[0].text, "3")
    }

    func testSelectionAndInsertionEdgesRespectStructures() throws {
        let fraction = FormulaTree.fromSource("1/2")
        let presentation = fraction.withInsertionEdges
        let numerator = fraction.children[0].firstAtomID!, denominator = fraction.children[1].firstAtomID!
        XCTAssertEqual(presentation.commonStructure(numerator, denominator), fraction.id)
        XCTAssertEqual(presentation.enclosingStructure(of: numerator), fraction.id)
        XCTAssertEqual(presentation.enclosingStructure(of: fraction.id), presentation.id)
        let next = try XCTUnwrap(presentation.navigationTarget(from: denominator, direction: .right, caretOffset: 1))
        XCTAssertEqual(next.id, presentation.children.last?.id)
        XCTAssertEqual(presentation.source, fraction.source)
        var selected = presentation
        let target = try selected.insert(.atom("x+1"), at: nil, replacing: fraction.id)
        XCTAssertEqual(selected.source, "x+1")
        XCTAssertEqual(selected.node(id: target.id)?.text, "x+1")
    }
}
