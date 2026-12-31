import Foundation

/// Restoring the inspector may add its width after the initial SwiftUI
/// placement. Keep the vertical frame and any window that already fits.
enum WorkspaceWindowSizing {
    static func fitRestoredWidth(_ frame: CGRect, visible: CGRect, minimumWidth: CGFloat,
                                 otherDisplays: [CGRect]) -> CGRect? {
        guard [frame.minX, frame.minY, frame.width, frame.height, visible.minX, visible.minY,
               visible.width, visible.height, minimumWidth].allSatisfy(\.isFinite),
              minimumWidth >= 0, !frame.isEmpty, !visible.isEmpty, !frame.isInfinite, !visible.isInfinite,
              frame.intersects(visible), frame.width > visible.width,
              visible.width >= minimumWidth else { return nil }
        // A deliberately spanned window belongs to more than one screen.
        guard !otherDisplays.contains(where: { !$0.intersection(frame).isEmpty }) else { return nil }
        return CGRect(x: visible.minX, y: frame.minY, width: visible.width, height: frame.height)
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
    private var previousAttempt: CGRect?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window !== observedWindow else { return }
        stopObserving()
        guard let window else { return }
        observedWindow = window
        userResized = false
        previousAttempt = nil
        let center = NotificationCenter.default
        for event in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didChangeScreenNotification] {
            center.addObserver(self, selector: #selector(windowLayoutChanged(_:)), name: event, object: window)
        }
        center.addObserver(self, selector: #selector(userBeganResizing(_:)),
                           name: NSWindow.willStartLiveResizeNotification, object: window)
        schedule()
    }

    func stopObserving() {
        guard let observedWindow else { return }
        NotificationCenter.default.removeObserver(self, name: nil, object: observedWindow)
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
        if frame.width <= visible.width { previousAttempt = nil; return }
        guard previousAttempt != frame else { return }
        let others = NSScreen.screens.filter { $0 !== screen && $0.frame != screen.frame }.map(\.frame)
        guard let adjusted = WorkspaceWindowSizing.fitRestoredWidth(frame, visible: visible,
            minimumWidth: window.minSize.width, otherDisplays: others) else { return }
        previousAttempt = frame
        window.setFrame(adjusted, display: true, animate: false)
    }
}
#endif
