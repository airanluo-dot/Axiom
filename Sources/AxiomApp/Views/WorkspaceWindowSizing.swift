import Foundation

enum WorkspaceWindowSizing {
    /// Leave room for the title bar and desktop on compact screens. The
    /// initial SwiftUI content proposal precedes final AppKit window layout.
    static func initialDocumentSize(in available: CGSize) -> CGSize {
        let clearance = min(56, available.height * 0.1)
        return CGSize(width: min(1280, available.width),
                      height: min(820, (available.height - clearance).rounded(.down)))
    }

    /// On shorter displays, let the editor use about one third of the plot
    /// column. The formula card scrolls independently of the graph.
    static func formulaEditorHeight(in availableHeight: CGFloat) -> CGFloat {
        min(200, max(180, (availableHeight / 3).rounded(.down)))
    }

    /// Restore only oversized dimensions. Manually placed or multi-display
    /// documents keep their position, and regular-sized windows are left alone.
    static func fitRestoredFrame(_ frame: CGRect, visible: CGRect, minimum: CGSize,
                                 otherDisplays: [CGRect]) -> CGRect? {
        guard [frame.minX, frame.minY, frame.maxX, frame.maxY, visible.minX, visible.minY,
               visible.maxX, visible.maxY, minimum.width, minimum.height].allSatisfy(\.isFinite),
              minimum.width >= 0, minimum.height >= 0,
              minimum.width <= visible.width, minimum.height <= visible.height,
              !frame.isEmpty, !visible.isEmpty, !frame.isInfinite, !visible.isInfinite,
              frame.intersects(visible) else { return nil }
        let fitWidth = frame.width > visible.width
        let fitHeight = frame.height > visible.height
        guard fitWidth || fitHeight,
              !otherDisplays.contains(where: { !$0.intersection(frame).isEmpty }) else { return nil }
        return CGRect(x: fitWidth ? visible.minX : frame.minX,
                      y: fitHeight ? visible.minY : frame.minY,
                      width: fitWidth ? visible.width : frame.width,
                      height: fitHeight ? visible.height : frame.height)
    }
}

#if os(macOS)
import AppKit
import SwiftUI

/// A document-local observer avoids changing the window delegate managed
/// by DocumentGroup. It never reads or adjusts another workspace window.
struct WorkspaceWindowSizingObserver: NSViewRepresentable {
    func makeNSView(context: Context) -> WorkspaceWindowSizingView {
        WorkspaceWindowSizingView(frame: .zero)
    }

    func updateNSView(_ view: WorkspaceWindowSizingView, context: Context) {}

    static func dismantleNSView(_ view: WorkspaceWindowSizingView, coordinator: ()) {
        view.stopObserving()
    }
}

@MainActor
final class WorkspaceWindowSizingView: NSView {
    private weak var observedWindow: NSWindow?
    private var userResized = false
    private var scheduled = false
    private var previousAttempt: (source: CGRect, proposed: CGRect)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window !== observedWindow else { return }
        stopObserving()
        guard let window else { return }
        observedWindow = window
        userResized = false
        previousAttempt = nil
        let center = NotificationCenter.default
        for event in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didChangeScreenNotification,
                      NSWindow.didChangeOcclusionStateNotification] {
            center.addObserver(self, selector: #selector(windowLayoutChanged(_:)), name: event, object: window)
        }
        center.addObserver(self, selector: #selector(windowLayoutChanged(_:)),
                           name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(userBeganResizing(_:)),
                           name: NSWindow.willStartLiveResizeNotification, object: window)
        schedule()
    }

    func stopObserving() {
        NotificationCenter.default.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification,
                                                  object: nil)
        if let observedWindow {
            NotificationCenter.default.removeObserver(self, name: nil, object: observedWindow)
        }
        self.observedWindow = nil
    }

    @objc private func userBeganResizing(_ notification: Notification) {
        userResized = true
    }

    @objc private func windowLayoutChanged(_ notification: Notification) {
        schedule()
    }

    private func schedule() {
        guard !scheduled, !userResized else { return }
        scheduled = true
        // Size notifications can arrive during split-view layout. Apply a
        // single correction on the next main-actor turn using the latest frame.
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.scheduled = false
            self.fitIfNeeded()
        }
    }

    private func fitIfNeeded() {
        guard !userResized, let window = observedWindow, window === self.window,
              window.isVisible, !window.inLiveResize, !window.isMiniaturized,
              !window.styleMask.contains(.fullScreen), window.styleMask.contains(.resizable),
              window.sheetParent == nil, let screen = window.screen else { return }
        let frame = window.frame
        let visible = screen.visibleFrame
        let others = NSScreen.screens.filter { $0 !== screen && $0.frame != screen.frame }.map(\.frame)
        guard let adjusted = WorkspaceWindowSizing.fitRestoredFrame(frame, visible: visible,
            minimum: window.minSize, otherDisplays: others) else {
            previousAttempt = nil
            return
        }
        guard previousAttempt?.source != frame || previousAttempt?.proposed != adjusted else { return }
        previousAttempt = (frame, adjusted)
        window.setFrame(adjusted, display: true, animate: false)
    }
}
#endif
