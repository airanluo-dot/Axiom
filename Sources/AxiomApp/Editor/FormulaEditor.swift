#if os(macOS)
import SwiftUI

struct FormulaEditor: View {
    @Environment(\.undoManager) private var documentUndoManager
    @Binding var source: String
    var usesDocumentUndo = false
    @State private var tree = FormulaTree.atom()
    @State private var isSourceVisible = false
    @State private var lastRenderedSource = ""
    @State private var lastAcceptedSource = ""
    @State private var sourceDraft = ""
    @State private var sourceIsComposing = false
    @State private var pendingExternalSource: String?
    @State private var keyboard = FormulaKeyboardController()
    @State private var history = FormulaDraftHistory()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                Menu {
                    templateButton("分数", symbol: "divide", kind: .fraction)
                    templateButton("平方根", symbol: "x.squareroot", kind: .root)
                    templateButton("幂", symbol: "x.squareroot", kind: .power)
                    templateButton("下标", symbol: "textformat.subscript", kind: .subscripted)
                    templateButton("矩阵", symbol: "tablecells", kind: .matrix)
                    templateButton("分段函数", symbol: "curlybraces", kind: .cases)
                } label: { Label("插入结构", systemImage: "plus") }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(isComposing)
                Spacer()
                Toggle("源表达式", isOn: $isSourceVisible)
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .help("编辑可复制的纯文本或 LaTeX 输入")
                    .disabled(isComposing)
            }
            ScrollView(.horizontal) {
                FormulaNodeView(node: $tree, keyboard: keyboard, undoManager: activeUndoManager, size: 22, label: "公式")
                    .padding(.vertical, 6)
                    .padding(.horizontal, 2)
                    .frame(minHeight: 48, alignment: .leading)
            }
            .accessibilityLabel("结构化公式编辑器")
            if isSourceVisible {
                NativeFormulaSourceEditor(text: Binding(get: { sourceDraft }, set: editSource), undoManager: activeUndoManager,
                                          composing: { sourceIsComposing = $0 })
                    .frame(minHeight: 64, idealHeight: 90, maxHeight: 160)
                    .padding(5)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
            }
            if let pendingExternalSource {
                VStack(alignment: .leading, spacing: 6) {
                    Text("输入法组合期间文档发生了另一项更改。当前输入已保留，尚未覆盖文档版本。")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("应用当前输入") { self.pendingExternalSource = nil; publish(sourceDraft) }
                        Button("载入文档版本") { self.pendingExternalSource = nil; installPresentation(pendingExternalSource) }
                    }.controlSize(.small).disabled(isComposing)
                }
            }
        }
        .onAppear {
            history.configure(value: source) { source = $0 }
            installPresentation(source)
        }
        .onChange(of: source) { _, value in
            guard value != lastAcceptedSource else { return }
            if !usesDocumentUndo { history.observeExternal(value) }
            if isComposing || pendingExternalSource != nil { pendingExternalSource = value }
            else { installPresentation(value) }
        }
        .onChange(of: tree) { _, value in
            keyboard.configure(value)
            guard value.source != lastRenderedSource else { return }
            lastRenderedSource = value.source
            sourceDraft = value.source
            publish(value.source)
        }
        .onDisappear { history.finish() }
    }

    private var isComposing: Bool { keyboard.isComposing || sourceIsComposing }
    private var activeUndoManager: UndoManager? { usesDocumentUndo ? documentUndoManager : history.manager }

    private func templateButton(_ title: String, symbol: String, kind: FormulaTree.Kind) -> some View {
        Button {
            let destination = tree.wrap(id: keyboard.focusedID, kind: kind) ?? tree.wrap(id: nil, kind: kind)
            keyboard.configure(tree)
            if let destination { keyboard.focus(FormulaNavigationTarget(id: destination, caret: .start)) }
        } label: { Label(title, systemImage: symbol) }
    }

    private func installPresentation(_ source: String) {
        var presentation = FormulaTree.fromSource(source)
        presentation.reusePresentationIdentity(from: tree)
        // Loading a layout must not rewrite a saved document or create an undo entry.
        lastRenderedSource = presentation.source
        lastAcceptedSource = source
        sourceDraft = source
        tree = presentation
        keyboard.configure(presentation)
    }

    private func editSource(_ value: String) {
        var presentation = FormulaTree.fromSource(value)
        presentation.reusePresentationIdentity(from: tree)
        lastRenderedSource = presentation.source
        sourceDraft = value
        tree = presentation
        keyboard.configure(presentation)
        publish(value)
    }

    private func publish(_ value: String) {
        guard pendingExternalSource == nil else { return }
        lastAcceptedSource = value
        if usesDocumentUndo { if source != value { source = value } }
        else { history.replace(with: value) }
    }
}

private struct FormulaNodeView: View {
    @Binding var node: FormulaTree
    var keyboard: FormulaKeyboardController
    var undoManager: UndoManager?
    var size: CGFloat
    var label: String

    var body: some View { content }

    private var content: AnyView {
        switch node.kind {
        case .atom:
            return AnyView(NativeFormulaField(text: $node.text, id: node.id, fontSize: size, label: label,
                                             keyboard: keyboard, undoManager: undoManager)
                .fixedSize(horizontal: true, vertical: true)
                .frame(minWidth: 20, minHeight: size + 5)
                .background(keyboard.focusedID == node.id ? Color.accentColor.opacity(0.08) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 3)))
        case .row:
            return AnyView(HStack(alignment: .center, spacing: 3) { children(size: size) })
        case .fraction:
            return AnyView(VStack(spacing: 3) {
                child(0, size: size * 0.93, name: "分子")
                Rectangle().fill(.primary).frame(height: 1)
                child(1, size: size * 0.93, name: "分母")
            }.fixedSize().padding(.horizontal, 3).accessibilityLabel("分数"))
        case .root:
            return AnyView(HStack(alignment: .center, spacing: 0) {
                Text("√").font(.system(size: size * 1.45, design: .serif))
                VStack(spacing: 1) {
                    Rectangle().fill(.primary).frame(height: 1)
                    child(0, size: size, name: "根号内")
                }.fixedSize()
            }.accessibilityLabel("平方根"))
        case .power:
            return AnyView(HStack(alignment: .top, spacing: 0) {
                child(0, size: size, name: "底数").padding(.top, size * 0.35)
                child(1, size: size * 0.73, name: "指数")
            }.accessibilityLabel("幂"))
        case .subscripted:
            return AnyView(HStack(alignment: .bottom, spacing: 0) {
                child(0, size: size, name: "标识符").padding(.bottom, size * 0.28)
                child(1, size: size * 0.73, name: "下标")
            }.accessibilityLabel("下标"))
        case .matrix:
            return AnyView(HStack(spacing: 5) {
                BracketShape(left: true).stroke(.primary, lineWidth: 1.3).frame(width: 5)
                Grid(horizontalSpacing: 12, verticalSpacing: 6) {
                    ForEach(node.children.indices, id: \.self) { row in
                        GridRow {
                            ForEach(node.children[row].children.indices, id: \.self) { column in
                                FormulaNodeView(node: $node.children[row].children[column], keyboard: keyboard, undoManager: undoManager,
                                                size: size, label: "\(label)，矩阵第 \(row + 1) 行第 \(column + 1) 列")
                            }
                        }
                    }
                }
                BracketShape(left: false).stroke(.primary, lineWidth: 1.3).frame(width: 5)
            }.fixedSize().accessibilityLabel("矩阵").contextMenu {
                Button("添加一行") {
                    node.children.append(FormulaTree(kind: .row, children: (0..<(node.children.first?.children.count ?? 2)).map { _ in .atom() }))
                }.disabled(keyboard.isComposing)
                Button("添加一列") {
                    for index in node.children.indices { node.children[index].children.append(.atom()) }
                }.disabled(keyboard.isComposing)
                Button("删除末行") { if node.children.count > 1 { node.children.removeLast() } }.disabled(keyboard.isComposing)
                Button("删除末列") {
                    if (node.children.first?.children.count ?? 0) > 1 {
                        for index in node.children.indices { node.children[index].children.removeLast() }
                    }
                }.disabled(keyboard.isComposing)
            })
        case .cases:
            return AnyView(HStack(spacing: 5) {
                Text("{").font(.system(size: size * CGFloat(max(2, node.children.count)), design: .serif))
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                    ForEach(node.children.indices, id: \.self) { row in
                        GridRow {
                            FormulaNodeView(node: $node.children[row].children[0], keyboard: keyboard, undoManager: undoManager,
                                            size: size, label: "\(label)，第 \(row + 1) 段的值")
                            Text("当").font(.caption).foregroundStyle(.secondary)
                            FormulaNodeView(node: $node.children[row].children[1], keyboard: keyboard, undoManager: undoManager,
                                            size: size * 0.8, label: "\(label)，第 \(row + 1) 段的条件")
                        }
                    }
                }
            }.fixedSize().accessibilityLabel("分段函数").contextMenu {
                Button("添加分段") { node.children.append(FormulaTree(kind: .row, children: [.atom(), .atom()])) }.disabled(keyboard.isComposing)
                Button("删除末段") { if node.children.count > 1 { node.children.removeLast() } }.disabled(keyboard.isComposing)
            })
        }
    }

    private func child(_ index: Int, size: CGFloat, name: String) -> some View {
        Group {
            if node.children.indices.contains(index) {
                FormulaNodeView(node: $node.children[index], keyboard: keyboard, undoManager: undoManager, size: size, label: "\(label)，\(name)")
            }
        }
    }

    private func children(size: CGFloat) -> some View {
        ForEach(node.children.indices, id: \.self) { index in
            FormulaNodeView(node: $node.children[index], keyboard: keyboard, undoManager: undoManager, size: size, label: "\(label)，第 \(index + 1) 项")
        }
    }
}

private struct BracketShape: Shape {
    var left: Bool
    func path(in rect: CGRect) -> Path {
        Path { path in
            let inner = left ? rect.maxX : rect.minX
            let outer = left ? rect.minX : rect.maxX
            path.move(to: CGPoint(x: inner, y: rect.minY))
            path.addLine(to: CGPoint(x: outer, y: rect.minY))
            path.addLine(to: CGPoint(x: outer, y: rect.maxY))
            path.addLine(to: CGPoint(x: inner, y: rect.maxY))
        }
    }
}
#endif
