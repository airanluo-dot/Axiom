#if os(macOS)
import SwiftUI
import AxiomDocument

struct WorkspaceActions {
    var insert: (BlockKind) -> Void
    var evaluate: () -> Void
    var recognize: () -> Void
    var toggleInspector: () -> Void
    var showTools: () -> Void
    var importFiles: () -> Void
    var exportFile: () -> Void
    var revealFile: (() -> Void)? = nil
}

private struct WorkspaceActionsKey: FocusedValueKey { typealias Value = WorkspaceActions }
extension FocusedValues {
    var workspaceActions: WorkspaceActions? {
        get { self[WorkspaceActionsKey.self] }
        set { self[WorkspaceActionsKey.self] = newValue }
    }
}

struct AxiomCommands: Commands {
    @FocusedValue(\.workspaceActions) private var actions
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("关于 Axiom") { openWindow(id: "about") }
        }
        CommandGroup(after: .saveItem) {
            Button("在 Finder 中显示", systemImage: "folder") { actions?.revealFile?() }
                .disabled(actions?.revealFile == nil)
                .help("在 Finder 中显示当前已保存的文档")
                .accessibilityIdentifier("workspace.reveal-in-finder")
        }
        CommandGroup(after: .importExport) {
            Button("导入内容…") { actions?.importFiles() }
                .keyboardShortcut("i", modifiers: [.command, .shift]).disabled(actions == nil)
            Button("导出…") { actions?.exportFile() }
                .keyboardShortcut("e", modifiers: [.command, .shift]).disabled(actions == nil)
        }
        CommandMenu("插入") {
            ForEach([BlockKind.expression, .plot2D, .plot3D, .geometry, .table, .note, .image, .slider, .action], id: \.rawValue) { kind in
                Button(kind.displayName, systemImage: kind.symbol) { actions?.insert(kind) }.disabled(actions == nil)
            }
            Divider()
            Button("识别图片与手写公式…", systemImage: "text.viewfinder") { actions?.recognize() }
                .keyboardShortcut("o", modifiers: [.command, .shift]).disabled(actions == nil)
        }
        CommandMenu("计算") {
            Button("重新计算工作区", systemImage: "equal.circle") { actions?.evaluate() }
                .keyboardShortcut(.return, modifiers: .command).disabled(actions == nil)
            Button("数学工具…", systemImage: "function") { actions?.showTools() }
                .keyboardShortcut("k", modifiers: [.command, .shift]).disabled(actions == nil)
        }
        CommandGroup(after: .sidebar) {
            Button("显示／隐藏检查器", systemImage: "sidebar.right") { actions?.toggleInspector() }
                .keyboardShortcut("i", modifiers: [.command, .option]).disabled(actions == nil)
        }
        CommandGroup(replacing: .help) {
            Button("Axiom 使用手册", systemImage: "book") { openWindow(id: "offline-guide") }
                .keyboardShortcut("?", modifiers: .command)
        }
        SidebarCommands()
    }
}
#endif
