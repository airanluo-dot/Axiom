#if os(macOS)
import AppKit
import Testing
@testable import AxiomApp

@Test @MainActor
func plotTracePublishesCoordinatesAndReplacesActionsWithTheLatestDocument() throws {
    _ = NSApplication.shared
    let view = NativePlotTraceView(frame: .init(x: 0, y: 0, width: 540, height: 330))
    view.configure()
    var events: [String] = []
    let label = "二维数学图像，1 个图形分量"
    view.publish(label: label, value: "尚未选择追踪点",
                 step: { events.append("old \($0)"); return true }, actions: [])
    #expect(view.isAccessibilityElement())
    #expect(view.isAccessibilityEnabled())
    #expect(view.accessibilityIdentifier() == "workspace.plot2d.canvas")
    #expect(view.accessibilityRole() == .staticText)
    #expect(view.accessibilityLabel() == label)
    #expect(view.accessibilityValue() as? String == "尚未选择追踪点")
    #expect(view.hitTest(NSPoint(x: 45, y: 60)) == nil)
    #expect(view.accessibilityPerformIncrement())
    let value = "轨迹 A，x 等于 -1.25，y 等于 0.005"
    view.publish(label: label, value: value, step: { _ in false },
                 actions: [("向左移动所选点", { events.append("old edit") })])
    #expect(view.accessibilityValue() as? String == value)
    let move = try #require(view.accessibilityCustomActions()?.first { $0.name == "向左移动所选点" })
    let next = try #require(view.accessibilityCustomActions()?.first { $0.name == "追踪下一个点" })
    let changed = "轨迹 B，x 等于 6，y 等于 -2"
    view.publish(label: "二维数学图像，2 个图形分量", value: changed,
                 step: { events.append("new \($0)"); return true },
                 actions: [("向左移动所选点", { events.append("new edit") })])
    #expect(view.accessibilityValue() as? String == changed)
    #expect(view.accessibilityLabel() == "二维数学图像，2 个图形分量")
    #expect(move.handler?() == true)
    #expect(next.handler?() == true)
    #expect(view.accessibilityPerformDecrement())
    #expect(events == ["old 1", "new edit", "new 1", "new -1"])
    view.publish(label: label, value: "尚未选择追踪点", step: { _ in false }, actions: [])
    #expect(move.handler?() == false)
    #expect(!view.accessibilityPerformIncrement())
    view.clearActions()
    #expect((view.accessibilityCustomActions() ?? []).isEmpty)
    #expect(next.handler?() == false)
    #expect(events.count == 4)
}
#endif
