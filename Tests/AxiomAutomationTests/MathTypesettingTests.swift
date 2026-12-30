import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation
#if os(macOS)
import PDFKit
import CoreGraphics
import ImageIO
#endif

private struct TypesettingFunction: MathFunctionModule {
    let identifier = "test.typesetting"
    func install(into engine: inout MathEngine) throws {
        engine.registerFunction(name: "custom") { arguments in
            guard arguments.count == 1 else { throw MathError.functionArity("custom", expected: "1", actual: arguments.count) }
            return .real(try arguments[0].requireReal() + 10)
        }
    }
}

final class MathTypesettingTests: XCTestCase {
    func testLatexPowerBasesKeepVisibleMathematicalGrouping() throws {
        let parser = MathParser()
        let engine = MathEngine()
        for source in ["(-2)^2", "(-2/3)^2", "(2^3)^2", "2^(3^2)", "(-x)^2", "(x^y)^z"] {
            let expression = try parser.parse(source)
            let latex = MathMarkup.latex(expression)
            XCTAssertEqual(try parser.parse(latex), expression, "LaTeX changes \(source): \(latex)")
            XCTAssertEqual(try engine.evaluateReal(latex, variables: ["x": 2, "y": 3, "z": 2]),
                           try engine.evaluateReal(source, variables: ["x": 2, "y": 3, "z": 2]))
        }
        let exactNegativeBase = MathExpression.binary("^", .number(Rational(-2)), .number(Rational(2)))
        XCTAssertEqual(MathMarkup.latex(exactNegativeBase), #"\left(-2\right)^{2}"#)
        XCTAssertEqual(try engine.evaluateReal(MathMarkup.latex(exactNegativeBase)), 4)
        let nested = MathMarkup.latex(try parser.parse("(x^y)^z"))
        XCTAssertTrue(nested.hasPrefix(#"\left("#), "Nested powers need visible parentheses, not only TeX braces")
    }

    func testLatexIndexedRootsRetainRadicandAndIndex() throws {
        let parser = MathParser()
        for source in ["root(8,3)", "root(-8,3)", "root(1/16,4)", "root(x+1,n)"] {
            let expression = try parser.parse(source)
            let latex = MathMarkup.latex(expression)
            XCTAssertTrue(latex.hasPrefix(#"\sqrt["#))
            XCTAssertEqual(try parser.parse(latex), expression)
        }
        XCTAssertEqual(try MathEngine().evaluateReal(MathMarkup.latex(try parser.parse("nthroot(32,5)"))), 2)
    }

    func testFormulaPreparationUsesDocumentAndModuleFunctionSignatures() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=t^2")])
        let context = MathTypesettingContext(document: document, mathModules: [TypesettingFunction()])
        let expected: MathExpression = .binary("+", .call("f", [.symbol("x")]), .call("custom", [.symbol("x")]))
        XCTAssertEqual(try context.expression("f(x)+custom(x)"), expected)
        switch try context.value("custom(f(3))") {
        case .mathematical(let value): XCTAssertEqual(value.realValue, 19)
        case .decimal: XCTFail("Expected the ordinary shared engine result")
        }

        let disabled = MathBlock(source: "g(t)=g(t-1)", enabled: false)
        let disabledContext = MathTypesettingContext(document: WorkspaceDocument(blocks: [disabled]))
        let declaration = try disabledContext.expression(disabled.source)
        guard case .binary("=", .call("g", _), .call("g", _)) = declaration else {
            return XCTFail("A disabled declaration must retain its own function signature")
        }
    }

    func testInvalidContextCannotSilentlyReinterpretFunctionApplication() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=t^2"), MathBlock(source: "g(t)=1+")])
        let context = MathTypesettingContext(document: document)
        XCTAssertThrowsError(try context.expression("f(x)"))
    }

    func testDynamicNoteValuesPreserveExactMatrixAndRequestedDecimalPrecision() throws {
        let context = MathTypesettingContext(document: WorkspaceDocument(blocks: [MathBlock(source: "a=1/3")]))
        switch try context.value("a+1/6") {
        case .mathematical(let value): XCTAssertEqual(value, .exact(try Rational(1, 2)))
        case .decimal: XCTFail("An exact rational was unexpectedly converted to a decimal")
        }
        switch try context.value("matrix([[1,2],[3,4]])^2") {
        case .mathematical(let value):
            let expected = try MathMatrix([[.integer(7), .integer(10)], [.integer(15), .integer(22)]])
            XCTAssertEqual(value, .matrix(expected))
        case .decimal: XCTFail("A matrix result must retain its typed shape")
        }
        var document = WorkspaceDocument()
        document.mode = .professional
        document.settings.precision = 40
        switch try MathTypesettingContext(document: document).value("1/3") {
        case .decimal(let value): XCTAssertEqual(value, "0." + String(repeating: "3", count: 40))
        case .mathematical: XCTFail("Professional note values must use the requested decimal precision")
        }
    }

    #if os(macOS)
    private func pdf(_ blocks: [MathBlock], title: String = "Formula fixture", evidenceName: String = #function) throws -> PDFDocument {
        let document = WorkspaceDocument(title: title, blocks: blocks)
        let data = try PlotRendering.rasterOrPDF(format: "pdf", document: document, expression: nil, bounds: .init())
        try NativePDFTestEvidence.record(data, name: evidenceName)
        return try XCTUnwrap(PDFDocument(data: data))
    }

    private func bounds(of text: String, in document: PDFDocument) throws -> CGRect {
        let selection = try XCTUnwrap(document.findString(text, withOptions: []).first, "Missing selectable PDF text: \(text)")
        let page = try XCTUnwrap(selection.pages.first)
        let lineBox = selection.bounds(for: page)
        // PDFSelection.bounds is a line highlight, not the actual glyph ink:
        // macOS 27 merges R and its lower 7 into one vertical highlight. Also,
        // page.string inserts line breaks that are absent from the glyph-index
        // sequence. Use the selection's horizontal interval and actual indexed
        // character geometry, never NSString offsets from extracted text.
        let glyphs = (0..<page.numberOfCharacters).map { page.characterBounds(at: $0) }.filter { box in
            box.width > 0 && box.height > 0 && !box.isNull && !box.isInfinite &&
            box.midX >= lineBox.minX - 0.25 && box.midX <= lineBox.maxX + 0.25 && box.intersects(lineBox)
        }
        // These geometry fixtures deliberately use separate ASCII glyphs.
        // Requiring the exact glyph count prevents an adjacent script or row
        // from making a wrong position look correct.
        XCTAssertEqual(glyphs.count, text.utf16.count, "Ambiguous glyph geometry for \(text): \(glyphs)")
        let first = try XCTUnwrap(glyphs.first, "No visible PDF glyph for \(text)")
        return glyphs.dropFirst().reduce(first) { $0.union($1) }
    }

    func testPDFPlacesFractionAndScriptsAtMathematicalPositions() throws {
        let document = try pdf([MathBlock(source: "P/Q"), MathBlock(source: "R_7^3"), MathBlock(source: "root(T,5)")])
        XCTAssertFalse(document.string?.contains("shown as source") ?? true)
        let numerator = try bounds(of: "P", in: document)
        let denominator = try bounds(of: "Q", in: document)
        XCTAssertGreaterThan(numerator.minY, denominator.maxY)
        XCTAssertEqual(numerator.midX, denominator.midX, accuracy: 4)
        let base = try bounds(of: "R", in: document)
        let subscriptBounds = try bounds(of: "7", in: document)
        let superscriptBounds = try bounds(of: "3", in: document)
        XCTAssertLessThan(subscriptBounds.midY, base.midY)
        XCTAssertGreaterThan(superscriptBounds.midY, base.midY)
        let rootIndex = try bounds(of: "5", in: document)
        let radicand = try bounds(of: "T", in: document)
        XCTAssertLessThan(rootIndex.midX, radicand.midX)
        XCTAssertGreaterThan(rootIndex.midY, radicand.midY)
    }

    func testPDFMatrixAndCasesUseRealRowsAndColumns() throws {
        let document = try pdf([MathBlock(source: "matrix([[11,12],[21,22]])"), MathBlock(source: "{x<0:31,x>=0:42}")])
        XCTAssertFalse(document.string?.contains("shown as source") ?? true)
        let first = try bounds(of: "11", in: document)
        let second = try bounds(of: "12", in: document)
        let lowerFirst = try bounds(of: "21", in: document)
        let lowerSecond = try bounds(of: "22", in: document)
        XCTAssertLessThan(first.maxX, second.minX)
        XCTAssertGreaterThan(first.minY, lowerFirst.maxY)
        XCTAssertEqual(first.midX, lowerFirst.midX, accuracy: 3)
        XCTAssertEqual(second.midX, lowerSecond.midX, accuracy: 3)
        let negativeCase = try bounds(of: "31", in: document)
        let positiveCase = try bounds(of: "42", in: document)
        XCTAssertGreaterThan(negativeCase.minY, positiveCase.maxY)
    }

    func testMathNotesPaginateAndRetainMalformedSourceAndSurroundingText() throws {
        let lines = (0..<48).map { "NOTE_ROW_\($0) $1/(\($0)+1)$ and $sqrt(x^2+1)$" }
        let source = "START_MATH_NOTE\n" + lines.joined(separator: "\n") + "\nBROKEN $1+$ END_MATH_NOTE"
        let document = try pdf([MathBlock(kind: .note, source: source)])
        XCTAssertGreaterThan(document.pageCount, 1)
        let text = try XCTUnwrap(document.string)
        for marker in ["START_MATH_NOTE", "NOTE_ROW_47", "$1+$", "END_MATH_NOTE", "shown as source"] {
            XCTAssertTrue(text.contains(marker), "Missing retained note content: \(marker)")
        }
        let workspace = WorkspaceDocument(blocks: [MathBlock(kind: .note, source: source)])
        XCTAssertThrowsError(try PlotRendering.rasterOrPDF(format: "png", document: workspace, expression: nil, bounds: .init()))
    }

    func testOversizedMatrixKeepsCompleteSourceWithVisibleDiagnostic() throws {
        let rows = (0..<110).map { "[row\($0)]" } + ["[LAST_MATRIX_ENTRY]"]
        let source = "matrix([" + rows.joined(separator: ", ") + "])"
        let document = try pdf([MathBlock(source: source), MathBlock(kind: .note, source: "AFTER_LARGE_FORMULA")])
        let text = try XCTUnwrap(document.string)
        XCTAssertTrue(text.contains("shown as source"))
        XCTAssertTrue(text.contains("LAST_MATRIX_ENTRY"))
        XCTAssertTrue(text.contains("AFTER_LARGE_FORMULA"))
    }

    func testLiteralPDFTextPreservesUnderscoresUnicodeAndLogicalOrder() throws {
        let original = "alpha_beta Γ_2 中文_公式 A_B_C"
        let document = try pdf([MathBlock(kind: .note, source: original)])
        let text = try XCTUnwrap(document.string)
        XCTAssertTrue(text.contains(original), "Visible Unicode source must remain extractable in the same logical order: \(text)")
        for token in ["alpha_beta", "Γ_2", "中文_公式", "A_B_C"] {
            XCTAssertEqual(document.findString(token, withOptions: []).count, 1, "Search must find one real occurrence of \(token)")
        }
    }

    func testPNGEncodesVectorTypesettingAndDynamicMatrixNote() throws {
        let note = MathBlock(kind: .note, source: "Before $sqrt(1/2)$ and $$matrix([[1,2],[3,4]])$$ after {{matrix([[2,1],[1,2]])^2}}.")
        let document = WorkspaceDocument(title: "Native formula PNG", blocks: [note])
        let data = try PlotRendering.rasterOrPDF(format: "png", document: document, expression: nil, bounds: .init())
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 1200)
        XCTAssertEqual(image.height, 900)
        let rendered = try pdf([note])
        XCTAssertFalse(rendered.string?.contains("shown as source") ?? true)
        XCTAssertTrue(rendered.string?.contains("Before") ?? false)
        XCTAssertTrue(rendered.string?.contains("after") ?? false)
    }
    #endif
}
