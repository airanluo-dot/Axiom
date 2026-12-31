#if os(macOS)
import AppKit
import SwiftUI

/// A statistic has two separate pieces of information for assistive clients:
/// the name of the quantity and the currently displayed result. The result
/// remains selectable even if no editing action is available.
struct NativeStatisticReadout: NSViewRepresentable {
    let title: String
    let value: String
    let key: String

    func makeNSView(context: Context) -> NSTextField { makeField() }

    func makeField() -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: "")
        field.alignment = .right
        field.isEditable = false
        field.isSelectable = true
        field.maximumNumberOfLines = 0
        field.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setAccessibilityElement(true)
        field.setAccessibilityRole(.staticText)
        field.setAccessibilityEnabled(true)
        publish(to: field)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) { publish(to: field) }

    func publish(to field: NSTextField) {
        let changed = field.stringValue != value
        if changed { field.stringValue = value }
        field.setAccessibilityIdentifier("workspace.analysis.statistical." + key)
        field.setAccessibilityLabel(title)
        field.setAccessibilityValue(value)
        if changed, field.window != nil { NSAccessibility.post(element: field, notification: .valueChanged) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: NSTextField,
                      context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite, let cell = field.cell else { return nil }
        let measured = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: width,
                                                       height: CGFloat.greatestFiniteMagnitude))
        return CGSize(width: width, height: max(field.intrinsicContentSize.height, measured.height))
    }
}
#endif
