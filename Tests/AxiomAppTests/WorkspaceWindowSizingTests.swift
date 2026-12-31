import Foundation
import XCTest
@testable import AxiomApp

final class WorkspaceWindowSizingTests: XCTestCase {
    private let visible = CGRect(x: 0, y: 60, width: 1024, height: 677)

    func testObservedRestorationExpansionsFitTheSameDisplay() {
        // Both oversize widths were observed after a real save and reopen.
        for width: CGFloat in [1143, 1178] {
            let frame = CGRect(x: 0, y: 60, width: width, height: 677)
            XCTAssertEqual(WorkspaceWindowSizing.fitRestoredWidth(frame, visible: visible,
                minimumWidth: 680, otherDisplays: []), visible)
        }
    }

    func testDockOffsetsAndDisplaysLeftOfTheOriginKeepTheirOwnCoordinates() {
        let screen = CGRect(x: -1536, y: -100, width: 1440, height: 880)
        let frame = CGRect(x: -1570, y: -50, width: 1502, height: 660)
        let expected = CGRect(x: -1536, y: -50, width: 1440, height: 660)
        XCTAssertEqual(WorkspaceWindowSizing.fitRestoredWidth(frame, visible: screen,
            minimumWidth: 820, otherDisplays: [visible]), expected)
    }

    func testFittingAndIntentionallySpannedWindowsAreUntouched() {
        for frame in [visible, CGRect(x: 270, y: 70, width: 870, height: 520)] {
            XCTAssertNil(WorkspaceWindowSizing.fitRestoredWidth(frame, visible: visible,
                minimumWidth: 300, otherDisplays: []))
        }
        let spanned = CGRect(x: 0, y: 100, width: 1330, height: 580)
        let adjacent = CGRect(x: 1024, y: 40, width: 1280, height: 750)
        XCTAssertNil(WorkspaceWindowSizing.fitRestoredWidth(spanned, visible: visible,
            minimumWidth: 300, otherDisplays: [adjacent]))
    }

    func testInvalidOrUnrelatedFramesDoNotRequestLayout() {
        for frame in [CGRect.null, .zero, .infinite, CGRect(x: -2500, y: 0, width: 1200, height: 650)] {
            XCTAssertNil(WorkspaceWindowSizing.fitRestoredWidth(frame, visible: visible,
                minimumWidth: 300, otherDisplays: []))
        }
        let tooNarrow = CGRect(x: 0, y: 0, width: 530, height: 500)
        XCTAssertNil(WorkspaceWindowSizing.fitRestoredWidth(visible, visible: tooNarrow,
            minimumWidth: 640, otherDisplays: []))
    }
}
