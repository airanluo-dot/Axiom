import Foundation
import XCTest
@testable import AxiomApp

final class WorkspaceWindowSizingTests: XCTestCase {
    private let visible = CGRect(x: 0, y: 60, width: 1024, height: 677)

    func testObservedRestorationExpansionsFitTheSameDisplay() {
        // Both oversize widths were observed after a real save and reopen.
        for width: CGFloat in [1143, 1178] {
            let frame = CGRect(x: 0, y: 60, width: width, height: 677)
            XCTAssertEqual(WorkspaceWindowSizing.fitRestoredFrame(frame, visible: visible,
                minimum: CGSize(width: 680, height: 440), otherDisplays: []), visible)
        }
    }

    func testDockOffsetsAndDisplaysLeftOfTheOriginKeepTheirOwnCoordinates() {
        let screen = CGRect(x: -1536, y: -100, width: 1440, height: 880)
        let frame = CGRect(x: -1570, y: -50, width: 1502, height: 660)
        let expected = CGRect(x: -1536, y: -50, width: 1440, height: 660)
        XCTAssertEqual(WorkspaceWindowSizing.fitRestoredFrame(frame, visible: screen,
            minimum: CGSize(width: 820, height: 440), otherDisplays: [visible]), expected)
    }

    func testFittingAndIntentionallySpannedWindowsAreUntouched() {
        for frame in [visible, CGRect(x: 270, y: 70, width: 870, height: 520)] {
            XCTAssertNil(WorkspaceWindowSizing.fitRestoredFrame(frame, visible: visible,
                minimum: CGSize(width: 300, height: 440), otherDisplays: []))
        }
        let spanned = CGRect(x: 0, y: 100, width: 1330, height: 580)
        let adjacent = CGRect(x: 1024, y: 40, width: 1280, height: 750)
        XCTAssertNil(WorkspaceWindowSizing.fitRestoredFrame(spanned, visible: visible,
            minimum: CGSize(width: 300, height: 440), otherDisplays: [adjacent]))
    }

    func testInvalidOrUnrelatedFramesDoNotRequestLayout() {
        for frame in [CGRect.null, .zero, .infinite, CGRect(x: -2500, y: 0, width: 1200, height: 650)] {
            XCTAssertNil(WorkspaceWindowSizing.fitRestoredFrame(frame, visible: visible,
                minimum: CGSize(width: 300, height: 440), otherDisplays: []))
        }
        let tooNarrow = CGRect(x: 0, y: 0, width: 530, height: 500)
        XCTAssertNil(WorkspaceWindowSizing.fitRestoredFrame(visible, visible: tooNarrow,
            minimum: CGSize(width: 640, height: 440), otherDisplays: []))
    }

    func testDockChangeClipsOnlyTheLastThreePointsOfTheInspector() {
        // Build 75, native screen 1024 x 768. Transform the retained XCTest
        // coordinates into AppKit space using the primary display height.
        let display = CGRect(x: 0, y: 768 - 31 - 674, width: 1024, height: 674)
        let restored = CGRect(x: 0, y: 768 - 31 - 677, width: 1024, height: 677)
        XCTAssertEqual(WorkspaceWindowSizing.fitRestoredFrame(restored, visible: display,
            minimum: CGSize(width: 680, height: 440), otherDisplays: []), display)
    }

    func testNarrowWindowPreservesItsXCoordinateWhenOnlyHeightExceedsTheDisplay() {
        let display = CGRect(x: -1440, y: -160, width: 1440, height: 740)
        let restored = CGRect(x: -1350, y: -188, width: 900, height: 768)
        let expected = CGRect(x: -1350, y: -160, width: 900, height: 740)
        XCTAssertEqual(WorkspaceWindowSizing.fitRestoredFrame(restored, visible: display,
            minimum: CGSize(width: 600, height: 440), otherDisplays: []), expected)
    }

    func testBothDimensionsOfAnOversizeRestoredFrameAreFittedTogether() {
        let frame = CGRect(x: 0, y: 0, width: 1178, height: 780)
        XCTAssertEqual(WorkspaceWindowSizing.fitRestoredFrame(frame, visible: visible,
            minimum: CGSize(width: 680, height: 440), otherDisplays: []), visible)
    }

    func testInsufficientUsableAreaLeavesTheWholeWindowAloneAndFittingIsStable() throws {
        let frame = CGRect(x: 10, y: -8, width: 1200, height: 785)
        for minimum in [CGSize(width: 600, height: 700), CGSize(width: 1100, height: 460)] {
            XCTAssertNil(WorkspaceWindowSizing.fitRestoredFrame(frame, visible: visible,
                minimum: minimum, otherDisplays: []))
        }
        let adjusted = try XCTUnwrap(WorkspaceWindowSizing.fitRestoredFrame(frame, visible: visible,
            minimum: visible.size, otherDisplays: []))
        XCTAssertEqual(adjusted, visible)
        XCTAssertNil(WorkspaceWindowSizing.fitRestoredFrame(adjusted, visible: visible,
            minimum: visible.size, otherDisplays: []))
    }

    func testVerticallySpannedAndInvalidWindowsAreUntouched() {
        let frame = CGRect(x: 50, y: 10, width: 800, height: 770)
        let upper = CGRect(x: 0, y: 768, width: 1024, height: 768)
        XCTAssertNil(WorkspaceWindowSizing.fitRestoredFrame(frame, visible: visible,
            minimum: .zero, otherDisplays: [upper]))
        for height: CGFloat in [-1, .nan, .infinity] {
            XCTAssertNil(WorkspaceWindowSizing.fitRestoredFrame(frame, visible: visible,
                minimum: CGSize(width: 0, height: height), otherDisplays: []))
        }
    }

    func testInitialDocumentLeavesVerticalSpaceOnCompactDisplays() {
        // Build 79 reported a 677-point outer window over 674 usable points.
        // Check the opening proposal separately from the restored-frame rule.
        let available = CGSize(width: 1024, height: 674)
        let proposed = WorkspaceWindowSizing.initialDocumentSize(in: available)
        XCTAssertEqual(proposed.width, available.width)
        // The measured title bar occupies 52 points *inside* this height.
        // AX frame heights for proposals 674, 606, 618 were 677, 609, 621.
        let largestObservedFrameExpansion = CGFloat(3)
        XCTAssertLessThanOrEqual(proposed.height + largestObservedFrameExpansion, available.height)
        let content = proposed.height - (83 - 31)
        XCTAssertGreaterThanOrEqual(content - WorkspaceWindowSizing.formulaEditorHeight(in: content) - 58, 350)
        XCTAssertGreaterThan(proposed.height, 500)
    }

    func testInitialDocumentKeepsTheDesktopCapAndAdaptsToScreenHeight() {
        XCTAssertEqual(WorkspaceWindowSizing.initialDocumentSize(in: CGSize(width: 1920, height: 1040)),
                       CGSize(width: 1280, height: 820))
        let heights = [540, 600, 674, 720, 767, 820, 900, 1080].map { CGFloat($0) }
        var previous: CGFloat = 0
        for height in heights {
            let size = WorkspaceWindowSizing.initialDocumentSize(in: CGSize(width: 900, height: height))
            XCTAssertEqual(size.width, 900)
            XCTAssertGreaterThanOrEqual(size.height, previous)
            XCTAssertLessThan(size.height, height)
            XCTAssertLessThanOrEqual(size.height, 820)
            previous = size.height
        }
    }

    func testCompactFormulaEditorSharesSpaceWithTheGraphAndItsDiagnostics() {
        // Build 80 AX, in points. The content started at y=117, the
        // plot surface at 349 and the window ended at 674. The graph
        // toolbar plus divider took 32 and the sampling notice took 26.
        let contentHeight = CGFloat(674 - 117)
        let remaining = contentHeight - WorkspaceWindowSizing.formulaEditorHeight(in: contentHeight) - 32 - 26
        XCTAssertGreaterThanOrEqual(remaining, 310)
        let start = WorkspaceWindowSizing.initialDocumentSize(in: CGSize(width: 1024, height: 674))
        let proposedContent = start.height - 52
        let editor = WorkspaceWindowSizing.formulaEditorHeight(in: proposedContent)
        XCTAssertGreaterThanOrEqual(proposedContent - editor - 32 - 26, 350)
        XCTAssertGreaterThanOrEqual(editor, 180)
    }

    func testFormulaEditorAdaptsContinuouslyWithinItsCompactAndDesktopLimits() {
        var previous: CGFloat = 0
        for h in stride(from: CGFloat(480), through: 900, by: 1) {
            let editor = WorkspaceWindowSizing.formulaEditorHeight(in: h)
            XCTAssertGreaterThanOrEqual(editor, 180)
            XCTAssertLessThanOrEqual(editor, 200)
            XCTAssertGreaterThanOrEqual(editor, previous)
            if previous > 0 { XCTAssertLessThanOrEqual(editor - previous, 1) }
            previous = editor
        }
        XCTAssertLessThan(WorkspaceWindowSizing.formulaEditorHeight(in: 540),
                          WorkspaceWindowSizing.formulaEditorHeight(in: 680))
        XCTAssertEqual(WorkspaceWindowSizing.formulaEditorHeight(in: 820), 200)
    }

    func testActualStudentCanvasAndInspectorBothFitWithSamplingDisclosure() {
        // Heights from the unmodified AX captures of Builds 79 to 81.
        // The title/toolbar is inside the window frame. The sampling notice,
        // graph toolbar and editor all consume space in the content area.
        let visible = CGSize(width: 1024, height: 674)
        let proposal = WorkspaceWindowSizing.initialDocumentSize(in: visible)
        for extraFrameHeight: CGFloat in [0, 3] {
            let frameHeight = proposal.height + extraFrameHeight
            let contentHeight = frameHeight - 52
            let editor = WorkspaceWindowSizing.formulaEditorHeight(in: contentHeight)
            let canvas = contentHeight - editor - 32 - 26
            XCTAssertGreaterThanOrEqual(canvas, 350, "The actual student curve threshold is 350 points")
            XCTAssertGreaterThanOrEqual(editor, 180, "Keep the title and formula source accessible")
            XCTAssertLessThanOrEqual(frameHeight, visible.height)
            let bottomOfInspector = (visible.height - frameHeight) / 2 + frameHeight - 12
            XCTAssertLessThanOrEqual(bottomOfInspector, visible.height)
        }
    }

    func testStudentCanvasRetainsSpaceForSmallChangesInWindowChrome() {
        for height in stride(from: CGFloat(670), through: 800, by: 2) {
            let proposed = WorkspaceWindowSizing.initialDocumentSize(in: CGSize(width: 1024, height: height))
            let content = proposed.height - 56
            let canvas = content - WorkspaceWindowSizing.formulaEditorHeight(in: content) - 32 - 26
            XCTAssertGreaterThanOrEqual(canvas, 350)
        }
    }
}
