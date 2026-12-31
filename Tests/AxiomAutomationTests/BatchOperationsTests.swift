import AxiomDocument
import Foundation
import XCTest
@testable import AxiomAutomation

final class BatchOperationsTests: XCTestCase {
    private struct Stop: AlgorithmModule {
        let descriptor = ToolDescriptor(name: "stop.test", title: "Stop", description: "Cancel the current test operation",
                                        inputSchema: .object([:]), annotations: .object([:]))
        func execute(arguments: [String: JSONValue]) throws -> JSONValue { throw CancellationError() }
    }

    func testSyncAndAsyncRetainResultsAroundInvalidRowsAndPreserveSourceDiagnostics() async throws {
        let service = AutomationService()
        let syntax = AutomationRequest(operation: "evaluate", arguments: ["expression": .string("1+)")])
        let nested = AutomationRequest(operation: "batch", arguments: ["requests": .array([try .from(syntax)])])
        let success = AutomationRequest(operation: "evaluate", arguments: ["expression": .string("1/6+1/3")])
        let items: [JSONValue] = try [.from(success), .null, .from(nested), .from(syntax), .from(success)]
        let request = AutomationRequest(operation: "batch", arguments: ["requests": .array(items)])
        let sync = try service.execute(request)
        let asyncValue = try await service.executeAsync(request)
        XCTAssertEqual(sync, asyncValue)
        XCTAssertEqual(sync["atomic"], .bool(false))
        let rows = try XCTUnwrap(sync["results"].arrayValue)
        XCTAssertEqual(rows.map { $0["ok"] }, [.bool(true),.bool(false),.bool(false),.bool(false),.bool(true)])
        XCTAssertEqual(rows.first?["result"]["text"], .string("1/2"))
        XCTAssertEqual(rows.first, rows.last)
        XCTAssertEqual(rows[1]["error"]["code"], .string("invalid_batch_item"))
        XCTAssertEqual(rows[2]["error"]["field"], .string("operation"))
        XCTAssertEqual(rows[3]["error"]["sourceRange"]["unit"], .string("utf8"))
        for index in 1...3 {
            XCTAssertEqual(rows[index]["error"]["requestIndex"], .number(Double(index + 1)))
        }
    }

    func testCancellationIsNotConvertedToARecoverableEntryOrFollowedByWrites() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = AutomationService(rootURL: root, modules: [Stop()])
        let stop = AutomationRequest(operation: "stop.test")
        let later = AutomationRequest(operation: "document.create", arguments: ["path": .string("unwanted.axiom")])
        for inputs in [[stop], [stop,later]] {
            let request = AutomationRequest(operation: "batch", arguments: ["requests": try .from(inputs)])
            XCTAssertThrowsError(try service.execute(request)) { XCTAssertTrue($0 is CancellationError) }
            do { _ = try await service.executeAsync(request); XCTFail("Ignored cancellation") }
            catch is CancellationError { }
        }
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    func testMaximumCountIsCheckedBeforeExecutingTheFirstOperation() throws {
        let service = AutomationService(modules: [Stop()])
        let entry = try JSONValue.from(AutomationRequest(operation: "stop.test"))
        XCTAssertThrowsError(try service.execute(.init(operation: "batch", arguments: [
            "requests": .array(Array(repeating: entry, count: 1_001))
        ]))) { error in
            guard case AutomationError.invalidArgument = error else { return XCTFail("Executed an oversized input") }
        }
    }

    func testLiveSchemaDescribesOrderingAndBothResultVariants() throws {
        let tool = try XCTUnwrap(AutomationService().toolDescriptors.first { $0.name == "batch" })
        XCTAssertEqual(tool.inputSchema["properties"]["requests"]["maxItems"], .number(1_000))
        XCTAssertEqual(tool.inputSchema["properties"]["requests"]["items"]["required"],
                       .array([.string("operation"), .string("arguments")]))
        let output = try XCTUnwrap(tool.outputSchema)
        XCTAssertEqual(output["properties"]["atomic"]["const"], .bool(false))
        let variants = try XCTUnwrap(output["properties"]["results"]["items"]["oneOf"].arrayValue)
        XCTAssertEqual(variants.count, 2)
        XCTAssertEqual(variants[1]["properties"]["error"]["properties"]["requestIndex"]["minimum"], .number(1))
        XCTAssertEqual(tool.annotations["readOnlyHint"], .bool(false))
    }
}
