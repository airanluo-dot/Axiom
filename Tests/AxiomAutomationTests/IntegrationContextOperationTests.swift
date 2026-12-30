import Foundation
import XCTest
import AxiomDocument
import AxiomMath
@testable import AxiomAutomation

private struct IntegrationOverrideModule: MathFunctionModule {
    let identifier = "test.integration-override"
    func install(into engine: inout MathEngine) throws {
        engine.registerFunction(name: "sin") { values in
            let x = try values[0].requireReal()
            return .real(x * x)
        }
    }
}

final class IntegrationContextOperationTests: XCTestCase {
    func testDocumentDefinitionUsesSameIntegrandForSymbolicAndDefiniteOperations() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "sin(t)=t^2")])
        let service = AutomationService()
        let request: [String: JSONValue] = ["document": try .from(document), "expression": .string("sin(x)")]
        let symbolic = try service.execute(.init(operation: "integrate", arguments: request))
        let source = try XCTUnwrap(symbolic["expression"].stringValue)
        let value = try service.execute(.init(operation: "evaluate", arguments: [
            "document": .from(document), "expression": .string(source), "variables": .object(["x": .number(2)])
        ]))
        XCTAssertEqual(try value["value"].decode(MathValue.self).requireReal(), 8.0 / 3, accuracy: 1e-14)
        var definite = request; definite["lower"] = .number(0); definite["upper"] = .number(2)
        let numeric = try service.execute(.init(operation: "integrate", arguments: definite)).decode(NumericalResult.self)
        XCTAssertEqual(numeric.value, 8.0 / 3, accuracy: 1e-12)
    }

    func testNativeModuleCannotBeSilentlyReplacedByBuiltinIntegrationRule() throws {
        let service = AutomationService(mathModules: [IntegrationOverrideModule()])
        XCTAssertThrowsError(try service.execute(.init(operation: "integrate", arguments: ["expression": .string("sin(x)")]))) { error in
            XCTAssertEqual((error as? MathError)?.code, "unsupported_operation")
        }
        let numeric = try service.execute(.init(operation: "integrate", arguments: [
            "expression": .string("sin(x)"), "lower": .number(0), "upper": .number(2)
        ])).decode(NumericalResult.self)
        XCTAssertEqual(numeric.value, 8.0 / 3, accuracy: 1e-12)
        let explicit = try service.execute(.init(operation: "integrate", arguments: ["expression": .string("builtin(sin,x)")]))
        let source = try XCTUnwrap(explicit["expression"].stringValue)
        let value = try service.execute(.init(operation: "evaluate", arguments: ["expression": .string(source), "variables": .object(["x": .number(0)])]))
        XCTAssertEqual(try value["value"].decode(MathValue.self).requireReal(), -1, accuracy: 1e-14)
    }
}
