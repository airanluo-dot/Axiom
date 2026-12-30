import Foundation
import XCTest
import AxiomDocument
import AxiomMath
@testable import AxiomAutomation

private struct TabularImporter: DataImporterModule {
    let identifier = "test.tabular"
    let supportedExtensions: Set<String> = ["sampledata"]
    func importData(_ data: Data) throws -> JSONValue {
        guard let source = String(data: data, encoding: .utf8) else { throw AutomationError.invalidArgument("UTF-8 data required") }
        let table = try DelimitedText.decode(source, delimiter: ";")
        return try .from(WorkspaceDocument(title: "Imported source", blocks: [MathBlock(kind: .table, table: table)]))
    }
}
private struct SharedPlotTool: PlotAlgorithmModule {
    var descriptor: ToolDescriptor { ToolRegistry.tool("test.plotValue", "Evaluate a sample with the supplied plot context.", properties: ["x": ToolRegistry.number], math: true) }
    func plot(in document: WorkspaceDocument, engine: MathEngine, arguments: [String: JSONValue]) throws -> JSONValue {
        .number(try engine.evaluateReal("f(x)", variables: ["x": arguments.number("x")]))
    }
}

final class ExtensionHostTests: XCTestCase {
    func testImporterRunsThroughSharedValidationAndCapabilityDiscovery() throws {
        let service = AutomationService(importers: [TabularImporter()])
        let result = try service.execute(.init(operation: "import", arguments: ["format": .string("sampledata"), "text": .string("x;y\n1;2\n3;4")])).decode(WorkspaceDocument.self)
        XCTAssertEqual(result.blocks.first?.table?.rows, [["1", "2"], ["3", "4"]])
        let capabilities = try service.execute(.init(operation: "capabilities"))
        XCTAssertEqual(capabilities["importers"].arrayValue?.first?["identifier"], .string("test.tabular"))
        XCTAssertThrowsError(try service.execute(.init(operation: "import", arguments: ["format": .string("sampledata"), "text": .string("x;y\n1;2"), "importer": .string("missing")])))
    }
    func testPlotExtensionReceivesDocumentFunctionsAndVariableOverrides() throws {
        let service = AutomationService(plotModules: [SharedPlotTool()])
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=2"), MathBlock(source: "f(x)=a*x")])
        let response = try service.execute(.init(operation: "test.plotValue", arguments: ["document": .from(document), "variables": .object(["a": .number(3)]), "x": .number(4)]))
        XCTAssertEqual(response, .number(12))
        XCTAssertTrue(service.toolDescriptors.contains { $0.name == "test.plotValue" })
    }
    func testFunctionManifestImportsAsEditableVerifiedDefinitions() throws {
        let manifest = FunctionPluginManifest(identifier: "test.local", version: "1.0.0", license: "MIT", functions: [.init(name: "f", parameters: ["x"], expression: "x^2+1")])
        let text = String(decoding: try JSONEncoder().encode(manifest), as: UTF8.self)
        let service = AutomationService()
        let document = try service.execute(.init(operation: "import", arguments: ["format": .string("json"), "text": .string(text)])).decode(WorkspaceDocument.self)
        XCTAssertEqual(try service.execute(.init(operation: "evaluate", arguments: ["document": .from(document), "expression": .string("f(3)")]))["text"], .string("10"))
        XCTAssertTrue(document.blocks.contains { $0.kind == .note && $0.source.contains("MIT") })
    }
}
