import XCTest
import AxiomDocument
@testable import AxiomAutomation

final class AutomationTests: XCTestCase {
    func testSharedExactEvaluationAndTypedFailure() throws {
        let service = AutomationService()
        XCTAssertEqual(try service.execute(.init(operation: "evaluate", arguments: ["expression": .string("1/3+1/6")]))["text"], .string("1/2"))
        XCTAssertThrowsError(try service.execute(.init(operation: "evaluate", arguments: ["expression": .string("1/0")])))
    }
    func testForwardDefinitionsAndCycleDiagnostics() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=b+1"), MathBlock(source: "b=2"), MathBlock(source: "a^2")])
        let results = WorkspaceEvaluator.evaluate(document)
        XCTAssertTrue(results.diagnostics.isEmpty)
        XCTAssertEqual(results.results[document.blocks[2].id]?.value?.realValue, 9)
        let cyclic = WorkspaceDocument(blocks: [MathBlock(source: "a=b+1"), MathBlock(source: "b=a+1")])
        XCTAssertFalse(WorkspaceEvaluator.evaluate(cyclic).diagnostics.isEmpty)
    }
    func testForwardFunctionsUseSameParserInWorkspaceAndAPI() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "f(x)=k(x)+1"), MathBlock(source: "k(x)=2*x"), MathBlock(source: "f(3)")])
        let result = WorkspaceEvaluator.evaluate(document)
        XCTAssertTrue(result.diagnostics.isEmpty)
        XCTAssertEqual(result.results[document.blocks[2].id]?.value?.realValue, 7)
        let functions: JSONValue = .array([
            .object(["name": .string("f"), "parameters": .array([.string("x")]), "expression": .string("k(x)+1")]),
            .object(["name": .string("k"), "parameters": .array([.string("x")]), "expression": .string("2*x")])
        ])
        XCTAssertEqual(try AutomationService().execute(.init(operation: "evaluate", arguments: ["expression": .string("f(3)"), "functions": functions]))["text"], .string("7"))
    }
    func testJSONIntegerConversionRejectsOutOfRangeWithoutTrapping() throws {
        XCTAssertThrowsError(try ["n": JSONValue.number(Double(Int.max))].integer("n", range: 0...Int.max))
        XCTAssertEqual(try ["n": JSONValue.number(42)].integer("n"), 42)
    }
    func testActionsUsePreviousSnapshot() throws {
        let document = WorkspaceDocument(variables: ["a": 2, "b": 5])
        let next = try WorkspaceEvaluator.performAction("a -> a+1; b -> a*2", in: document)
        XCTAssertEqual(next.variables["a"], 3); XCTAssertEqual(next.variables["b"], 4)
    }
    func testFileAccessScope() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = AutomationService(rootURL: root)
        XCTAssertThrowsError(try service.execute(.init(operation: "document.create", arguments: ["path": .string("../escape.axiom")])) )
        let created = try service.execute(.init(operation: "document.create", arguments: ["path": .string("study.axiom"), "title": .string("Test")]))
        XCTAssertEqual(created["title"], .string("Test"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("study.axiom").path))
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("outside"), withDestinationURL: outside)
        XCTAssertThrowsError(try service.execute(.init(operation: "document.create", arguments: ["path": .string("outside/escape.axiom")])))
        let absolute = root.appendingPathComponent("absolute.axiom").path
        _ = try service.execute(.init(operation: "document.create", arguments: ["path": .string(absolute)]))
    }
    func testMCPHandshakeAndMathErrors() throws {
        var connection = MCPConnection()
        let early = connection.handle(.object(["jsonrpc": .string("2.0"), "id": .number(1), "method": .string("tools/list")]))
        XCTAssertEqual(early?["error"]["code"], .number(-32002))
        let initialized = connection.handle(.object(["jsonrpc": .string("2.0"), "id": .number(2), "method": .string("initialize"), "params": .object(["protocolVersion": .string("2025-11-25"), "clientInfo": .object(["name": .string("test"), "version": .string("1")]), "capabilities": .object([:])])]))
        XCTAssertEqual(initialized?["result"]["protocolVersion"], .string("2025-11-25"))
        XCTAssertNil(connection.handle(.object(["jsonrpc": .string("2.0"), "method": .string("notifications/initialized")])))
        let call: JSONValue = .object(["jsonrpc": .string("2.0"), "id": .string("exact"), "method": .string("tools/call"), "params": .object(["name": .string("evaluate"), "arguments": .object(["expression": .string("2+2")])])])
        let result = connection.handle(call)
        XCTAssertEqual(result?["id"], .string("exact")); XCTAssertEqual(result?["result"]["isError"], .bool(false))
        XCTAssertEqual(result?["result"]["structuredContent"]["text"], .string("4"))
    }
    func testAsyncMCPUsesTheSameProtocolValidationAndEngine() async throws {
        var connection = MCPConnection()
        _ = await connection.handleAsync(.object(["jsonrpc": .string("2.0"), "id": .number(1), "method": .string("initialize"), "params": .object(["protocolVersion": .string("2025-11-25"), "clientInfo": .object(["name": .string("async-test"), "version": .string("1")]), "capabilities": .object([:])])]))
        _ = await connection.handleAsync(.object(["jsonrpc": .string("2.0"), "method": .string("notifications/initialized")]))
        let invalid = await connection.handleAsync(.object(["jsonrpc": .string("2.0"), "id": .number(2), "method": .string("tools/list"), "params": .array([])]))
        XCTAssertEqual(invalid?["error"]["code"], .number(-32602))
        let value = await connection.handleAsync(.object(["jsonrpc": .string("2.0"), "id": .number(3), "method": .string("tools/call"), "params": .object(["name": .string("evaluate"), "arguments": .object(["expression": .string("1/3+1/6")])])]))
        XCTAssertEqual(value?["result"]["structuredContent"]["text"], .string("1/2"))
    }
    func testMathMLStructuralRoundtrip() throws {
        let engine = try AutomationService().engine([:]), source = "(x^2+1)/(x-2)"
        let encoded = MathMarkup.mathML(try engine.parse(source)), decoded = try MathMarkup.parseMathML(encoded)
        XCTAssertEqual(try engine.evaluateReal(decoded, variables: ["x": 3]), try engine.evaluateReal(source, variables: ["x": 3]), accuracy: 1e-12)
    }
    func testUnitsRejectDimensionMismatch() throws {
        XCTAssertEqual(try UnitConversions.convert(32, from: "F", to: "C"), 0, accuracy: 1e-12)
        XCTAssertEqual(try UnitConversions.convert(1, from: "in", to: "cm"), 2.54, accuracy: 1e-12)
        XCTAssertThrowsError(try UnitConversions.convert(1, from: "kg", to: "s"))
    }
}
