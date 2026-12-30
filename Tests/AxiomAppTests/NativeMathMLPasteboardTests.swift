#if os(macOS)
import AppKit
import Foundation
import Testing
import AxiomMath
@testable import AxiomApp

@Test @MainActor func nativeXMLOnlyNamespacedMathMLReachesTheSharedImporter() throws {
    _ = NSApplication.shared
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.clearContents() }
    let xml = "<m:math xmlns:m=\"http://www.w3.org/1998/Math/MathML\"><m:mfrac><m:mn>1</m:mn><m:mn>2</m:mn></m:mfrac></m:math>"
    #expect(pasteboard.setData(Data(xml.utf8), forType: FormulaClipboard.xmlType))
    #expect(pasteboard.string(forType: .string) == nil)
    let view = NativeFormulaTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 80))
    view.configure(fontSize: 20)
    #expect(view.readablePasteboardTypes.contains(FormulaClipboard.xmlType))
    var imported: String?
    var failure: Error?
    view.onPasteFormula = { text, format, _ in
        #expect(text == xml && format == .mathML)
        do { imported = try FormulaClipboard.importedSource(text, format: format) }
        catch { failure = error }
        return true
    }
    #expect(view.readSelection(from: pasteboard, type: FormulaClipboard.xmlType))
    #expect(failure == nil)
    let source = try #require(imported)
    let value = try MathEngine().evaluate(source)
    #expect(value.description == "1/2")
}

@Test @MainActor func nativeXMLPasteKeepsStrictMathMLValidationAndPlainTextPriority() throws {
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.clearContents() }
    let invalidInputs = ["<note><value>2</value></note>",
        "<!DOCTYPE math [<!ENTITY value '2'>]><math><mn>&value;</mn></math>"]
    for xml in invalidInputs {
        pasteboard.clearContents()
        #expect(pasteboard.setString(xml, forType: FormulaClipboard.xmlType))
        let input = try #require(FormulaClipboard.input(from: pasteboard))
        #expect(input.format == .mathML)
        #expect(throws: (any Error).self) {
            try FormulaClipboard.importedSource(input.text, format: input.format)
        }
    }
    // An XML flavor must not replace the existing plain-text choice when no
    // explicit MathML flavor was supplied by the producer.
    #expect(pasteboard.setString("x+1", forType: .string))
    let text = try #require(FormulaClipboard.input(from: pasteboard))
    #expect(text.text == "x+1" && text.format == nil)
}
#endif
