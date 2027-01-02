import Foundation
import XCTest
import AxiomDocument
@testable import AxiomAutomation

final class LiveInputSnapshotTests: XCTestCase {
    func testDynamicNoteReevaluatesSameRevisionDefinitionChangesAndUndo() throws {
        let definition = MathBlock(source: "a=2")
        var document = WorkspaceDocument(blocks: [definition])
        let original = WorkspaceNoteInput(document: document, source: "结果 {{a+1}}；公式 $a^2$")
        let first = try original.evaluate()
        XCTAssertEqual(first.values["a+1"]?.text, "3")
        XCTAssertNotNil(first.parsedFormulas["a^2"])
        document.blocks[0].source = "a=5"
        let changed = WorkspaceNoteInput(document: document, source: original.source)
        XCTAssertEqual(changed.document.revision, original.document.revision)
        XCTAssertNil(first.current(for: changed))
        let second = try changed.evaluate()
        XCTAssertEqual(second.values["a+1"]?.text, "6")
        XCTAssertNil(second.current(for: original))
        XCTAssertEqual(try original.evaluate().values["a+1"]?.text, "3")
    }

    func testNoteSourcesAndSeparateDocumentsCannotReuseEachOthersValues() throws {
        let first = WorkspaceNoteInput(document: .init(variables: ["a": 2]), source: "{{a}}")
        let result = try first.evaluate()
        var second = first
        second.document.id = UUID()
        XCTAssertNil(result.current(for: second))
        second = first
        second.source = "{{a+1}}"
        XCTAssertNil(result.current(for: second))
        second.source = "只有文字"
        let empty = try second.evaluate()
        XCTAssertTrue(empty.values.isEmpty)
        XCTAssertTrue(empty.parsedFormulas.isEmpty)
        XCTAssertEqual(result.current(for: first)?.values["a"]?.text, "2")
    }

    func testNoteDomainErrorsReplacePreviousNumbersAndLearningPrecisionIsRespected() throws {
        var input = WorkspaceNoteInput(document: .init(variables: ["a": 4], settings: .init(precision: 50, learningPrecision: 4)),
                                       source: "{{1/a}} {{pi}}")
        let first = try input.evaluate()
        XCTAssertEqual(first.values["1/a"]?.text, "0.25")
        XCTAssertEqual(first.values["pi"]?.text, "3.142")
        input.document.variables["a"] = 0
        XCTAssertNil(first.current(for: input))
        let invalid = try input.evaluate()
        XCTAssertEqual(invalid.values["1/a"]?.isError, true)
        XCTAssertNotEqual(invalid.values["1/a"]?.text, "0.25")
    }

    func testSliderRangeTracksSameRevisionDefinitionAndCannotReuseStaleRange() throws {
        let slider = MathBlock(kind: .slider, slider: .init(variable: "a", minimum: 0, maximum: 10,
            value: 1, maximumExpression: "limit"))
        let limit = MathBlock(source: "limit=8")
        var input = WorkspaceSliderInput(document: .init(blocks: [slider, limit]), blockID: slider.id)
        let first = input.resolve()
        XCTAssertNil(first.error)
        XCTAssertEqual(first.slider?.maximum, 8)
        input.document.blocks[1].source = "limit=3"
        XCTAssertEqual(input.document.revision, first.input.document.revision)
        XCTAssertNil(first.current(for: input))
        XCTAssertEqual(input.resolve().slider?.maximum, 3)
        input.document.blocks[1].source = "limit=0"
        let invalid = input.resolve()
        XCTAssertNil(invalid.slider)
        XCTAssertNotNil(invalid.error)
    }

    func testSliderResultRejectsDifferentBlockWindowAndRemovedSlider() {
        let first = MathBlock(kind: .slider, slider: .init(variable: "a"))
        let second = MathBlock(kind: .slider, slider: .init(variable: "b", maximum: 20))
        let input = WorkspaceSliderInput(document: .init(blocks: [first, second]), blockID: first.id)
        let result = input.resolve()
        XCTAssertNotNil(result.slider)
        var other = input
        other.blockID = second.id
        XCTAssertNil(result.current(for: other))
        XCTAssertEqual(other.resolve().slider?.maximum, 20)
        other = input
        other.document.id = UUID()
        XCTAssertNil(result.current(for: other))
        other = input
        other.document.blocks.removeAll()
        XCTAssertNil(result.current(for: other))
        XCTAssertNil(other.resolve().slider)
        XCTAssertNotNil(other.resolve().error)
    }

    func testSliderControlSurvivesItsOwnValueUpdatesWithoutAuthorizingStaleWrites() {
        let block = MathBlock(kind: .slider, slider: .init(variable: "a", minimum: 0, maximum: 10, value: 1))
        var input = WorkspaceSliderInput(document: .init(blocks: [block]), blockID: block.id)
        var result = input.resolve()
        for value in [2.0, 3.0, 4.0] {
            XCTAssertTrue(result.acceptsEdit(value, for: input))
            input.document.blocks[0].slider?.value = value
            input.document.revision = UUID()
            XCTAssertNil(result.current(for: input))
            XCTAssertNotNil(result.presentation(for: input), "Keep the same native control while resolving its new value")
            XCTAssertFalse(result.acceptsEdit(value + 1, for: input), "An earlier range cannot authorize another write")
            result = input.resolve()
            XCTAssertNil(result.error)
            XCTAssertEqual(result.slider?.value, value)
            XCTAssertTrue(result.acceptsEdit(value + 1, for: input))
        }
        XCTAssertFalse(result.acceptsEdit(.nan, for: input))
        XCTAssertFalse(result.acceptsEdit(.infinity, for: input))
        XCTAssertFalse(result.acceptsEdit(11, for: input))
    }

    func testPendingSliderPresentationCannotCommitAnObsoleteExternalRangeOrCrossControls() {
        let block = MathBlock(kind: .slider, slider: .init(variable: "a", minimum: 0, maximum: 10,
            value: 1, maximumExpression: "limit"))
        var input = WorkspaceSliderInput(document: .init(blocks: [block, MathBlock(source: "limit=8")]), blockID: block.id)
        let first = input.resolve()
        input.document.blocks[1].source = "limit=3"
        XCTAssertNotNil(first.presentation(for: input))
        XCTAssertFalse(first.acceptsEdit(6, for: input))
        let current = input.resolve()
        XCTAssertEqual(current.slider?.maximum, 3)
        XCTAssertFalse(current.acceptsEdit(6, for: input))
        XCTAssertTrue(current.acceptsEdit(2, for: input))
        input.document.blocks[1].source = "limit=0"
        XCTAssertNil(input.resolve().presentation(for: input))
        var other = first.input
        other.document.id = UUID()
        XCTAssertNil(first.presentation(for: other))
        other = first.input
        other.blockID = UUID()
        XCTAssertNil(first.presentation(for: other))
        other = first.input
        other.document.blocks.removeFirst()
        XCTAssertNil(first.presentation(for: other))
    }
}
