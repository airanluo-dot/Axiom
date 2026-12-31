import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
import Synchronization
import AxiomDocument
import AxiomAutomation
@testable import AxiomApp

final class LocalExplanationTests: XCTestCase {
    private let endpoint = "http://127.0.0.1:1234/v1"

    private func request(document: WorkspaceDocument, enabled: Bool = true, model: String = "local",
                         address: String? = nil) -> LocalExplanationRequest? {
        let block = document.blocks[0]
        let evaluation = WorkspaceEvaluator.evaluate(document)
        return .init(enabled: enabled, document: document, block: block,
                     result: evaluation.results[block.id], endpoint: address ?? endpoint, model: model)
    }

    func testOnlySuccessfulOptedInLearningResultsCanCreateAnExplanation() throws {
        var doc = WorkspaceDocument(blocks: [MathBlock(source: "1/3+1/6")])
        XCTAssertNil(request(document: doc, enabled: false))
        let result = try XCTUnwrap(request(document: doc))
        XCTAssertEqual(result.verifiedResult, "1/2")
        XCTAssertNotEqual(result, request(document: doc, model: "different"))
        XCTAssertNotEqual(result, request(document: doc, address: "http://[::1]:1234/v1"))
        doc.revision = UUID()
        XCTAssertNotEqual(result, request(document: doc))
        doc.mode = .professional
        XCTAssertNil(request(document: doc))
        doc.mode = .learning
        doc.blocks[0].source = "1/0"
        XCTAssertNil(request(document: doc))
        doc.blocks[0].source = "2+3"
        doc.blocks[0].enabled = false
        XCTAssertNil(request(document: doc))
        doc.blocks[0] = MathBlock(kind: .note, source: "2+3")
        XCTAssertNil(request(document: doc))
    }

    func testStaleDocumentOrManualRefreshCannotPublishAResult() throws {
        var document = WorkspaceDocument(blocks: [MathBlock(source: "a*2")], variables: ["a": 5])
        let input = WorkspaceCalculationInput(document: document, refresh: UUID())
        let first = input.evaluate()
        XCTAssertEqual(first.current(for: input)?.results[document.blocks[0].id]?.text, "10")
        XCTAssertNil(first.current(for: .init(document: document, refresh: UUID())))
        var other = document
        other.id = UUID()
        XCTAssertNil(first.current(for: .init(document: other, refresh: input.refresh)))
        // An external writer may forget to renew the revision when editing a dependency.
        document.variables["a"] = 8
        let current = WorkspaceCalculationInput(document: document, refresh: input.refresh)
        XCTAssertNil(first.current(for: current))
        XCTAssertEqual(current.evaluate().current(for: current)?.results[document.blocks[0].id]?.text, "16")
    }

    func testOnlyTheSelectedSourceAndEngineOutputEnterTheMessage() throws {
        let document = WorkspaceDocument(title: "PRIVATE TITLE", blocks: [
            MathBlock(title: "PRIVATE LABEL", source: "1/6+1/3"),
            MathBlock(kind: .note, source: "PRIVATE NOTES")
        ])
        let data = try DocumentCodec.encode(document)
        let input = try XCTUnwrap(request(document: document))
        let request = try LocalExplanationService.completionRequest(for: input, model: " local ")
        XCTAssertEqual(request.url?.absoluteString, endpoint + "/chat/completions")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let body = try XCTUnwrap(request.httpBody)
        let text = String(decoding: body, as: UTF8.self)
        for value in ["PRIVATE", document.id.uuidString, document.revision.uuidString, document.blocks[0].id.uuidString] {
            XCTAssertFalse(text.contains(value))
        }
        let value = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(value["model"] as? String, "local")
        XCTAssertEqual(value["stream"] as? Bool, false)
        let messages = try XCTUnwrap(value["messages"] as? [[String: String]])
        XCTAssertEqual(messages.compactMap { $0["role"] }, ["system", "user"])
        let fields = try JSONDecoder().decode([String:String].self, from: Data(try XCTUnwrap(messages.last?["content"]).utf8))
        XCTAssertEqual(fields, ["expression": "1/6+1/3", "verifiedResult": "1/2"])
        XCTAssertEqual(try DocumentCodec.encode(document), data)
    }

    func testOnlyDirectLoopbackAddressesAreAdmitted() throws {
        for address in [endpoint, "http://LOCALHOST:1234/v1/", "http://[::1]:8000/local", "https://127.0.0.1:9443"] {
            let url = try LocalExplanationService.baseURL(address)
            XCTAssertTrue(["127.0.0.1", "::1", "[::1]"].contains(url.host ?? ""))
        }
        for address in ["", "file:///tmp/examples", "https://example.invalid/v1", "http://localhost.example.invalid/",
                        "http://127.0.0.1:65536/v1", "http://127.0.0.1:0", "http://name@localhost",
                        "http://127.0.0.1/v1?token=abc", "http://[::1]/v1#frag", "http://localhost\\path",
                        "http://127.0.0.1/\nother", "http://0.0.0.0:1234", "http://[::]:1234"] {
            XCTAssertThrowsError(try LocalExplanationService.baseURL(address), address)
        }
    }

    func testRedirectDelegateNeverForwardsTheBody() throws {
        let base = try XCTUnwrap(URL(string: endpoint))
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let response = try XCTUnwrap(HTTPURLResponse(url: base, statusCode: 307, httpVersion: nil, headerFields: nil))
        let task = session.dataTask(with: base)
        defer { task.cancel() } // Never resume a connection in this policy check.
        for target in ["http://127.0.0.1:9000/v1", "https://example.invalid/redirection"] {
            let redirected = URLRequest(url: try XCTUnwrap(URL(string: target)))
            let verdicts = Mutex<[Bool]>([])
            LocalExplanationRedirectPolicy().urlSession(session, task: task, willPerformHTTPRedirection: response,
                                                       newRequest: redirected) { proposed in
                verdicts.withLock { $0.append(proposed == nil) }
            }
            XCTAssertEqual(verdicts.withLock { $0 }, [true])
        }
    }

    func testProtocolParsingReturnsOnlyTextAndCannotMutateTheAuthoritativeValue() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "1/6+1/3")])
        let input = try XCTUnwrap(request(document: document, model: ""))
        // These bytes exercise envelope parsing only. No model runs here.
        let selection = Data(#"{"data":[{"id":" "},{"id":"control"}]}"#.utf8)
        XCTAssertEqual(try LocalExplanationService.modelName(selection), "control")
        let body = try JSONSerialization.data(withJSONObject: [
            "choices": [["message": ["content": "  schema parser control  "]]]
        ])
        XCTAssertEqual(try LocalExplanationService.explanationText(body), "schema parser control")
        XCTAssertEqual(input.verifiedResult, "1/2")
        XCTAssertEqual(WorkspaceEvaluator.evaluate(document).results[document.blocks[0].id]?.text, "1/2")
    }

    func testRejectsWrongEndpointsStatusesEmptyPayloadsAndOversizedReplies() throws {
        let base = try XCTUnwrap(URL(string: endpoint))
        let other = try XCTUnwrap(URL(string: "http://127.0.0.1:4321/v1"))
        for status in [301, 307, 403, 500] {
            let response = try XCTUnwrap(HTTPURLResponse(url: base, statusCode: status, httpVersion: nil, headerFields: nil))
            XCTAssertThrowsError(try LocalExplanationService.validate(response, requested: base))
        }
        let success = try XCTUnwrap(HTTPURLResponse(url: base, statusCode: 200, httpVersion: nil, headerFields: nil))
        try LocalExplanationService.validate(success, requested: base)
        XCTAssertThrowsError(try LocalExplanationService.validate(success, requested: other))
        let bad = Data(repeating: 0, count: LocalExplanationService.responseLimit + 1)
        for input in [Data(), Data("{}".utf8), Data("[]".utf8), bad] {
            XCTAssertThrowsError(try LocalExplanationService.explanationText(input))
            XCTAssertThrowsError(try LocalExplanationService.modelName(input))
        }
        XCTAssertThrowsError(try LocalExplanationService.explanationText(Data(#"{"choices":[{"message":{"content":"  "}}]}"#.utf8)))
        XCTAssertThrowsError(try LocalExplanationService.modelName(Data(#"{"data":[{"id":" "}]} "#.utf8)))
    }
}
