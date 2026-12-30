import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation
#if os(macOS)
import PDFKit
#endif

private struct RadicalOverrideModule: MathFunctionModule {
    let identifier = "test.presentation.radical-override"
    func install(into engine: inout MathEngine) throws {
        engine.registerFunction(name: "sqrt") { values in .real(try values[0].requireReal() + 100) }
    }
}

final class MathMarkupFunctionContextTests: XCTestCase {
    private func engine() throws -> MathEngine {
        var engine = MathEngine()
        try engine.defineAll([
            .init(name: "sqrt", parameters: ["t"], expression: "t+1"),
            .init(name: "root", parameters: ["t", "n"], expression: "t+n"),
            .init(name: "nthroot", parameters: ["t", "n"], expression: "t-n"),
            .init(name: "matrix", parameters: ["values"], expression: "17"),
            .init(name: "sin", parameters: ["t"], expression: "t+10"),
            .init(name: "log", parameters: ["t", "n"], expression: "t+n"),
            .init(name: "abs", parameters: ["t"], expression: "t+10"),
            .init(name: "ceil", parameters: ["t"], expression: "t+10")
        ])
        return engine
    }

    func testNamedOverridesRoundTripWithoutBuiltinSemanticElements() throws {
        let engine = try engine()
        let cases = ["sqrt(4)", "root(8,3)", "nthroot(8,3)", "matrix([[1,2]])", "sin(0)", "log(100,10)", "abs(-3)", "ceil(1/2)"]
        for source in cases {
            let original = try engine.parse(source)
            let tex = MathMarkup.latex(original, customFunctions: engine.customFunctionNames)
            let xml = MathMarkup.mathML(original, customFunctions: engine.customFunctionNames)
            XCTAssertFalse(tex.contains(#"\sqrt"#), source)
            XCTAssertFalse(tex.contains(#"\begin{bmatrix}"#), source)
            XCTAssertFalse(xml.contains("<root/>"), source)
            XCTAssertFalse(xml.contains("<matrix>"), source)
            XCTAssertTrue(xml.contains("<ci>"), source)
            XCTAssertEqual(try engine.parse(tex), original, tex)
            let imported = try MathMarkup.parseMathML(xml, knownFunctions: engine.functionNames, customFunctions: engine.customFunctionNames)
            XCTAssertEqual(try engine.parse(imported), original, xml)
            XCTAssertEqual(try engine.evaluate(imported), try engine.evaluate(source))
        }
    }

    func testExplicitBuiltinCallsKeepTheirASTAcrossBothFormats() throws {
        let engine = try engine()
        for source in ["builtin(sqrt,4)", "builtin(root,8,3)", "builtin(matrix,[[1,2]])", "builtin(sin,0)",
                       "builtin(log,100,10)", "builtin(abs,-3)", "builtin(ceil,1/2)", "builtin(pi)"] {
            let original = try engine.parse(source)
            let tex = MathMarkup.latex(original, customFunctions: engine.customFunctionNames)
            let xml = MathMarkup.mathML(original, customFunctions: engine.customFunctionNames)
            XCTAssertTrue(tex.contains(#"\operatorname{builtin}"#))
            XCTAssertTrue(xml.contains("<ci>builtin</ci>"))
            XCTAssertEqual(try engine.parse(tex), original)
            let imported = try MathMarkup.parseMathML(xml, knownFunctions: engine.functionNames, customFunctions: engine.customFunctionNames)
            XCTAssertEqual(try engine.parse(imported), original)
        }
    }

    func testMixedBuiltinPresentationIsLocalAndInterchangeKeepsExactBinding() throws {
        let engine = try engine()
        let expression = try engine.parse("builtin(sqrt,sqrt(4))")
        let tex = MathMarkup.latex(expression, customFunctions: engine.customFunctionNames, purpose: .presentation)
        let xml = MathMarkup.mathML(expression, customFunctions: engine.customFunctionNames, purpose: .presentation)
        XCTAssertEqual(tex, #"\sqrt{\operatorname{sqrt}\left(4\right)}"#)
        XCTAssertTrue(xml.contains("<apply><root/><apply><ci>sqrt</ci><cn>4</cn></apply></apply>"))
        XCTAssertFalse(tex.contains("builtin"))
        XCTAssertEqual(try engine.parse(tex), expression)
        let visualSource = try MathMarkup.parseMathML(xml, knownFunctions: engine.functionNames, customFunctions: engine.customFunctionNames)
        XCTAssertEqual(try engine.parse(visualSource), expression)
        XCTAssertEqual(try engine.evaluateReal(visualSource), sqrt(5), accuracy: 1e-14)

        // Standard nth-root notation has no spelling for Axiom's alias or
        // explicit binding. Interchange must preserve both even without an
        // override, rather than relaxing AST equality to match only a value.
        for context in [MathEngine(), engine] {
            for source in ["builtin(sqrt,sqrt(4))", "sqrt(builtin(sqrt,4))", "builtin(nthroot,8,3)"] {
                let original = try context.parse(source)
                let copiedTeX = MathMarkup.latex(original, customFunctions: context.customFunctionNames)
                let copiedXML = MathMarkup.mathML(original, customFunctions: context.customFunctionNames)
                XCTAssertEqual(try context.parse(copiedTeX), original)
                let imported = try MathMarkup.parseMathML(copiedXML, knownFunctions: context.functionNames, customFunctions: context.customFunctionNames)
                XCTAssertEqual(try context.parse(imported), original)
                XCTAssertEqual(try context.evaluate(imported), try context.evaluate(source))
            }
        }
    }

    func testStandardMathMLOperatorsCannotInvokeSameNamedUserFunctions() throws {
        let engine = try engine()
        let cases: [(String, String)] = [
            ("<apply><root/><cn>4</cn></apply>", "builtin(sqrt,4)"),
            ("<msqrt><mn>4</mn></msqrt>", "builtin(sqrt,4)"),
            ("<apply><root/><degree><cn>3</cn></degree><cn>8</cn></apply>", "builtin(root,8,3)"),
            ("<mroot><mn>8</mn><mn>3</mn></mroot>", "builtin(root,8,3)"),
            ("<apply><sin/><cn>0</cn></apply>", "builtin(sin,0)"),
            ("<apply><abs/><cn>3</cn></apply>", "builtin(abs,3)"),
            ("<apply><ceiling/><cn>0.5</cn></apply>", "builtin(ceil,0.5)"),
            ("<apply><log/><logbase><cn>10</cn></logbase><cn>100</cn></apply>", "builtin(log,100,10)"),
            ("<matrix><matrixrow><cn>1</cn><cn>2</cn></matrixrow></matrix>", "builtin(matrix,[[1,2]])"),
            ("<mtable><mtr><mtd><mn>1</mn></mtd><mtd><mn>2</mn></mtd></mtr></mtable>", "builtin(matrix,[[1,2]])")
        ]
        for (body, expected) in cases {
            let imported = try MathMarkup.parseMathML("<math>" + body + "</math>", knownFunctions: engine.functionNames, customFunctions: engine.customFunctionNames)
            XCTAssertEqual(try engine.parse(imported), try engine.parse(expected), body)
            XCTAssertEqual(try engine.evaluate(imported), try engine.evaluate(expected), body)
        }
    }

    func testNestedCallsInCasesRetainTheOriginalDispatch() throws {
        let engine = try engine()
        let source = "{x<0:sqrt(4),builtin(sqrt,9)}"
        let expression = try engine.parse(source)
        let tex = MathMarkup.latex(expression, customFunctions: engine.customFunctionNames)
        let xml = MathMarkup.mathML(expression, customFunctions: engine.customFunctionNames)
        let imported = try MathMarkup.parseMathML(xml, knownFunctions: engine.functionNames, customFunctions: engine.customFunctionNames)
        XCTAssertEqual(try engine.parse(tex), expression)
        XCTAssertEqual(try engine.parse(imported), expression)
        for (x, expected) in [(-1.0, 5.0), (1.0, 3.0)] {
            XCTAssertEqual(try engine.evaluateReal(tex, variables: ["x": x]), expected)
            XCTAssertEqual(try engine.evaluateReal(imported, variables: ["x": x]), expected)
        }
    }

    func testDocumentExportsUseActiveScopeAndTheDeclarationOwnSignature() throws {
        let declaration = MathBlock(source: "sqrt(t)=t+1", enabled: false)
        let document = WorkspaceDocument(blocks: [declaration, MathBlock(source: "sqrt(4)")])
        let tex = try DocumentTextFormats.latex(document)
        XCTAssertTrue(tex.contains(#"\operatorname{sqrt}\left(t\right)"#), "A disabled declaration still names its own function")
        XCTAssertTrue(tex.contains(#"\sqrt{4}"#), "A disabled declaration must not shadow a different active formula")
        XCTAssertEqual(try DocumentTextFormats.readLaTeX(tex)?.blocks, document.blocks)
        let xml = try DocumentTextFormats.mathML(document)
        XCTAssertTrue(xml.contains("<apply><ci>sqrt</ci><ci>t</ci></apply>"))
        XCTAssertTrue(xml.contains("<apply><root/><cn>4</cn></apply>"))
        let imported = try AutomationService().execute(.init(operation: "import", arguments: ["format": .string("mathml"), "text": .string(xml)]))
        let restored = try imported.decode(WorkspaceDocument.self)
        XCTAssertEqual(restored.blocks, document.blocks)

        var active = document
        active.blocks[0].enabled = true
        let activeXML = try DocumentTextFormats.mathML(active)
        XCTAssertFalse(activeXML.contains("<root/>"))
        let activeTeX = try DocumentTextFormats.latex(active)
        XCTAssertFalse(activeTeX.contains(#"\sqrt{"#))
        let restoredActive = try XCTUnwrap(DocumentTextFormats.readLaTeX(activeTeX))
        let result = try AutomationService().execute(.init(operation: "evaluate", arguments: ["document": try .from(restoredActive), "expression": .string("sqrt(4)")]))
        XCTAssertEqual(result["text"], .string("5"))
    }

    func testModulesAndTypesettingContextPreserveCustomIdentity() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "sqrt(4)")])
        let context = MathTypesettingContext(document: document, mathModules: [RadicalOverrideModule()])
        XCTAssertTrue(context.customFunctionNames(for: "sqrt(4)").contains("sqrt"))
        let expression = try context.expression("sqrt(4)")
        XCTAssertEqual(MathMarkup.latex(expression, customFunctions: context.customFunctionNames(for: "sqrt(4)")), #"\operatorname{sqrt}\left(4\right)"#)
        let exported = try DocumentTextFormats.latex(document, mathModules: [RadicalOverrideModule()])
        XCTAssertTrue(exported.contains(#"\operatorname{sqrt}\left(4\right)"#))
        switch try context.value("sqrt(4)") {
        case .mathematical(let value): XCTAssertEqual(value.realValue, 104)
        case .decimal: XCTFail("Expected the ordinary shared module result")
        }
    }

    #if os(macOS)
    func testPDFUsesNamedCallForNativeOverrideRatherThanRadicalGeometry() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "sqrt(4)")])
        let normal = try PlotRendering.rasterOrPDF(format: "pdf", document: document, expression: nil, bounds: .init())
        let overridden = try PlotRendering.rasterOrPDF(format: "pdf", document: document, expression: nil, bounds: .init(), mathModules: [RadicalOverrideModule()])
        let normalText = try XCTUnwrap(PDFDocument(data: normal)?.string)
        let customText = try XCTUnwrap(PDFDocument(data: overridden)?.string)
        XCTAssertFalse(normalText.contains("sqrt"))
        XCTAssertTrue(customText.contains("sqrt"))
        XCTAssertFalse(customText.contains("shown as source"), "Source fallback is not successful structured typesetting")
        let nested = WorkspaceDocument(blocks: [MathBlock(source: "builtin(sqrt,sqrt(4))")])
        let nestedPDF = try PlotRendering.rasterOrPDF(format: "pdf", document: nested, expression: nil, bounds: .init(), mathModules: [RadicalOverrideModule()])
        let nestedText = try XCTUnwrap(PDFDocument(data: nestedPDF)?.string)
        XCTAssertTrue(nestedText.contains("sqrt"), "The inner user call must retain its name")
        XCTAssertFalse(nestedText.contains("builtin"), "The outer standard operation must use radical geometry")
        XCTAssertFalse(nestedText.contains("shown as source"))
    }
    #endif
}
