import Foundation
import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class NaturalPrecisionContextTests: XCTestCase {
    private let service = AutomationService()

    private var document: WorkspaceDocument {
        WorkspaceDocument(mode: .professional, blocks: [
            MathBlock(source: "a=2"), MathBlock(source: "f(t)=a*t")
        ], settings: .init(precision: 50))
    }

    private func interpret(_ text: String, digits: Int, extra: [String: JSONValue] = [:]) throws -> AutomationRequest {
        var args: [String: JSONValue] = ["document": try .from(document), "text": .string(text),
                                         "digits": .number(Double(digits))]
        args.merge(extra) { _, new in new }
        let raw = try service.execute(.init(operation: "natural.interpret", arguments: args))
        let result = try raw.decode(AutomationRequest.self)
        XCTAssertEqual(result.arguments["digits"], args["digits"])
        XCTAssertEqual(result.arguments["document"], args["document"])
        XCTAssertEqual(try service.execute(result), try service.execute(.init(operation: "natural", arguments: args)))
        return result
    }

    func testIntegralResolvesFunctionAndEndpointInBothLanguages() throws {
        for text in ["integrate f(x) from 0 to a", "计算积分 f(x) 从 0 到 a 关于 x"] {
            let request = try interpret(text, digits: 50)
            XCTAssertEqual(request.operation, "integrate.improper")
            XCTAssertEqual(request.arguments["upper"], .number(2))
            let result = try service.execute(request)
            XCTAssertEqual(result["converged"], .bool(true))
            XCTAssertEqual(try XCTUnwrap(result["value"].numberValue), 4, accuracy: 1e-10)
            XCTAssertNil(result["decimal"].stringValue)
        }
    }

    func testSolveRetainsExactCoefficientAndCompletenessAcrossPrecisionSelections() throws {
        for digits in [1, 15, 50, 256] {
            for text in ["solve x=a for x in [0,4]", "解方程 x=a 关于 x"] {
                let request = try interpret(text, digits: digits)
                let result = try service.execute(request)
                XCTAssertEqual(result["isComplete"], .bool(true))
                XCTAssertEqual(result["exactRoots"], .array([.string("2")]))
                XCTAssertNil(result["decimal"].stringValue)
            }
        }
    }

    func testExplicitBindingsOverrideDocumentValuesInTheIntegralAndItsBounds() throws {
        let request = try interpret("integrate a*x from 0 to a", digits: 80,
                                    extra: ["variables": .object(["a": .number(3)])])
        XCTAssertEqual(request.arguments["upper"], .number(3))
        XCTAssertEqual(try XCTUnwrap(service.execute(request)["value"].numberValue), 13.5, accuracy: 1e-10)
    }

    func testScalarModeDefersUnrelatedOutOfRangeBinaryDefinitions() throws {
        var workspace = document
        workspace.blocks.append(MathBlock(source: "large=exp(1000)"))
        let result = try service.execute(.init(operation: "natural", arguments: [
            "document": try .from(workspace), "text": .string("请计算 a/3"), "digits": .number(50)
        ]))
        XCTAssertEqual(result["decimal"], .string("0." + String(repeating: "6", count: 49) + "7"))
    }

    func testInvalidPrecisionDoesNotDependOnTheInterpretedOperation() {
        for operation in ["natural", "natural.interpret"] {
            for digits in [0.0, 1.5, 257] {
                XCTAssertThrowsError(try service.execute(.init(operation: operation, arguments: [
                    "text": .string("solve x=1 for x"), "digits": .number(digits)
                ])))
            }
        }
    }
}
