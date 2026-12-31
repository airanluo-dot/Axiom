import Foundation
import XCTest
import AxiomMath
@testable import AxiomApp

final class FormulaInsertionBoundaryTests: XCTestCase {
    private struct Fixture: Decodable {
        let schemaVersion: Int
        let expectedCaseCount: Int
        let cases: [Case]
    }
    private struct Function: Decodable {
        let name: String
        let parameters: [String]
        let expression: String
    }
    private struct Selection: Decodable { let location: Int; let length: Int }
    private struct Case: Decodable {
        let id: String
        let original: String
        let mode: String
        let layout: String?
        let bindings: [String: String]
        let functions: [Function]
        let atomText: String?
        let selection: Selection?
        let kind: String?
        let fill: [String]?
        let content: String?
        let format: String?
        let expectedSource: String
    }

    private func nodes(_ tree: FormulaTree) -> [FormulaTree] {
        [tree] + tree.children.flatMap(nodes)
    }

    private func edited(_ item: Case, engine: MathEngine) throws -> FormulaTree {
        // An atomic fixture represents text typed into one existing slot;
        // other fixtures begin with the actual existing presentation parser.
        var tree = item.layout == "atom" ? FormulaTree.atom(item.original) :
            FormulaTree.fromSource(item.original, knownFunctions: engine.functionNames,
                                   customFunctions: engine.customFunctionNames)
        if item.mode == "presentation" { return tree }
        let field = try XCTUnwrap(nodes(tree).first { $0.kind == .atom && $0.text == item.atomText },
                                  "Missing actual input field: " + item.id)
        let chosen = try XCTUnwrap(item.selection)
        let selection = FormulaTextSelection(id: field.id,
            range: NSRange(location: chosen.location, length: chosen.length))
        switch item.mode {
        case "template":
            let kind = try XCTUnwrap(item.kind.flatMap(FormulaTree.Kind.init(rawValue:)))
            let previous = Set(nodes(tree).map(\.id))
            _ = try tree.insertTemplate(kind, at: selection, customFunctions: engine.customFunctionNames)
            var structure = try XCTUnwrap(nodes(tree).first { $0.kind == kind && !previous.contains($0.id) })
            let fills = item.fill ?? []
            let emptyIDs = nodes(structure).filter { $0.kind == .atom && $0.text.isEmpty }.map(\.id)
            XCTAssertEqual(emptyIDs.count, fills.count, "The fixed input must fill every new empty slot")
            for (id, text) in zip(emptyIDs, fills) {
                var atom = try XCTUnwrap(structure.node(id: id))
                atom.text = text // Same existing atom identity as the visible text binding.
                XCTAssertTrue(structure.replace(id: id, with: atom))
            }
            XCTAssertTrue(tree.replace(id: structure.id, with: structure))
        case "paste":
            let content = try XCTUnwrap(item.content)
            let format = try XCTUnwrap(item.format.flatMap(FormulaClipboardFormat.init(rawValue:)))
            let source = try FormulaClipboard.importedSource(content, format: format,
                knownFunctions: engine.functionNames, customFunctions: engine.customFunctionNames)
            let replacement = FormulaTree.fromSource(source, knownFunctions: engine.functionNames,
                                                      customFunctions: engine.customFunctionNames)
            _ = try tree.insert(replacement, at: selection)
        default: XCTFail("Unknown fixed input mode: " + item.mode)
        }
        return tree
    }

    func testActualStructuralEditsPreserveTheIndependentExpressionAndBindings() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let fixtureURL = root.appendingPathComponent("Docs/ValidationCases/FormulaInsertionBoundary.json")
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: fixtureURL))
        XCTAssertEqual(fixture.schemaVersion, 1)
        XCTAssertEqual(fixture.cases.count, fixture.expectedCaseCount)
        XCTAssertEqual(Set(fixture.cases.map(\.id)).count, fixture.cases.count)
        var records: [[String: Any]] = []
        var failures: [String] = []
        for item in fixture.cases {
            var engine = MathEngine()
            try engine.defineAll(item.functions.map {
                UserFunctionSource(name: $0.name, parameters: $0.parameters, expression: $0.expression)
            })
            let bindings = try item.bindings.mapValues { try MathEngine().evaluate($0) }
            let tree = try edited(item, engine: engine)
            var result: [String: Any] = [
                "id": item.id, "original": item.original, "generatedSource": tree.source,
                "expectedSource": item.expectedSource, "mode": item.mode
            ]
            do {
                let actualAST = try engine.parse(tree.source), expectedAST = try engine.parse(item.expectedSource)
                let actual = try engine.evaluate(tree.source, bindings: bindings)
                let expected = try engine.evaluate(item.expectedSource, bindings: bindings)
                result["actualAST"] = String(describing: actualAST)
                result["expectedAST"] = String(describing: expectedAST)
                result["actualValue"] = actual.description
                result["expectedValue"] = expected.description
                result["astEqual"] = actualAST == expectedAST
                result["valueEqual"] = actual == expected
                if actualAST != expectedAST || actual != expected { failures.append(item.id) }
            } catch {
                result["error"] = String(describing: error)
                failures.append(item.id)
            }
            records.append(result)
        }
        // This is shared editor-model evidence, never a native UI document.
        // Save all actual generated strings before asserting, including failures.
        if let output = ProcessInfo.processInfo.environment["AXIOM_FORMULA_BOUNDARY_OUTPUT"] {
            let url = URL(fileURLWithPath: output)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let receipt: [String: Any] = [
                "schemaVersion": 1, "nativeUIExecuted": false,
                "sourceCommit": ProcessInfo.processInfo.environment["GITHUB_SHA"] ?? ProcessInfo.processInfo.environment["AXIOM_FORMULA_BOUNDARY_COMMIT"] ?? "not-github-actions",
                "sourceFingerprint": ProcessInfo.processInfo.environment["AXIOM_FORMULA_BOUNDARY_FINGERPRINT"] ?? "not-supplied",
                "fixture": "Docs/ValidationCases/FormulaInsertionBoundary.json",
                "caseCount": records.count, "cases": records, "failedCases": failures
            ]
            let data = try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: url)
        }
        for result in records {
            let label = "\(result["id"] ?? ""): \(result["generatedSource"] ?? "")"
            XCTAssertNil(result["error"], label + " unexpected error")
            XCTAssertEqual(result["astEqual"] as? Bool, true, label + " changed the independent AST")
            XCTAssertEqual(result["valueEqual"] as? Bool, true, label + " changed the independent value")
        }
    }
}
