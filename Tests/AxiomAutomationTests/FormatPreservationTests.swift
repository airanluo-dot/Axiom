import XCTest
import AxiomMath
import AxiomDocument
import AxiomPlot
@testable import AxiomAutomation
#if canImport(PDFKit)
import PDFKit
#endif

final class FormatPreservationTests: XCTestCase {
    private func mixedDocument() -> WorkspaceDocument {
        WorkspaceDocument(title: "Axiom 中文 & source", blocks: [
            MathBlock(kind: .note, title: "Notebook", source: "  kept note\nsecond line with $ & \\ { }\n\n"),
            MathBlock(kind: .expression, title: "Exact", source: "2+3", style: .init(color: "#FF0000", lineWidth: 3, opacity: 0.5)),
            MathBlock(kind: .expression, source: "f(x)=x^2"),
            MathBlock(kind: .expression, source: "f(3)"),
            MathBlock(kind: .plot2D, title: "Graph", source: "x^2"),
            MathBlock(kind: .table, title: "Text and numeric cells", table: .init(columns: ["label", "value"], rows: [["alpha", "2"], ["beta, &", "3\n4"]])),
            MathBlock(kind: .image, title: "Original asset", asset: .init(name: "figure.svg", mimeType: "image/svg+xml", data: Data("<svg xmlns=\"http://www.w3.org/2000/svg\"/>".utf8))),
            MathBlock(kind: .slider, slider: .init(variable: "a", minimum: -2, maximum: 3, step: 0.2, value: 1.4, period: 7)),
            MathBlock(kind: .action, source: "a -> a + 0.1", timerInterval: 2)
        ], variables: ["b": 4], settings: .init(xMin: -3, xMax: 7, yMin: -4, yMax: 9))
    }

    func testEditableStandardFormatsPreserveEveryBlockAndMetadata() throws {
        let document = mixedDocument()
        let service = AutomationService()
        for (format, text) in [
            ("markdown", try DocumentTextFormats.markdown(document)),
            ("latex", try DocumentTextFormats.latex(document)),
            ("mathml", try DocumentTextFormats.mathML(document))
        ] {
            let imported = try service.execute(.init(operation: "import", arguments: ["format": .string(format), "text": .string(text)])).decode(WorkspaceDocument.self)
            XCTAssertEqual(imported, document, "\(format) must retain text, tables, graphs, assets, styles, settings and IDs")
        }
        let tex = try DocumentTextFormats.latex(document)
        XCTAssertTrue(tex.contains("kept note"))
        XCTAssertTrue(tex.contains("\\begin{longtable}"))
        XCTAssertTrue(tex.contains("beta, \\&"))
        XCTAssertTrue(tex.contains("plot2D: x\\textasciicircum{}2"))
    }

    func testConflictingExternalPresentationEditsAreNeverDiscarded() throws {
        let document = mixedDocument()
        func replaceFirst(_ text: String, _ before: String, _ after: String) throws -> String {
            var edited = text
            let range = try XCTUnwrap(edited.range(of: before)); edited.replaceSubrange(range, with: after)
            return edited
        }
        let markdown = try replaceFirst(DocumentTextFormats.markdown(document), "kept note", "edited note")
        XCTAssertThrowsError(try DocumentTextFormats.readMarkdown(markdown))
        let tex = try replaceFirst(DocumentTextFormats.latex(document), "kept note", "edited note")
        XCTAssertThrowsError(try DocumentTextFormats.readLaTeX(tex))
        let mathml = try replaceFirst(DocumentTextFormats.mathML(document), "<cn>2</cn>", "<cn>8</cn>")
        XCTAssertThrowsError(try AutomationService().execute(.init(operation: "import", arguments: ["format": .string("mathml"), "text": .string(mathml)])))
    }

    func testForeignLaTeXPreservesProseAndUnparsedDisplays() throws {
        let source = "before \\[1+2\\] middle \\[1+\\] after"
        let blocks = try DocumentTextFormats.importForeignLaTeX(source, engine: MathEngine())
        XCTAssertEqual(blocks.count, 5)
        XCTAssertEqual(blocks[0].source, "before ")
        XCTAssertEqual(blocks[1].kind, .expression)
        XCTAssertEqual(try MathEngine().evaluateReal(blocks[1].source), 3)
        XCTAssertEqual(blocks[2].source, " middle ")
        XCTAssertEqual(blocks[3].source, "\\[1+\\]")
        XCTAssertEqual(blocks[4].source, " after")
        let imported = try AutomationService().execute(.init(operation: "import", arguments: ["format": .string("markdown"), "text": .string("  lead\n$$2+3$$\ntrail  ")])).decode(WorkspaceDocument.self)
        XCTAssertEqual(imported.blocks.first?.source, "  lead\n")
        XCTAssertEqual(imported.blocks.last?.source, "\ntrail  ")
    }

    func testInvalidDefinitionCannotChangeOtherFormulaExportSemantics() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "f(x)=x+1"), MathBlock(source: "g(x)=1+"), MathBlock(source: "f(2)")])
        let text = try DocumentTextFormats.latex(document)
        XCTAssertTrue(text.contains("\\operatorname{f}\\left(2\\right)"))
        XCTAssertEqual(try DocumentTextFormats.readLaTeX(text), document)
    }

    func testContentMathMLQualifiersAndMalformedInput() throws {
        let engine = MathEngine()
        func evaluate(_ xml: String) throws -> Double { try engine.evaluateReal(MathMarkup.parseMathML("<math xmlns=\"http://www.w3.org/1998/Math/MathML\">" + xml + "</math>")) }
        XCTAssertEqual(try evaluate("<cn type=\"rational\">3<sep/>4</cn>"), 0.75, accuracy: 1e-15)
        XCTAssertEqual(try evaluate("<apply><root/><degree><cn>3</cn></degree><cn>27</cn></apply>"), 3, accuracy: 1e-12)
        XCTAssertEqual(try evaluate("<apply><log/><logbase><cn>2</cn></logbase><cn>8</cn></apply>"), 3, accuracy: 1e-12)
        let percent = MathMarkup.mathML(try engine.parse("25%"))
        XCTAssertEqual(try engine.evaluateReal(MathMarkup.parseMathML(percent)), 0.25, accuracy: 1e-15)
        XCTAssertThrowsError(try evaluate("<apply><divide/><cn>1</cn></apply>"))
        XCTAssertThrowsError(try evaluate("<cn>1</cn><cn>2</cn>"))
        XCTAssertThrowsError(try evaluate("<cn>1+2</cn>"))
        XCTAssertThrowsError(try evaluate("<apply><power/><cn>2</cn><cn>3</cn><cn>4</cn></apply>"))
        XCTAssertThrowsError(try evaluate("<cn xmlns=\"https://example.invalid\">2</cn>"))
        XCTAssertThrowsError(try evaluate("<apply><ci>unknownFunction</ci><cn>2</cn></apply>"))
        XCTAssertThrowsError(try evaluate("<apply><plus><cn>999</cn></plus><cn>2</cn></apply>"))
        XCTAssertThrowsError(try evaluate("<cn>2</cn>ignored text"))
    }

    func testTableExportRequiresExplicitScopeAndDoesNotWriteOnFailure() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = AutomationService(rootURL: root), document = mixedDocument()
        var arguments: [String: JSONValue] = ["format": .string("csv"), "destination": .string("table.csv"), "document": try .from(document)]
        XCTAssertThrowsError(try service.execute(.init(operation: "export", arguments: arguments)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("table.csv").path))
        let table = try XCTUnwrap(document.blocks.first { $0.kind == .table })
        arguments["blockID"] = .string(table.id.uuidString)
        let result = try service.execute(.init(operation: "export", arguments: arguments))
        XCTAssertEqual(result["scope"], .string("block"))
        XCTAssertEqual(result["completeDocument"], .bool(false))
        let decoded = try DelimitedText.decode(String(contentsOf: root.appendingPathComponent("table.csv"), encoding: .utf8))
        XCTAssertEqual(decoded, table.table)
        arguments["overwrite"] = .string("yes")
        XCTAssertThrowsError(try service.execute(.init(operation: "export", arguments: arguments)))
    }

    func testSVGUsesSharedPointSamplingStyleAndSafeBounds() throws {
        let document = WorkspaceDocument()
        let svg = try PlotRendering.svg(expression: "(1,2)", document: document, bounds: .init(), style: .init(color: "#FA0", lineWidth: 3, opacity: 0.4))
        XCTAssertTrue(svg.contains("<circle"))
        XCTAssertTrue(svg.contains("fill=\"#FFAA00\""))
        XCTAssertTrue(svg.contains("fill-opacity=\"0.4\""))
        XCTAssertFalse(svg.contains("nan"))
        XCTAssertTrue(try PlotRendering.svg(expression: "x^100", document: document, bounds: .init()).contains("<polyline"))
        XCTAssertThrowsError(try PlotRendering.svg(expression: "x", document: document, bounds: .init(), width: Int.max))
        XCTAssertThrowsError(try PlotRendering.svg(expression: "x", document: document, bounds: .init(), style: .init(color: "\"/><script/>")))
    }

    func testMalformedImportAndInMemoryRevisionRejectWithoutMutation() throws {
        let service = AutomationService(), document = WorkspaceDocument(blocks: [MathBlock(source: "2+2")])
        XCTAssertThrowsError(try service.execute(.init(operation: "import", arguments: ["format": .string("markdown"), "text": .number(12)])))
        XCTAssertThrowsError(try service.execute(.init(operation: "import", arguments: ["text": .string("a"), "path": .string("also.md")])))
        XCTAssertThrowsError(try service.execute(.init(operation: "document.edit", arguments: ["document": try .from(document), "expectedRevision": .string(UUID().uuidString), "action": .string("rename"), "title": .string("changed")])))
        XCTAssertThrowsError(try service.execute(.init(operation: "document.edit", arguments: ["document": try .from(document), "action": .string("setVariable"), "name": .string("a+b"), "value": .number(3)])))
    }

    #if canImport(PDFKit)
    func testPDFRendersWholeDocumentAcrossPagesAndWrapsLongText() throws {
        let longLine = Array(repeating: "wrapped-content", count: 150).joined(separator: " ") + " END_LONG_LINE"
        let notes = (0..<55).map { "TEXT_ROW_\($0)" }.joined(separator: "\n")
        let document = WorkspaceDocument(title: "PDF preservation", blocks: [
            MathBlock(kind: .note, source: "START_NOTE\n" + longLine + "\n" + notes),
            MathBlock(kind: .plot2D, source: "x^2"),
            MathBlock(kind: .note, source: "END_NOTE_AFTER_GRAPH")
        ])
        let data = try PlotRendering.rasterOrPDF(format: "pdf", document: document, expression: nil, bounds: .init())
        try NativePDFTestEvidence.record(data, name: #function)
        let pdf = try XCTUnwrap(PDFDocument(data: data)), text = try XCTUnwrap(pdf.string)
        XCTAssertGreaterThan(pdf.pageCount, 1)
        for marker in ["START_NOTE", "END_LONG_LINE", "TEXT_ROW_54", "END_NOTE_AFTER_GRAPH"] { XCTAssertTrue(text.contains(marker), "Missing PDF text: \(marker)") }
        XCTAssertThrowsError(try PlotRendering.rasterOrPDF(format: "png", document: document, expression: nil, bounds: .init()))
    }

    func testUnreadableImageCannotBeSilentlyDroppedFromRenderedDocument() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(kind: .image, asset: .init(name: "bad.png", mimeType: "image/png", data: Data([0,1,2])))])
        XCTAssertThrowsError(try PlotRendering.rasterOrPDF(format: "pdf", document: document, expression: nil, bounds: .init()))
    }

    func testRenderingOneBlockRetainsDocumentFunctionDependencies() throws {
        let graph = MathBlock(kind: .plot2D, source: "f(x)")
        let document = WorkspaceDocument(blocks: [MathBlock(source: "f(x)=x^2"), graph, MathBlock(kind: .note, source: "UNSELECTED_NOTE")])
        let data = try PlotRendering.rasterOrPDF(format: "pdf", document: document, expression: nil, bounds: .init(), blockID: graph.id)
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertFalse(pdf.string?.contains("UNSELECTED_NOTE") ?? true)
        XCTAssertEqual(pdf.pageCount, 1)
    }
    #endif
}
