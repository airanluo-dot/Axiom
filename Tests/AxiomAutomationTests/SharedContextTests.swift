import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

private struct CubeFunction: MathFunctionModule {
    let identifier = "test.cube"
    func install(into engine: inout MathEngine) throws {
        engine.registerFunction(name: "cube") { values in
            guard values.count == 1 else { throw AutomationError.invalidArgument("cube requires one argument") }
            let value = try values[0].requireReal()
            return .real(value * value * value)
        }
    }
}

private struct CubeTool: AlgorithmModule {
    var descriptor: ToolDescriptor { ToolRegistry.tool("test.cube", "Calculate the cube with the shared function extension.", properties: ["value": ToolRegistry.number], required: ["value"]) }
    func execute(arguments: [String: JSONValue]) throws -> JSONValue {
        var engine = MathEngine()
        try CubeFunction().install(into: &engine)
        return .number(try engine.evaluateReal("cube(x)", variables: ["x": arguments.number("value")]))
    }
}

final class SharedContextTests: XCTestCase {
    func testUnicodeDependenciesAndAgentVariableEditsUseOneIdentity() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "θ=α+1"), MathBlock(source: "α=2"), MathBlock(source: "φ(t)=θ*t"), MathBlock(source: "φ(3)")])
        let result = WorkspaceEvaluator.evaluate(document)
        XCTAssertTrue(result.diagnostics.isEmpty)
        XCTAssertEqual(result.results[document.blocks[3].id]?.value?.realValue, 9)
        let changed = try AutomationService().execute(.init(operation: "document.edit", arguments: ["document": .from(document), "action": .string("setVariable"), "name": .string("theta"), "value": .number(5)] )).decode(WorkspaceDocument.self)
        XCTAssertTrue(changed.blocks[0].source.hasPrefix("θ="))
        XCTAssertEqual(WorkspaceEvaluator.evaluate(changed).results[changed.blocks[3].id]?.value?.realValue, 15)
        let next = try WorkspaceEvaluator.performAction("θ -> theta+1", in: changed)
        XCTAssertEqual(next.variables["theta"], 6)
        XCTAssertEqual(WorkspaceEvaluator.evaluate(next).results[next.blocks[3].id]?.value?.realValue, 18)
        let duplicate = WorkspaceDocument(blocks: [MathBlock(source: "θ=1"), MathBlock(source: "theta=2")])
        XCTAssertThrowsError(try WorkspaceEvaluator.makeEngine(duplicate))
        XCTAssertThrowsError(try WorkspaceEvaluator.makeEngine(WorkspaceDocument(variables: ["θ": 1, "theta": 2])))
    }
    func testPlotsRetainExactConstantsAndTextColumnsDoNotDisableMath() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=10^20"), MathBlock(kind: .table, table: TableData(columns: ["label", "samples"], rows: [["first", "1"], ["second", "2"]]))])
        let output = try AutomationService().execute(.init(operation: "plot2d", arguments: ["expression": .string("(a+1)-a"), "document": .from(document)]))
        let points = output["curve"]["segments"].arrayValue?.flatMap { $0.arrayValue ?? [] } ?? []
        XCTAssertFalse(points.isEmpty)
        XCTAssertTrue(points.allSatisfy { $0["y"].numberValue == 1 })
    }
    func testActionUpdatesItsVisibleDefinitionAndAnsTracksDefinitions() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=1"), MathBlock(source: "ans+1")])
        XCTAssertEqual(WorkspaceEvaluator.evaluate(document).results[document.blocks[1].id]?.value?.realValue, 2)
        let first = try WorkspaceEvaluator.performAction("a -> a+1", in: document)
        let second = try WorkspaceEvaluator.performAction("a -> a+1", in: first)
        XCTAssertEqual(WorkspaceEvaluator.evaluate(second).results[document.blocks[0].id]?.value?.realValue, 3)
    }
    func testHighPrecisionDocumentDoesNotEvaluateDefinitionsAsBinary64First() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=exp(1000)")])
        let output = try AutomationService().execute(.init(operation: "evaluate", arguments: ["expression": .string("a"), "digits": .number(30), "document": .from(document)]))
        XCTAssertTrue(try XCTUnwrap(output["decimal"].stringValue).hasPrefix("1970071114017046993888879352243323125316937985323"))
    }
    func testHighPrecisionWorkspacePreservesSourceDependencies() throws {
        var document = WorkspaceDocument(blocks: [MathBlock(source: "a=sqrt(2)"), MathBlock(source: "a^2")])
        document.mode = .professional
        document.settings.precision = 50
        let evaluation = WorkspaceEvaluator.evaluate(document)
        XCTAssertTrue(evaluation.results[document.blocks[0].id]?.text.hasPrefix("1.4142135623730950488016887242096980785696718753769") == true)
        XCTAssertEqual(evaluation.results[document.blocks[1].id]?.text, "2." + String(repeating: "0", count: 50))
        let result = try AutomationService().execute(.init(operation: "evaluate", arguments: ["expression": .string("a^2"), "digits": .number(50), "document": .from(document)]))
        XCTAssertEqual(result["decimal"], .string("2." + String(repeating: "0", count: 50)))
    }
    func testPlotUsesCustomFunctionsAndExplicitVariableContext() throws {
        let function: JSONValue = .object(["name": .string("f"), "parameters": .array([.string("x")]), "expression": .string("a*x")])
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=1")])
        let output = try AutomationService().execute(.init(operation: "plot2d", arguments: ["expression": .string("f(x)"), "document": .from(document), "variables": .object(["a": .number(3)]), "functions": .array([function]), "bounds": .object(["xMin": .number(-1), "xMax": .number(1), "yMin": .number(-4), "yMax": .number(4)])]))
        let points = output["curve"]["segments"].arrayValue?.flatMap { $0.arrayValue ?? [] } ?? []
        XCTAssertFalse(points.isEmpty)
        for point in points {
            XCTAssertEqual(try XCTUnwrap(point["y"].numberValue), 3 * (try XCTUnwrap(point["x"].numberValue)), accuracy: 1e-10)
        }
    }
    func testNativeExtensionIsDiscoverableAndCallableThroughMCP() throws {
        let service = AutomationService(modules: [CubeTool()], mathModules: [CubeFunction()])
        let doc = WorkspaceDocument(blocks: [MathBlock(source: "f(x)=cube(x)+1"), MathBlock(source: "f(2)")])
        let evaluation = try service.execute(.init(operation: "document.evaluate", arguments: ["document": .from(doc)]))
        let block = try evaluation["results"][doc.blocks[1].id.uuidString].decode(BlockEvaluation.self)
        XCTAssertEqual(block.value?.realValue, 9)
        var connection = MCPConnection(service: service)
        _ = connection.handle(.object(["jsonrpc": .string("2.0"), "id": .number(1), "method": .string("initialize"), "params": .object(["protocolVersion": .string("2025-11-25"), "clientInfo": .object(["name": .string("extension-test"), "version": .string("1")]), "capabilities": .object([:])])]))
        _ = connection.handle(.object(["jsonrpc": .string("2.0"), "method": .string("notifications/initialized")]))
        let listed = connection.handle(.object(["jsonrpc": .string("2.0"), "id": .number(2), "method": .string("tools/list")]))
        XCTAssertTrue(listed?["result"]["tools"].arrayValue?.contains { $0["name"] == .string("test.cube") } == true)
        let result = connection.handle(.object(["jsonrpc": .string("2.0"), "id": .number(3), "method": .string("tools/call"), "params": .object(["name": .string("test.cube"), "arguments": .object(["value": .number(2)])])]))
        XCTAssertEqual(result?["result"]["structuredContent"]["result"], .number(8))
    }
}
