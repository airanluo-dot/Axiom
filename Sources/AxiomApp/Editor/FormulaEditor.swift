#if os(macOS)
import SwiftUI
import AxiomMath
import AxiomAutomation

struct FormulaEditor: View {
    @Environment(\.undoManager) private var documentUndoManager
    @Binding var source: String
    var usesDocumentUndo = false
    var knownFunctions = MathEngine.builtinFunctionNames
    var customFunctions: Set<String> = []
    @State private var tree = FormulaTree.atom()
    @State private var isSourceVisible = false
    @State private var lastRenderedSource = ""
    @State private var lastAcceptedSource = ""
    @State private var sourceDraft = ""
    // Only a document/structure replacement can push text back into the
    // source field. AppKit owns the selection during a local typing burst.
    @State private var sourceRevision: UInt64 = 0
    @State private var sourceIsComposing = false
    @State private var pendingExternalSource: String?
    @State private var pendingContextRefresh = false
    @State private var keyboard = FormulaKeyboardController()
    @State private var history = FormulaDraftHistory()
    @State private var editingError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                Menu {
                    templateButton("分数", symbol: "divide", kind: .fraction)
                    templateButton("平方根", symbol: "x.squareroot", kind: .root)
                    templateButton("任意次根", symbol: "x.squareroot", kind: .indexedRoot)
                    templateButton("幂", symbol: "x.squareroot", kind: .power)
                    templateButton("下标", symbol: "textformat.subscript", kind: .subscripted)
                    templateButton("矩阵", symbol: "tablecells", kind: .matrix)
                    templateButton("分段函数", symbol: "curlybraces", kind: .cases)
                } label: { Label("插入结构", systemImage: "plus") }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(isComposing)
                Menu {
                    Button("复制源表达式") { copy(.source) }
                    Button("复制 LaTeX") { copy(.latex) }
                    Button("复制 MathML") { copy(.mathML) }
                    Divider()
                    Button("选择所在结构") {
                        if let atom = keyboard.currentSelection?.id { _ = keyboard.selectParent(from: atom) }
                    }.disabled(keyboard.currentSelection == nil)
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).fixedSize().disabled(isComposing)
                if !isComposing, keyboard.selectedStructureID == nil,
                   let entry = tree.matrixShortcut(at: keyboard.currentSelection) {
                    Button("展开为 \(entry.shortcut.rows) × \(entry.shortcut.columns) 零矩阵") {
                        keyboard.requestTemplate(.matrix)
                    }
                    .controlSize(.small)
                    .accessibilityHint("替换快捷写法并选中第一个单元格。也可按 Command Option M。")
                }
                Spacer()
                Toggle("源表达式", isOn: $isSourceVisible)
                    .accessibilityIdentifier("formula.source.toggle")
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .help("编辑可复制的纯文本或 LaTeX 输入")
                    .disabled(isComposing)
            }
            ScrollView(.horizontal) {
                FormulaNodeView(node: $tree, keyboard: keyboard, undoManager: activeUndoManager, size: 22, label: "公式", isRoot: true)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 2)
                    .frame(minHeight: 48, alignment: .leading)
            }
            .accessibilityLabel("结构化公式编辑器")
            if isSourceVisible {
                NativeFormulaSourceEditor(text: Binding(get: { sourceDraft }, set: editSource), revision: sourceRevision,
                                          undoManager: activeUndoManager,
                                          composing: { sourceIsComposing = $0 }, knownFunctions: knownFunctions,
                                          customFunctions: effectiveCustomFunctions, reportError: { editingError = $0 })
                    .frame(minHeight: 64, idealHeight: 90, maxHeight: 160)
                    .padding(5)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
            }
            if keyboard.focusedID != nil || keyboard.selectedStructureID != nil {
                Text(keyboard.selectedStructureID == nil
                     ? "Tab 移动到下一槽位；边界 Shift＋方向键选择结构。⌘⌥F 分数、⌘⌥R 根式、⌘⌥P 指数、⌘⌥I 下标、⌘⌥M 矩阵。"
                     : "已选择高亮结构。输入或粘贴可替换；⌘C 复制，Delete 删除，Esc 取消。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if let editingError { Label(editingError, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.red).textSelection(.enabled) }
            if let pendingExternalSource {
                VStack(alignment: .leading, spacing: 6) {
                    Text("输入法组合期间文档发生了另一项更改。当前输入已保留，尚未覆盖文档版本。")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("应用当前输入") {
                            self.pendingExternalSource = nil; publish(sourceDraft)
                            if pendingContextRefresh { refreshContext() }
                        }
                        Button("载入文档版本") { self.pendingExternalSource = nil; installPresentation(pendingExternalSource) }
                    }.controlSize(.small).disabled(isComposing)
                }
            }
        }
        .onAppear {
            history.configure(value: source) { source = $0 }
            configureCommands()
            installPresentation(source)
        }
        .onChange(of: [knownFunctions, effectiveCustomFunctions]) { _, _ in refreshContext() }
        .onChange(of: isComposing) { _, composing in
            if !composing, pendingContextRefresh, pendingExternalSource == nil { refreshContext() }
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
            replaceSourceFromModel(value.source)
            publish(value.source)
        }
        .onDisappear {
            history.finish()
            keyboard.insertContent = nil; keyboard.insertTemplate = nil; keyboard.editGrid = nil; keyboard.reportError = nil
        }
    }

    private var isComposing: Bool { keyboard.isComposing || sourceIsComposing }
    private var activeUndoManager: UndoManager? { usesDocumentUndo ? documentUndoManager : history.manager }
    private var effectiveCustomFunctions: Set<String> {
        guard let name = WorkspaceEvaluator.declaredFunctionName(in: source) else { return customFunctions }
        return customFunctions.union([name])
    }

    private func refreshContext() {
        configureCommands()
        guard !isComposing, pendingExternalSource == nil else { pendingContextRefresh = true; return }
        installPresentation(source)
    }

    private func templateButton(_ title: String, symbol: String, kind: FormulaTree.Kind) -> some View {
        Button {
            keyboard.requestTemplate(kind)
        } label: { Label(title, systemImage: symbol) }
    }

    private func configureCommands() {
        keyboard.knownFunctions = knownFunctions
        keyboard.customFunctions = effectiveCustomFunctions
        keyboard.reportError = { editingError = $0 }
        keyboard.insertTemplate = { kind, selection, selected in
            applyEdit { try $0.insertTemplate(kind, at: selection, wrapping: selected, customFunctions: effectiveCustomFunctions) }
        }
        keyboard.insertContent = { content, selection, selected in
            applyEdit { try $0.insert(content, at: selection, replacing: selected) }
        }
        keyboard.editGrid = { operation, id, focus in
            applyEdit { try $0.editGrid(operation, nodeID: id, focusedAtom: focus) }
        }
    }

    private func applyEdit(_ operation: (inout FormulaTree) throws -> FormulaNavigationTarget) {
        do {
            var replacement = tree
            let target = try operation(&replacement)
            if replacement.kind != .atom && replacement.kind != .row { replacement = replacement.withInsertionEdges }
            editingError = nil
            keyboard.clearStructuralSelection()
            lastRenderedSource = replacement.source
            replaceSourceFromModel(replacement.source)
            tree = replacement
            keyboard.configure(replacement)
            publish(replacement.source)
            keyboard.focus(target)
        } catch { editingError = error.localizedDescription }
    }

    private func copy(_ format: FormulaClipboardFormat) {
        do {
            try FormulaClipboard.write(keyboard.selectedSource(fallback: sourceDraft), to: .general, format: format,
                                       knownFunctions: knownFunctions, customFunctions: effectiveCustomFunctions)
            editingError = nil
        } catch { editingError = error.localizedDescription }
    }

    private func installPresentation(_ source: String) {
        var presentation = FormulaTree.fromSource(source, knownFunctions: knownFunctions, customFunctions: effectiveCustomFunctions).withInsertionEdges
        presentation.reusePresentationIdentity(from: tree)
        // Loading a layout must not rewrite a saved document or create an undo entry.
        lastRenderedSource = presentation.source
        lastAcceptedSource = source
        replaceSourceFromModel(source)
        editingError = nil
        pendingContextRefresh = false
        tree = presentation
        keyboard.clearStructuralSelection()
        keyboard.configure(presentation)
    }

    private func replaceSourceFromModel(_ replacement: String) {
        guard sourceDraft != replacement else { return }
        sourceDraft = replacement
        sourceRevision &+= 1
    }

    private func editSource(_ value: String) {
        var presentation = FormulaTree.fromSource(value, knownFunctions: knownFunctions, customFunctions: effectiveCustomFunctions).withInsertionEdges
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
    var isRoot = false
    var isInsertionEdge = false

    var body: some View {
        content.background(keyboard.selectedStructureID == node.id ? Color.accentColor.opacity(0.18) : Color.clear,
                           in: RoundedRectangle(cornerRadius: 4))
    }

    private var content: AnyView {
        switch node.kind {
        case .atom:
            return AnyView(NativeFormulaField(text: $node.text, id: node.id, fontSize: size, label: label,
                                             keyboard: keyboard, undoManager: undoManager, showsEmptySlot: !isInsertionEdge)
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
        case .indexedRoot:
            return AnyView(HStack(alignment: .top, spacing: 0) {
                child(1, size: size * 0.65, name: "根指数").padding(.top, 1)
                HStack(spacing: 0) {
                    Text("√").font(.system(size: size * 1.45, design: .serif))
                    VStack(spacing: 1) {
                        Rectangle().fill(.primary).frame(height: 1)
                        child(0, size: size, name: "根号内")
                    }.fixedSize()
                }.padding(.top, size * 0.2)
            }.accessibilityLabel("任意次根"))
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
                gridButton("在当前行上方插入", .rowBefore)
                gridButton("在当前行下方插入", .rowAfter)
                gridButton("在当前列左侧插入", .columnBefore)
                gridButton("在当前列右侧插入", .columnAfter)
                Divider()
                gridButton("删除当前行", .deleteRow).disabled(node.children.count <= 1)
                gridButton("删除当前列", .deleteColumn).disabled((node.children.first?.children.count ?? 0) <= 1)
            })
        case .cases:
            return AnyView(HStack(spacing: 5) {
                Text("{").font(.system(size: size * CGFloat(max(2, node.children.count)), design: .serif))
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                    ForEach(node.children.indices, id: \.self) { row in
                        GridRow {
                            FormulaNodeView(node: $node.children[row].children[0], keyboard: keyboard, undoManager: undoManager,
                                            size: size, label: "\(label)，第 \(row + 1) 段的值")
                            if node.children[row].children.count > 1 {
                                Text("当").font(.caption).foregroundStyle(.secondary)
                                FormulaNodeView(node: $node.children[row].children[1], keyboard: keyboard, undoManager: undoManager,
                                                size: size * 0.8, label: "\(label)，第 \(row + 1) 段的条件")
                            } else { Text("其余情况").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }.fixedSize().accessibilityLabel("分段函数").contextMenu {
                gridButton("在当前段之前插入", .rowBefore)
                gridButton("在当前段之后插入", .rowAfter)
                gridButton("添加其余情况", .otherwise).disabled(node.children.contains(where: { $0.children.count == 1 }))
                gridButton("删除当前分段", .deleteRow).disabled(node.children.count <= 1)
            })
        }
    }

    private func gridButton(_ title: String, _ operation: FormulaGridEdit) -> some View {
        Button(title) { keyboard.requestGrid(operation, id: node.id) }.disabled(keyboard.isComposing)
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
            FormulaNodeView(node: $node.children[index], keyboard: keyboard, undoManager: undoManager, size: size,
                            label: "\(label)，第 \(index + 1) 项",
                            isInsertionEdge: isRoot && (index == 0 || index == node.children.count - 1) && node.children[index].text.isEmpty)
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
