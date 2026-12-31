import Foundation
import XCTest
import AxiomRecognition
@testable import AxiomAutomation

@MainActor
final class FormulaRecognitionOperationTests: XCTestCase {
    func testDefaultTextAndStrokeConfigurationsStayCompatible() async throws {
        let image = try RecognitionOperationConfiguration(["imageBase64": .string("")])
        XCTAssertEqual(image.source, "imageBase64"); XCTAssertEqual(image.imageMode, .text)
        XCTAssertEqual(image.languages, []); XCTAssertNil(image.formulaOptions)
        let drawing = try RecognitionOperationConfiguration([
            "drawing": .object([:]), "imageMode": .string("text"),
            "languages": .array([.string("zh-Hans"), .string("en")])
        ])
        XCTAssertEqual(drawing.source, "drawing"); XCTAssertEqual(drawing.imageMode, .text)
        XCTAssertEqual(drawing.languages, ["zh-Hans", "en"]); XCTAssertNil(drawing.formulaOptions)
    }

    func testFormulaBudgetsRetainDefaultsAndExactBounds() async throws {
        let defaults = try RecognitionOperationConfiguration([
            "path": .string("formula.png"), "imageMode": .string("formula"), "languages": .array([])
        ])
        XCTAssertEqual(defaults.imageMode, .formula)
        XCTAssertEqual(defaults.formulaOptions, FormulaRecognitionOptions(maxSteps: 1024, timeoutSeconds: 120))
        for (steps, seconds) in [(1, 0.001), (1024, 120.0)] {
            let value = try RecognitionOperationConfiguration([
                "imageBase64": .string(""), "imageMode": .string("formula"),
                "maxSteps": .number(Double(steps)), "timeoutSeconds": .number(seconds)
            ])
            XCTAssertEqual(value.formulaOptions, FormulaRecognitionOptions(maxSteps: steps, timeoutSeconds: seconds))
        }
    }

    func testFormulaDrawingUsesExplicitModeAndTheSameModelBudgets() async throws {
        let defaults = try RecognitionOperationConfiguration([
            "drawing": .object([:]), "imageMode": .string("formula")
        ])
        XCTAssertEqual(defaults.source, "drawing")
        XCTAssertEqual(defaults.imageMode, .formula)
        XCTAssertEqual(defaults.languages, [])
        XCTAssertEqual(defaults.formulaOptions, FormulaRecognitionOptions())
        let bounded = try RecognitionOperationConfiguration([
            "drawing": .object([:]), "imageMode": .string("formula"),
            "maxSteps": .number(1), "timeoutSeconds": .number(0.001), "languages": .array([])
        ])
        XCTAssertEqual(bounded.formulaOptions, FormulaRecognitionOptions(maxSteps: 1, timeoutSeconds: 0.001))
        XCTAssertThrowsError(try RecognitionOperationConfiguration([
            "drawing": .object([:]), "imageBase64": .string(""), "imageMode": .string("formula")
        ]))
    }

    func testInvalidModeAndBudgetsAreRejectedBeforeFileOrDrawingAccess() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Axiom-Recognition-\(UUID().uuidString)")
        let service = AutomationService(rootURL: root)
        let invalid: [([String: JSONValue], String)] = [
            (["imageMode": .string("automatic")], "imageMode"),
            (["imageMode": .number(1)], "imageMode"),
            (["imageMode": .string("formula"), "languages": .array([.string("en")])], "languages"),
            (["imageMode": .string("formula"), "maxSteps": .number(0)], "maxSteps"),
            (["imageMode": .string("formula"), "maxSteps": .number(1025)], "maxSteps"),
            (["imageMode": .string("formula"), "maxSteps": .number(1.5)], "maxSteps"),
            (["imageMode": .string("formula"), "maxSteps": .bool(true)], "maxSteps"),
            (["imageMode": .string("formula"), "maxSteps": .number(.infinity)], "maxSteps"),
            (["imageMode": .string("formula"), "timeoutSeconds": .number(0)], "timeoutSeconds"),
            (["imageMode": .string("formula"), "timeoutSeconds": .number(-1)], "timeoutSeconds"),
            (["imageMode": .string("formula"), "timeoutSeconds": .number(120.001)], "timeoutSeconds"),
            (["imageMode": .string("formula"), "timeoutSeconds": .number(.infinity)], "timeoutSeconds"),
            (["imageMode": .string("formula"), "timeoutSeconds": .number(.nan)], "timeoutSeconds"),
            (["maxSteps": .number(1)], "imageMode formula"),
            (["imageMode": .string("text"), "timeoutSeconds": .number(1)], "imageMode formula"),
            (["imageMode": .string("formula"), "modelDirectory": .string("/untrusted/model")], "modelDirectory"),
            (["languages": .array([.number(1)])], "languages")
        ]
        for (options, field) in invalid {
            var arguments = options
            arguments["path"] = .string("../must-not-be-read.png")
            do {
                _ = try await service.executeAsync(.init(operation: "recognize", arguments: arguments))
                XCTFail("Invalid \(field) unexpectedly reached recognition")
            } catch AutomationError.invalidArgument(let message) {
                XCTAssertTrue(message.contains(field), message)
            } catch {
                XCTFail("Options must fail before path authorization or I/O: \(error)")
            }
        }
        let drawingOptions: [([String: JSONValue], String)] = [
            (["maxSteps": .number(1)], "imageMode formula"),
            (["timeoutSeconds": .number(1)], "imageMode formula"),
            (["imageMode": .string("formula"), "maxSteps": .number(0)], "maxSteps"),
            (["imageMode": .string("formula"), "timeoutSeconds": .number(0)], "timeoutSeconds"),
            (["imageMode": .string("formula"), "languages": .array([.string("en")])], "languages"),
            (["imageMode": .string("formula"), "modelDirectory": .string("/untrusted/model")], "modelDirectory")
        ]
        for (options, field) in drawingOptions {
            var arguments = options
            arguments["drawing"] = .string("invalid drawing that must not be decoded")
            do {
                _ = try await service.executeAsync(.init(operation: "recognize", arguments: arguments))
                XCTFail("Invalid formula drawing options must fail before decoding")
            } catch AutomationError.invalidArgument(let message) {
                XCTAssertTrue(message.contains(field), message)
            } catch { XCTFail("Mode validation must precede drawing decoding: \(error)") }
        }
    }

    func testInvalidStrokeSamplesFailBeforePlatformOrModelDiscovery() async throws {
        let id = UUID(uuidString: "9D09718A-82BE-4CEB-8F0A-1C920ABAD111")!
        let stroke = RecognitionStroke(id: id, points: [.init(x: 0, y: 0, time: 0), .init(x: 10, y: 20, time: 0.1)])
        let invalid = [
            StrokeDrawing(),
            StrokeDrawing(schemaVersion: 2, strokes: [stroke]),
            StrokeDrawing(coordinateUnit: "pixels", strokes: [stroke]),
            StrokeDrawing(origin: "bottomLeft", strokes: [stroke]),
            StrokeDrawing(strokes: [stroke, stroke]),
            StrokeDrawing(strokes: [.init(id: id, points: [.init(x: 0, y: 0, time: 1), .init(x: 1, y: 1, time: 0)])]),
            StrokeDrawing(strokes: [.init(id: id, points: [.init(x: 10_000_001, y: 0)])])
        ]
        for drawing in invalid {
            // The same public stroke validity requirements apply to both
            // modes, without requiring an OS model to reject invalid samples.
            for mode in ["text", "formula"] {
                do {
                    _ = try await AutomationService().executeAsync(.init(operation: "recognize", arguments: [
                        "drawing": try .from(drawing), "imageMode": .string(mode)
                    ]))
                    XCTFail("Invalid source samples must not reach \(mode) recognition")
                } catch RecognitionError.invalidDrawing {
                } catch { XCTFail("Expected shared stroke validation, received \(error)") }
            }
        }
    }

    func testFormulaDispatchUsesSharedImageGuardAndExistingRootScope() async {
        let service = AutomationService()
        do {
            _ = try await service.executeAsync(.init(operation: "recognize", arguments: [
                "imageBase64": .string(""), "imageMode": .string("formula"),
                "maxSteps": .number(1), "timeoutSeconds": .number(0.001)
            ]))
            XCTFail("Empty data must reach the shared formula image guard")
        } catch RecognitionError.invalidImage {
            // This guard precedes model loading and is real on every platform.
        } catch { XCTFail("Expected the formula engine's image validation: \(error)") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Axiom-Recognition-\(UUID().uuidString)")
        do {
            _ = try await AutomationService(rootURL: root).executeAsync(.init(operation: "recognize", arguments: [
                "path": .string("../outside.png"), "imageMode": .string("formula")
            ]))
            XCTFail("Formula images must obey the same root scope")
        } catch AutomationError.pathOutsideRoot {
        } catch { XCTFail("Expected the existing path-scope guard: \(error)") }
    }

    func testMachineSchemaDescribesModeBudgetsAndConditionalInputs() async throws {
        let descriptor = try XCTUnwrap(ToolRegistry.recognitionTools.first { $0.name == "recognize" })
        let schema = descriptor.inputSchema, properties = schema["properties"]
        XCTAssertEqual(properties["imageMode"]["enum"], .array([.string("text"), .string("formula")]))
        XCTAssertEqual(properties["imageMode"]["default"], .string("text"))
        XCTAssertEqual(properties["maxSteps"]["type"], .string("integer"))
        XCTAssertEqual(properties["maxSteps"]["minimum"], .number(1))
        XCTAssertEqual(properties["maxSteps"]["maximum"], .number(1024))
        XCTAssertEqual(properties["timeoutSeconds"]["exclusiveMinimum"], .number(0))
        XCTAssertEqual(properties["timeoutSeconds"]["maximum"], .number(120))
        XCTAssertEqual(properties["modelDirectory"], .null)
        XCTAssertEqual(schema["additionalProperties"], .bool(false))
        XCTAssertEqual(schema["oneOf"].arrayValue?.count, 3)
        XCTAssertEqual(schema["allOf"].arrayValue?.count, 2)
        let formulaRule = try XCTUnwrap(schema["allOf"].arrayValue?.first)
        XCTAssertEqual(formulaRule["then"]["not"], .null, "Formula drawings are now an explicit supported source")
        XCTAssertEqual(formulaRule["then"]["properties"]["languages"]["maxItems"], .number(0))
        XCTAssertTrue(properties["drawing"]["description"].stringValue?.contains("strokes") == true)
        XCTAssertTrue(descriptor.description.contains("formulaDrawing"))
    }

    #if os(macOS)
    func testNativeMCPReturnsTheSharedValidationErrorWithoutReadingAnImage() async throws {
        guard AxiomRecognitionEngine.isAvailable else { throw XCTSkip("Native recognition is unavailable on this OS") }
        var connection = MCPConnection()
        _ = await connection.handleAsync(.object([
            "jsonrpc": .string("2.0"), "id": .number(1), "method": .string("initialize"),
            "params": .object(["protocolVersion": .string("2025-11-25"), "capabilities": .object([:]),
                               "clientInfo": .object(["name": .string("formula-validation-test"), "version": .string("1")])])
        ]))
        _ = await connection.handleAsync(.object(["jsonrpc": .string("2.0"), "method": .string("notifications/initialized")]))
        let reply = await connection.handleAsync(.object([
            "jsonrpc": .string("2.0"), "id": .number(2), "method": .string("tools/call"),
            "params": .object(["name": .string("recognize"), "arguments": .object([
                "path": .string("/missing-recognition-fixture.png"), "imageMode": .string("formula"), "maxSteps": .number(0)
            ])])
        ]))
        let result = try XCTUnwrap(reply)["result"]
        XCTAssertEqual(result["isError"], .bool(true))
        XCTAssertTrue(result["structuredContent"]["error"]["message"].stringValue?.contains("maxSteps") == true)
        let textBlock = try XCTUnwrap(result["content"].arrayValue?.first)
        let text = try XCTUnwrap(textBlock["text"].stringValue)
        XCTAssertEqual(try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)), result["structuredContent"]["error"])

        let drawingReply = await connection.handleAsync(.object([
            "jsonrpc": .string("2.0"), "id": .number(3), "method": .string("tools/call"),
            "params": .object(["name": .string("recognize"), "arguments": .object([
                "drawing": try .from(StrokeDrawing()), "imageMode": .string("formula")
            ])])
        ]))
        let drawingResult = try XCTUnwrap(drawingReply)["result"]
        XCTAssertEqual(drawingResult["isError"], .bool(true))
        XCTAssertTrue(drawingResult["structuredContent"]["error"]["message"].stringValue?.contains("no strokes") == true)
        let drawingTextBlock = try XCTUnwrap(drawingResult["content"].arrayValue?.first)
        let drawingText = try XCTUnwrap(drawingTextBlock["text"].stringValue)
        XCTAssertEqual(try JSONDecoder().decode(JSONValue.self, from: Data(drawingText.utf8)), drawingResult["structuredContent"]["error"])
    }
    #endif
}
