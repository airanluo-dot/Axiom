import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class ForeignFormatContextTests: XCTestCase {
    private func imported(_ text: String, format: String = "latex") throws -> WorkspaceDocument {
        try AutomationService().execute(.init(operation: "import", arguments: [
            "format": .string(format), "text": .string(text)
        ])).decode(WorkspaceDocument.self)
    }

    func testForeignDeclarationsRemainEditableBindingsWithForwardReferences() throws {
        let source = #"\[g(3)\]"# + "\n" + #"\[g(t)=f_{1}(t)+a\]"# + "\n"
            + #"\[a=\frac{1}{3}\]"# + "\n" + #"\[f_{1}(x)=x^2+1\]"#
        let document = try imported(source)
        let definitions = document.blocks.compactMap(WorkspaceEvaluator.definition)
        XCTAssertEqual(Set(definitions.map(\.name)), ["g", "a", "f_1"])
        let evaluated = WorkspaceEvaluator.evaluate(document)
        XCTAssertTrue(evaluated.diagnostics.isEmpty)
        XCTAssertTrue(evaluated.results.values.allSatisfy { $0.error == nil })
        let first = try XCTUnwrap(document.blocks.first)
        XCTAssertEqual(evaluated.results[first.id]?.value, .exact(try Rational(31, 3)))
        let (engine, _) = try WorkspaceEvaluator.makeEngine(document)
        XCTAssertEqual(try engine.evaluate("g(3)"), .exact(try Rational(31, 3)))

        let standalone = try imported(#"f(x)=\frac{x}{3}"#)
        XCTAssertEqual(standalone.blocks.count, 1)
        XCTAssertEqual(WorkspaceEvaluator.definition(standalone.blocks[0])?.name, "f")
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(standalone).0.evaluate("f(6)"), .integer(2))
    }

    func testForeignNotationKeepsBuiltinIdentityAlongsideUserOverrides() throws {
        let formulas = [
            #"\sqrt{4}"#, #"\operatorname{sqrt}(4)"#,
            #"\sqrt[3]{8}"#, #"\operatorname{root}(8,3)"#,
            #"\left|-2\right|"#, #"\operatorname{abs}(-2)"#,
            #"\begin{bmatrix}1&2\\3&4\end{bmatrix}"#, #"\operatorname{matrix}([1])"#,
            #"\operatorname{sqrt}(t)=t+10"#, #"\operatorname{root}(t,n)=t+n"#,
            #"\operatorname{abs}(t)=t+5"#, #"\operatorname{matrix}(t)=42"#
        ]
        let document = try imported(formulas.map { #"\["# + $0 + #"\]"# }.joined(separator: "\n"))
        let expressions = document.blocks.filter { $0.kind == .expression }
        XCTAssertEqual(expressions.count, formulas.count)
        let (engine, _) = try WorkspaceEvaluator.makeEngine(document)
        for (index, expected) in [(0, 2.0), (1, 14), (2, 2), (3, 11), (4, 2), (5, 3), (7, 42)] {
            XCTAssertEqual(try engine.evaluateReal(expressions[index].source), expected, "Expression \(index)")
        }
        for index in [0, 2, 4, 6] {
            guard case .call("builtin", _) = try engine.parse(expressions[index].source) else {
                return XCTFail("Explicit standard notation lost its binding at index \(index)")
            }
        }
        let matrix = try engine.evaluate(expressions[6].source).requireMatrix()
        XCTAssertEqual(matrix.values, [[.integer(1), .integer(2)], [.integer(3), .integer(4)]])
        XCTAssertEqual(try engine.parse(expressions[1].source), .call("sqrt", [.number(4)]))
    }

    func testStandardRadicalEquationDoesNotDeclareBuiltinAndUnparsedSourceIsKept() throws {
        let document = try imported(#"before \[\sqrt{x}=2\] middle \[f(x)=1+\] after"#)
        let equation = try XCTUnwrap(document.blocks.first { $0.kind == .expression })
        XCTAssertNil(WorkspaceEvaluator.definition(equation))
        XCTAssertEqual(try MathParser().parse(equation.source),
            .binary("=", .call("builtin", [.symbol("sqrt"), .symbol("x")]), .number(2)))
        XCTAssertEqual(document.blocks.first?.source, "before ")
        XCTAssertEqual(document.blocks.last?.source, " after")
        XCTAssertTrue(document.blocks.contains { $0.kind == .note && $0.source == #"\[f(x)=1+\]"# })
        let coordinate = try imported(#"\[x=2\]"#)
        XCTAssertNil(WorkspaceEvaluator.definition(coordinate.blocks[0]), "A coordinate equation must retain graph semantics")
    }

    func testMarkdownCodeAndEscapedDelimitersRemainNotes() throws {
        let sources = [
            "Before\n```text\n$$1+2$$\n```\nAfter",
            "~~~text\n$$1+2$$\n~~~",
            "````text\n```\n$$1+2$$\n````",
            "```text\n$$1+2$$", // An unfinished fence still protects its body.
            "😀 ``a ` $$1+2$$ b`` after",
            "`$x$` 与 ```\n{{a}}\n```",
            "`$x$` 与 ```\n$$1+2$$\n```",
            #"Literal \$\$1+2\$\$ remains prose."#
        ]
        for source in sources {
            let document = try imported(source, format: "markdown")
            XCTAssertEqual(document.blocks.map(\.kind), [.note], source)
            XCTAssertEqual(document.blocks[0].source, source)
            XCTAssertTrue(WorkspaceEvaluator.evaluate(document).results.isEmpty)
        }
        let source = "😀 `$$2+3$$` before\n$$4+5$$\n~~~\n$$6+7$$\n~~~\nafter"
        let document = try imported(source, format: "markdown")
        XCTAssertEqual(document.blocks.map(\.kind), [.note, .expression, .note])
        XCTAssertEqual(document.blocks[0].source, "😀 `$$2+3$$` before\n")
        XCTAssertEqual(document.blocks[1].source, "4+5")
        XCTAssertEqual(document.blocks[2].source, "\n~~~\n$$6+7$$\n~~~\nafter")
        XCTAssertEqual(WorkspaceEvaluator.evaluate(document).results[document.blocks[1].id]?.value, .integer(9))
        let multilineInline = "`$x$` 与 ```\n$$1+2$$\n```\n$$4+5$$"
        let afterInline = try imported(multilineInline, format: "markdown")
        XCTAssertEqual(afterInline.blocks.map(\.kind), [.note, .expression])
        XCTAssertEqual(afterInline.blocks[0].source, "`$x$` 与 ```\n$$1+2$$\n```\n")
        XCTAssertEqual(afterInline.blocks[1].source, "4+5")
        XCTAssertThrowsError(try imported("before $$1+2", format: "markdown"))
    }

    func testTenBlockEditableFormatsKeepScopeUnitsAndAttachments() throws {
        let table = TableData(columns: ["label", "value", "unit"], rows: [["01", "a,b \"q\"\nnext\r\nline\tend", "mm"], ["中文", "", "m/s"]])
        let document = WorkspaceDocument(title: "接续 roundtrip $ & \\ 😀", mode: .professional, blocks: [
            MathBlock(kind: .note, source: "# Heading\n$sin(30)$, 5 cm.\n```text\n$$literal$$\n```", column: 1),
            MathBlock(source: "f(t)=t^2+1"), MathBlock(source: "sqrt(t)=t+10"),
            MathBlock(source: "f(3)"), MathBlock(source: "sqrt(4)"),
            MathBlock(source: "builtin(sqrt,4)"), MathBlock(source: "sin(30)"),
            MathBlock(kind: .table, table: table, column: 1),
            MathBlock(kind: .image, asset: .init(name: "../附件 空格.svg", mimeType: "image/svg+xml",
                data: Data(#"<svg xmlns="http://www.w3.org/2000/svg"/>"#.utf8))),
            MathBlock(kind: .action, source: "a -> a+1", timerInterval: 0.2, column: 1)
        ], variables: ["a": 2], settings: .init(angleMode: "degrees", precision: 50, notebookColumns: 2, randomSeed: "18446744073709551615"))
        let formats = [("json", String(decoding: try DocumentCodec.encode(document), as: UTF8.self)),
                       ("markdown", try DocumentTextFormats.markdown(document)),
                       ("latex", try DocumentTextFormats.latex(document)),
                       ("mathml", try DocumentTextFormats.mathML(document))]
        for (format, text) in formats {
            let result = try imported(text, format: format)
            XCTAssertEqual(result, document, format)
            let (engine, _) = try WorkspaceEvaluator.makeEngine(result)
            XCTAssertEqual(try engine.evaluateReal("sqrt(4)"), 14)
            XCTAssertEqual(try engine.evaluateReal("builtin(sqrt,4)"), 2)
            XCTAssertEqual(try engine.evaluateReal("sin(30)"), 0.5, accuracy: 1e-15)
        }
    }

    func testForeignImportRetainsCancellation() async throws {
        for format in ["markdown", "latex"] {
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                if format == "markdown" { return try DocumentTextFormats.importForeignMarkdown("$$1+2$$") }
                return try DocumentTextFormats.importForeignLaTeX(#"\[f(x)=x+1\]"#, engine: MathEngine())
            }
            do { _ = try await task.value; XCTFail("Cancelled \(format) import returned a document") }
            catch is CancellationError { /* Cancellation cannot become an unparsed source note. */ }
        }
    }
}
