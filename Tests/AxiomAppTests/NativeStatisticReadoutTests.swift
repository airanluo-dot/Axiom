#if os(macOS)
import AppKit
import Testing
@testable import AxiomApp

@Test @MainActor func nativeStatisticNameAndSelectableValueUpdateIndependently() {
    _ = NSApplication.shared
    let count = NativeStatisticReadout(title: "分组数", value: "5", key: "binCount")
    let field = count.makeField()
    #expect(field.isSelectable)
    #expect(!field.isEditable)
    #expect(field.isAccessibilityEnabled())
    #expect(field.isAccessibilityElement())
    #expect(field.accessibilityRole() == .staticText)
    #expect(field.accessibilityIdentifier() == "workspace.analysis.statistical.binCount")
    #expect(field.accessibilityLabel() == "分组数")
    #expect(field.accessibilityValue() as? String == "5")
    #expect(field.stringValue == "5")
    let width = NativeStatisticReadout(title: "组距", value: "0.5", key: "binWidth")
    width.publish(to: field)
    #expect(field.accessibilityIdentifier() == "workspace.analysis.statistical.binWidth")
    #expect(field.accessibilityLabel() == "组距")
    #expect(field.accessibilityValue() as? String == "0.5")
    #expect(field.stringValue == "0.5")
}
#endif
