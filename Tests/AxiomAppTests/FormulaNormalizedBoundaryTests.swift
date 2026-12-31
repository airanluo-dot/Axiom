import Foundation
import XCTest
import AxiomMath
@testable import AxiomApp

final class FormulaNormalizedBoundaryTests: XCTestCase {
    private func nodes(_ tree: FormulaTree) -> [FormulaTree] {
        [tree] + tree.children.flatMap(nodes)
    }

    func testSubscriptAndUnicodePrimeSuffixesKeepTheNewRootSeparate() throws {
        let inputs = [("a_1", "a_1"), ("a′", "a'"), ("a″", "a''"), ("a‴", "a'''")]
        var records: [[String: Any]] = []
        var failures: [String] = []
        for (original, binding) in inputs {
            var engine = MathEngine()
            try engine.defineAll([UserFunctionSource(name: binding + "sqrt", parameters: ["t"], expression: "100")])
            let bindings: [String: MathValue] = [binding: .exact(2)]
            // The native editor exposes an empty edge slot after a complete
            // subscript; an ordinary atomic name keeps its existing text slot.
            var tree = FormulaTree.fromSource(original, knownFunctions: engine.functionNames,
                                               customFunctions: engine.customFunctionNames).withInsertionEdges
            let fieldID = try XCTUnwrap(tree.atomIDs.last)
            let field = try XCTUnwrap(tree.node(id: fieldID))
            let target = try tree.insertTemplate(.root,
                at: FormulaTextSelection(id: fieldID, range: NSRange(location: field.text.utf16.count, length: 0)),
                customFunctions: engine.customFunctionNames)
            var radicand = try XCTUnwrap(tree.node(id: target.id))
            XCTAssertEqual(radicand.kind, .atom)
            radicand.text = "9"
            XCTAssertTrue(tree.replace(id: radicand.id, with: radicand))
            let expectedSource = binding + "*sqrt(9)"
            var result: [String: Any] = [
                "id": original, "original": original, "binding": binding,
                "generatedSource": tree.source, "expectedSource": expectedSource
            ]
            do {
                let actualAST = try engine.parse(tree.source), expectedAST = try engine.parse(expectedSource)
                let actual = try engine.evaluate(tree.source, bindings: bindings)
                let expected = try engine.evaluate(expectedSource, bindings: bindings)
                XCTAssertEqual(expected, .exact(6))
                let reopened = FormulaTree.fromSource(tree.source, knownFunctions: engine.functionNames,
                                                       customFunctions: engine.customFunctionNames)
                let reopenedAST = try engine.parse(reopened.source)
                result["actualAST"] = String(describing: actualAST)
                result["expectedAST"] = String(describing: expectedAST)
                result["actualValue"] = actual.description
                result["expectedValue"] = expected.description
                result["reopenedSource"] = reopened.source
                result["astEqual"] = actualAST == expectedAST
                result["valueEqual"] = actual == expected
                result["reopenedASTEqual"] = reopenedAST == expectedAST
                result["reopenedRootPresent"] = nodes(reopened).contains { $0.kind == .root }
                if actualAST != expectedAST || actual != expected || reopenedAST != expectedAST ||
                    !nodes(reopened).contains(where: { $0.kind == .root }) { failures.append(original) }
            } catch {
                result["error"] = String(describing: error)
                failures.append(original)
            }
            records.append(result)
        }
        if let output = ProcessInfo.processInfo.environment["AXIOM_FORMULA_BOUNDARY_OUTPUT"] {
            let url = URL(fileURLWithPath: output).deletingLastPathComponent()
                .appendingPathComponent("NormalizedIdentifierCases.json")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let receipt: [String: Any] = [
                "schemaVersion": 1, "nativeUIExecuted": false,
                "sourceCommit": ProcessInfo.processInfo.environment["GITHUB_SHA"] ?? ProcessInfo.processInfo.environment["AXIOM_FORMULA_BOUNDARY_COMMIT"] ?? "not-github-actions",
                "sourceFingerprint": ProcessInfo.processInfo.environment["AXIOM_FORMULA_BOUNDARY_FINGERPRINT"] ?? "not-supplied",
                "caseCount": records.count, "cases": records, "failedCases": failures
            ]
            try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys]).write(to: url)
        }
        for result in records {
            let label = "\(result["id"] ?? ""): \(result["generatedSource"] ?? "")"
            XCTAssertNil(result["error"], label + " unexpected error")
            XCTAssertEqual(result["astEqual"] as? Bool, true, label + " changed the independent AST")
            XCTAssertEqual(result["valueEqual"] as? Bool, true, label + " changed the independent value")
            XCTAssertEqual(result["reopenedASTEqual"] as? Bool, true, label + " changed the reopened AST")
            XCTAssertEqual(result["reopenedRootPresent"] as? Bool, true, label + " lost the reopened root structure")
        }
    }

    func testStandaloneSubscriptsAndFollowingGroupedOperandsRetainTheirMeaning() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["t"], expression: "t+1")
        let bindings: [String: MathValue] = ["a": .exact(2), "a_1": .exact(2)]
        let subscripted = FormulaTree.fromSource("a_1").withInsertionEdges
        XCTAssertEqual(try engine.parse(subscripted.source), try engine.parse("a_1"))
        XCTAssertEqual(try engine.evaluate(subscripted.source, bindings: bindings), .exact(2))
        let inputs: [(String, String, MathValue)] = [
            ("(a+1)", "(a+1)*sqrt(9)", .exact(9)),
            ("a/2", "(a/2)*sqrt(9)", .exact(3)),
            ("f(2)", "f(2)*sqrt(9)", .exact(9))
        ]
        for (original, expectedSource, value) in inputs {
            var tree = FormulaTree.fromSource(original, knownFunctions: engine.functionNames,
                                               customFunctions: engine.customFunctionNames).withInsertionEdges
            XCTAssertEqual(try engine.parse(tree.source), try engine.parse(original))
            let fieldID = try XCTUnwrap(tree.atomIDs.last)
            let field = try XCTUnwrap(tree.node(id: fieldID))
            let target = try tree.insertTemplate(.root,
                at: FormulaTextSelection(id: fieldID, range: NSRange(location: field.text.utf16.count, length: 0)),
                customFunctions: engine.customFunctionNames)
            var radicand = try XCTUnwrap(tree.node(id: target.id))
            radicand.text = "9"
            XCTAssertTrue(tree.replace(id: radicand.id, with: radicand))
            XCTAssertEqual(try engine.parse(tree.source), try engine.parse(expectedSource))
            XCTAssertEqual(try engine.evaluate(tree.source, bindings: bindings), value)
        }
    }
}
