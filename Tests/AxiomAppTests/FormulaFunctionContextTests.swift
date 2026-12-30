import XCTest
import AxiomMath
import AxiomDocument
import AxiomAutomation
@testable import AxiomApp

final class FormulaFunctionContextTests: XCTestCase {
    private func engine() throws -> MathEngine {
        var engine = MathEngine()
        try engine.defineAll([
            .init(name: "sqrt", parameters: ["t"], expression: "t+1"),
            .init(name: "root", parameters: ["t", "n"], expression: "t+n"),
            .init(name: "nthroot", parameters: ["t", "n"], expression: "t-n"),
            .init(name: "matrix", parameters: ["values"], expression: "17")
        ])
        return engine
    }

    private func nodes(_ tree: FormulaTree) -> [FormulaTree] { [tree] + tree.children.flatMap(nodes) }

    func testUserCallsDoNotAcquireBuiltinGlyphsWithTheSameFunctionName() throws {
        let engine = try engine()
        let cases: [(String, FormulaTree.Kind, String)] = [
            ("sqrt(4)", .root, "5"), ("root(8,3)", .indexedRoot, "11"),
            ("nthroot(8,3)", .indexedRoot, "5"), ("matrix([[1,2]])", .matrix, "17")
        ]
        for (source, forbiddenKind, value) in cases {
            let tree = FormulaTree.fromSource(source, knownFunctions: engine.functionNames, customFunctions: engine.customFunctionNames)
            XCTAssertFalse(nodes(tree).contains { $0.kind == forbiddenKind }, source)
            XCTAssertEqual(try engine.parse(tree.source), try engine.parse(source))
            XCTAssertEqual(try engine.evaluate(tree.source).description, value)
        }
        let nested = FormulaTree.fromSource("sqrt(1/3)", knownFunctions: engine.functionNames, customFunctions: engine.customFunctionNames)
        XCTAssertFalse(nodes(nested).contains { $0.kind == .root })
        XCTAssertTrue(nodes(nested).contains { $0.kind == .fraction }, "A named user call must keep editable arguments")
        XCTAssertEqual(try engine.evaluate(nested.source).description, "4/3")
    }

    func testExplicitBuiltinStructureSurvivesArgumentEditingAndCopy() throws {
        let engine = try engine()
        for (source, kind) in [("builtin(sqrt,4)", FormulaTree.Kind.root), ("builtin(root,8,3)", .indexedRoot),
                               ("builtin(nthroot,8,3)", .indexedRoot), ("builtin(matrix,[[1,2]])", .matrix)] {
            let tree = FormulaTree.fromSource(source, knownFunctions: engine.functionNames, customFunctions: engine.customFunctionNames)
            XCTAssertEqual(tree.kind, kind)
            XCTAssertTrue(tree.isBuiltinCall)
            XCTAssertEqual(try engine.parse(tree.source), try engine.parse(source))
            for format in [FormulaClipboardFormat.latex, .mathML] {
                let text = try FormulaClipboard.exported(tree.source, format: format, knownFunctions: engine.functionNames, customFunctions: engine.customFunctionNames)
                let imported = try FormulaClipboard.importedSource(text, format: format, knownFunctions: engine.functionNames, customFunctions: engine.customFunctionNames)
                XCTAssertEqual(try engine.parse(imported), try engine.parse(source))
            }
        }
        var root = FormulaTree.fromSource("builtin(sqrt,4)", customFunctions: engine.customFunctionNames)
        root.children[0].text = "9"
        XCTAssertEqual(root.source, "builtin(sqrt,9)")
        XCTAssertEqual(try engine.evaluate(root.source).description, "3")
    }

    func testInsertedRadicalAndMatrixTemplatesUseStandardOperationsUnderOverrides() throws {
        let engine = try engine()
        var value = FormulaTree.atom("9")
        _ = try value.insertTemplate(.root, at: .init(id: value.id, range: NSRange(location: 0, length: 1)), customFunctions: engine.customFunctionNames)
        XCTAssertEqual(try engine.evaluate(value.source).description, "3")
        XCTAssertTrue(nodes(value).contains { $0.kind == .root && $0.isBuiltinCall })
        var matrix = FormulaTree.template(.matrix, customFunctions: engine.customFunctionNames)
        for row in matrix.children.indices {
            for column in matrix.children[row].children.indices { matrix.children[row].children[column].text = row == column ? "1" : "0" }
        }
        guard case .matrix(let result) = try engine.evaluate(matrix.source) else { return XCTFail("The matrix control called the user override") }
        XCTAssertEqual(result.values, [[.integer(1), .integer(0)], [.integer(0), .integer(1)]])
    }

    func testContextChangesAndDisabledDeclarationsHaveDistinctPresentationScopes() throws {
        let ordinary = WorkspaceDocument(blocks: [MathBlock(source: "sqrt(4)")])
        var shadowed = ordinary
        shadowed.blocks.insert(MathBlock(source: "sqrt(t)=t+1"), at: 0)
        XCTAssertEqual(WorkspaceEvaluator.functionNames(in: ordinary), WorkspaceEvaluator.functionNames(in: shadowed))
        let plain = FormulaTree.fromSource("sqrt(4)", customFunctions: WorkspaceEvaluator.customFunctionNames(in: ordinary))
        let changed = FormulaTree.fromSource("sqrt(4)", customFunctions: WorkspaceEvaluator.customFunctionNames(in: shadowed))
        XCTAssertEqual(plain.kind, .root)
        XCTAssertFalse(nodes(changed).contains { $0.kind == .root })
        shadowed.blocks[0].enabled = false
        XCTAssertFalse(WorkspaceEvaluator.customFunctionNames(in: shadowed).contains("sqrt"))
        XCTAssertTrue(WorkspaceEvaluator.customFunctionNames(in: shadowed, including: "sqrt(t)=t+1").contains("sqrt"))
        XCTAssertEqual(try MathEngine().parse(plain.source), try MathEngine().parse(changed.source), "Changing presentation must not change stored calls")
    }

    func testClipboardDistinguishesLiteralRootsFromNamedUserFunctions() throws {
        let engine = try engine()
        for (text, expected) in [(#"\sqrt{4}"#, "2"), (#"\operatorname{sqrt}(4)"#, "5"),
                                 ("<math><msqrt><mn>4</mn></msqrt></math>", "2"),
                                 ("<math><apply><ci>sqrt</ci><cn>4</cn></apply></math>", "5")] {
            let source = try FormulaClipboard.importedSource(text, knownFunctions: engine.functionNames, customFunctions: engine.customFunctionNames)
            XCTAssertEqual(try engine.evaluate(source).description, expected)
        }
        for format in [FormulaClipboardFormat.latex, .mathML] {
            let text = try FormulaClipboard.exported("sqrt(4)", format: format, knownFunctions: engine.functionNames, customFunctions: engine.customFunctionNames)
            XCTAssertFalse(text.contains(#"\sqrt{"#))
            XCTAssertFalse(text.contains("<root/>"))
            let source = try FormulaClipboard.importedSource(text, format: format, knownFunctions: engine.functionNames, customFunctions: engine.customFunctionNames)
            XCTAssertEqual(try engine.evaluate(source).description, "5")
        }
    }
}
