#if os(macOS)
import AppKit
import SwiftUI

/// A Canvas can expose an AXGroup with a label but no string AXValue on
/// macOS. Give its coordinate readout an AppKit text role and the entire
/// visible plot's frame. SwiftUI still owns rendering, focus and gestures.
struct NativePlotTraceAccessibility: NSViewRepresentable {
    let label: String
    let value: String
    let step: (Int) -> Bool
    let actions: [(String, () -> Void)]

    func makeNSView(context: Context) -> NativePlotTraceView {
        let view = NativePlotTraceView(frame: .zero)
        view.configure()
        return view
    }

    func updateNSView(_ view: NativePlotTraceView, context: Context) {
        view.publish(label: label, value: value, step: step, actions: actions)
    }

    static func dismantleNSView(_ view: NativePlotTraceView, coordinator: ()) {
        view.clearActions()
    }
}

final class NativePlotTraceView: NSView {
    private var step: ((Int) -> Bool)?
    private var callbacks: [(String, () -> Void)] = []

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func accessibilityPerformIncrement() -> Bool { step?(1) ?? false }
    override func accessibilityPerformDecrement() -> Bool { step?(-1) ?? false }

    func configure() {
        setAccessibilityElement(true)
        setAccessibilityIdentifier("workspace.plot2d.canvas")
        setAccessibilityRole(.staticText)
        setAccessibilityEnabled(true)
        setAccessibilityRoleDescription("可交互二维数学图像")
        setAccessibilityHelp("在追踪图形菜单中选择分量。左右方向键或辅助功能操作可逐点追踪。按住 Option 并使用方向键可移动可拖动的点。声音追踪将高度映射为音调。")
    }

    func publish(label: String, value: String, step: @escaping (Int) -> Bool,
                 actions: [(String, () -> Void)]) {
        let newSession = self.step == nil
        self.step = step
        // The callbacks capture the latest document revision. Even if their
        // titles stay the same they must not keep targeting an old document.
        let oldNames = callbacks.map { $0.0 }
        callbacks = actions
        if newSession || oldNames != actions.map({ $0.0 }) {
            let traversal = [-1, 1].map { direction in
                NSAccessibilityCustomAction(name: direction < 0 ? "追踪上一个点" : "追踪下一个点") { [weak self] in
                    self?.step?(direction) ?? false
                }
            }
            let edits = callbacks.map { name, _ in
                NSAccessibilityCustomAction(name: name) { [weak self] in
                    guard let callback = self?.callbacks.first(where: { $0.0 == name }) else { return false }
                    callback.1()
                    return true
                }
            }
            setAccessibilityCustomActions(traversal + edits)
        }
        if accessibilityLabel() != label { setAccessibilityLabel(label) }
        guard accessibilityValue() as? String != value else { return }
        setAccessibilityValue(value)
        if window != nil { NSAccessibility.post(element: self, notification: .valueChanged) }
    }

    func clearActions() {
        step = nil
        callbacks.removeAll()
        setAccessibilityCustomActions(nil)
    }
}


/// A selectable point readout whose label and value belong to AppKit itself.
/// Keep accessibility modifiers off the representable: SwiftUI must not bridge
/// its custom label back through the selectable field's own label provider.
struct NativePointCoordinateReadout: NSViewRepresentable {
    let name: String
    let x: String
    let y: String

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: "")
        field.isEditable = false
        field.isSelectable = true
        field.maximumNumberOfLines = 0
        field.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // A wrapping, selectable label can otherwise report AXUnknown in
        // a hosted Form. The coordinates are read-only but support selection.
        field.setAccessibilityElement(true)
        field.setAccessibilityRole(.staticText)
        field.setAccessibilityEnabled(true)
        field.setAccessibilityIdentifier("workspace.analysis.point")
        publish(to: field)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        publish(to: field)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: NSTextField,
                      context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0,
              let cell = field.cell else { return nil }
        let measured = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: width,
                                                       height: CGFloat.greatestFiniteMagnitude))
        return CGSize(width: width, height: max(measured.height, field.intrinsicContentSize.height))
    }

    private func publish(to field: NSTextField) {
        let text = name + (name.isEmpty ? "" : "  ") + "(\(x), \(y))"
        if field.stringValue != text { field.stringValue = text }
        // Values are the already formatted source strings. Do not parse,
        // round, or truncate coordinates a second time in the readout.
        field.setAccessibilityLabel("平面点\(name)，x 等于 \(x)，y 等于 \(y)")
        field.setAccessibilityValue(text)
    }
}
#endif
