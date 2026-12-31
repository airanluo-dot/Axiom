import Foundation
import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class WorkspaceToneTests: XCTestCase {
    func testWorkspaceVariablesAndDefinitionsFeedTheSharedDescriptor() throws {
        let frequency = MathBlock(source: "f=400")
        let signal = MathBlock(source: "tone(f,1/4)")
        let document = WorkspaceDocument(blocks: [signal,frequency])
        let evaluated = WorkspaceEvaluator.evaluate(document)
        XCTAssertTrue(evaluated.diagnostics.isEmpty)
        XCTAssertNil(evaluated.results[signal.id]?.error)
        XCTAssertEqual(evaluated.results[signal.id]?.value?.toneValue?.frequency, 400)
        XCTAssertEqual(evaluated.results[signal.id]?.value?.toneValue?.gain, 0.25)
    }

    func testTypedToneRemainsStructuredInProfessionalDecimalMode() throws {
        var document = WorkspaceDocument(blocks: [MathBlock(source: "a=tone(400,1/4)"),MathBlock(source: "a")])
        document.mode = .professional; document.settings.precision = 50
        let evaluated = WorkspaceEvaluator.evaluate(document)
        for block in document.blocks {
            XCTAssertNil(evaluated.results[block.id]?.error)
            XCTAssertEqual(evaluated.results[block.id]?.value?.toneValue?.frequency, 400)
        }
        let service = AutomationService()
        let result = try service.execute(.init(operation: "evaluate", arguments: [
            "expression": .string("builtin(tone,400,1/4)"), "digits": .number(50)]))
        XCTAssertEqual(try result["value"].decode(MathValue.self).toneValue?.gain, 0.25)
    }

    func testActionAndSaveReopenPreserveDescriptorsWithoutFunctionRebinding() throws {
        let initial = WorkspaceDocument(blocks: [MathBlock(source: "a=0")])
        let changed = try WorkspaceEvaluator.performAction("a->tone(400,1/4)", in: initial)
        XCTAssertTrue(changed.blocks[0].source.contains("builtin(tone,"))
        let data = try DocumentCodec.encode(changed)
        var reopened = try DocumentCodec.decode(data)
        reopened.blocks.append(MathBlock(source: "tone(x,y)=x+y"))
        let value = try WorkspaceEvaluator.makeEngine(reopened).0.evaluate("a")
        XCTAssertEqual(value.toneValue?.frequency, 400)
        XCTAssertEqual(value.toneValue?.gain, 0.25)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("unmuted"))
    }

    func testInvalidActionIsAtomicAndToneValuesAreNotSliderNumbers() throws {
        let original = WorkspaceDocument(blocks: [MathBlock(source: "a=1"),MathBlock(source: "b=2")])
        let before = try DocumentCodec.encode(original)
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("a->tone(400,1/4),b->tone(0)", in: original))
        XCTAssertEqual(try DocumentCodec.encode(original), before)
        let slider = WorkspaceDocument(blocks: [MathBlock(kind: .slider,
            slider: .init(variable: "f", minimum: 20, maximum: 20000, value: 400))])
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("f->tone(400)", in: slider))
    }

    func testCapabilitiesAndTypesettingExposeTheSamePureValue() throws {
        let service = AutomationService()
        let capabilities = try service.execute(.init(operation: "capabilities"))
        XCTAssertTrue(capabilities["mathFunctions"].arrayValue?.contains(.string("tone")) == true)
        let value = try MathEngine().evaluate("tone(400,1/4)")
        let context = MathTypesettingContext(document: WorkspaceDocument(blocks: [MathBlock(source: "f=400")]))
        guard case .mathematical(let prepared) = try context.value("tone(f,1/4)") else {
            return XCTFail("A tone must remain a typed value during formula preparation")
        }
        XCTAssertEqual(prepared, value)
        XCTAssertEqual(WorkspaceEvaluator.display(value), "tone(400, 1/4)")
        let result = try service.execute(.init(operation: "evaluate", arguments: ["expression": .string("tone(400,1/4)")]))
        XCTAssertEqual(try result["value"].decode(MathValue.self), value)
        XCTAssertEqual(result["exact"], .bool(false))
    }

    #if os(macOS)
    func testNativeToneLayoutHasVisibleWidthAndHeight() throws {
        let value = try MathEngine().evaluate("tone(400,1/4)")
        let layout = try MathTypesetting.layout(value: value)
        XCTAssertGreaterThan(layout.width, 0)
        XCTAssertGreaterThan(layout.height, 0)
        XCTAssertTrue(layout.width.isFinite && layout.height.isFinite)
    }
    #endif
}
