#if os(macOS)
import SwiftUI

struct FormulaEditor: View {
    @Binding var source: String
    @State private var tree = FormulaTree.atom()
    @State private var isSourceVisible = false
    @State private var lastRenderedSource = ""
    @FocusState private var focusedAtom: UUID?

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
                Spacer()
                Toggle("源表达式", isOn: $isSourceVisible)
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .help("编辑可复制的纯文本或 LaTeX 输入")
            }
            ScrollView(.horizontal) {
                FormulaNodeView(node: $tree, focus: $focusedAtom, size: 22)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 2)
                    .frame(minHeight: 48, alignment: .leading)
            }
            .accessibilityLabel("结构化公式编辑器")
            if isSourceVisible {
                TextField("输入表达式、Unicode 或 LaTeX", text: $source, axis: .vertical)
                    .font(.system(.body, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...8)
                    .accessibilityLabel("公式源表达式")
            }
        }
        .onAppear { installPresentation(source) }
        .onChange(of: source) { _, value in
            if tree.source != value { installPresentation(value) }
        }
        .onChange(of: tree) { _, value in
            guard value.source != lastRenderedSource else { return }
            lastRenderedSource = value.source
            if source != value.source { source = value.source }
        }
    }

    private func templateButton(_ title: String, symbol: String, kind: FormulaTree.Kind) -> some View {
        Button {
            if let focus = tree.wrap(id: focusedAtom, kind: kind) { focusedAtom = focus }
            else { focusedAtom = tree.wrap(id: nil, kind: kind) }
        } label: { Label(title, systemImage: symbol) }
    }

    private func installPresentation(_ source: String) {
        let presentation = FormulaTree.fromSource(source)
        // Loading a layout must not rewrite a saved document or create an undo entry.
        lastRenderedSource = presentation.source
        tree = presentation
    }
}

private struct FormulaNodeView: View {
    @Binding var node: FormulaTree
    var focus: FocusState<UUID?>.Binding
    var size: CGFloat

    var body: some View { content }

    private var content: AnyView {
        switch node.kind {
        case .atom:
            return AnyView(TextField("□", text: $node.text)
                .textFieldStyle(.plain)
                .font(.system(size: size, design: .serif))
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 20, minHeight: size + 5)
                .focused(focus, equals: node.id)
                .accessibilityLabel("公式内容")
                .padding(.horizontal, 3)
                .background(focus.wrappedValue == node.id ? Color.accentColor.opacity(0.08) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 3)))
        case .row:
            return AnyView(HStack(alignment: .center, spacing: 3) { children(size: size) })
        case .fraction:
            return AnyView(VStack(spacing: 3) {
                child(0, size: size * 0.93)
                Rectangle().fill(.primary).frame(height: 1)
                child(1, size: size * 0.93)
            }.fixedSize().padding(.horizontal, 3).accessibilityLabel("分数"))
        case .root:
            return AnyView(HStack(alignment: .center, spacing: 0) {
                Text("√").font(.system(size: size * 1.45, design: .serif))
                VStack(spacing: 1) {
                    Rectangle().fill(.primary).frame(height: 1)
                    child(0, size: size)
                }.fixedSize()
            }.accessibilityLabel("平方根"))
        case .power:
            return AnyView(HStack(alignment: .top, spacing: 0) {
                child(0, size: size).padding(.top, size * 0.35)
                child(1, size: size * 0.73)
            }.accessibilityLabel("幂"))
        case .subscripted:
            return AnyView(HStack(alignment: .bottom, spacing: 0) {
                child(0, size: size).padding(.bottom, size * 0.28)
                child(1, size: size * 0.73)
            }.accessibilityLabel("下标"))
        case .matrix:
            return AnyView(HStack(spacing: 5) {
                BracketShape(left: true).stroke(.primary, lineWidth: 1.3).frame(width: 5)
                Grid(horizontalSpacing: 12, verticalSpacing: 6) {
                    ForEach(node.children.indices, id: \.self) { row in
                        GridRow {
                            ForEach(node.children[row].children.indices, id: \.self) { column in
                                FormulaNodeView(node: $node.children[row].children[column], focus: focus, size: size)
                            }
                        }
                    }
                }
                BracketShape(left: false).stroke(.primary, lineWidth: 1.3).frame(width: 5)
            }.fixedSize().accessibilityLabel("矩阵").contextMenu {
                Button("添加一行") {
                    node.children.append(FormulaTree(kind: .row, children: (0..<(node.children.first?.children.count ?? 2)).map { _ in .atom() }))
                }
                Button("添加一列") {
                    for index in node.children.indices { node.children[index].children.append(.atom()) }
                }
                Button("删除末行") { if node.children.count > 1 { node.children.removeLast() } }
                Button("删除末列") {
                    if (node.children.first?.children.count ?? 0) > 1 {
                        for index in node.children.indices { node.children[index].children.removeLast() }
                    }
                }
            })
        case .cases:
            return AnyView(HStack(spacing: 5) {
                Text("{").font(.system(size: size * CGFloat(max(2, node.children.count)), design: .serif))
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                    ForEach(node.children.indices, id: \.self) { row in
                        GridRow {
                            FormulaNodeView(node: $node.children[row].children[0], focus: focus, size: size)
                            Text("当").font(.caption).foregroundStyle(.secondary)
                            FormulaNodeView(node: $node.children[row].children[1], focus: focus, size: size * 0.8)
                        }
                    }
                }
            }.fixedSize().accessibilityLabel("分段函数").contextMenu {
                Button("添加分段") { node.children.append(FormulaTree(kind: .row, children: [.atom(), .atom()])) }
                Button("删除末段") { if node.children.count > 1 { node.children.removeLast() } }
            })
        }
    }

    private func child(_ index: Int, size: CGFloat) -> some View {
        Group {
            if node.children.indices.contains(index) {
                FormulaNodeView(node: $node.children[index], focus: focus, size: size)
            }
        }
    }

    private func children(size: CGFloat) -> some View {
        ForEach(node.children.indices, id: \.self) { index in
            FormulaNodeView(node: $node.children[index], focus: focus, size: size)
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
