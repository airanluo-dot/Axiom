#if os(macOS)
import SwiftUI
import AxiomDocument
import AxiomAutomation
import AxiomMath

struct MathNoteEditor: View {
    @Binding var source: String
    var workspace: WorkspaceDocument
    @Environment(\.undoManager) private var undoManager
    @Environment(\.colorScheme) private var colorScheme
    @State private var showsSource = false
    @State private var command: MathNoteCommand?
    @State private var editing: MathNoteEdit?
    @State private var evaluation: WorkspaceNoteEvaluation?
    @State private var message: String?

    private var evaluationInput: WorkspaceNoteInput { .init(document: workspace, source: source) }
    private var values: [String: MathNoteValue] { evaluation?.current(for: evaluationInput)?.values ?? [:] }
    private var parsedFormulas: [String: MathExpression] { evaluation?.current(for: evaluationInput)?.parsedFormulas ?? [:] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if !showsSource {
                    Button("插入公式", systemImage: "function") { command = MathNoteCommand(kind: .insertFormula) }
                    Button("插入变量", systemImage: "number") { command = MathNoteCommand(kind: .insertValue) }
                    Button("编辑所选公式", systemImage: "pencil") { command = MathNoteCommand(kind: .editSelection) }
                }
                Spacer()
                Toggle("源文本", isOn: $showsSource).toggleStyle(.button)
            }.controlSize(.small)
            if showsSource {
                TextEditor(text: $source).font(.system(.body, design: .monospaced))
                    .frame(minHeight: 180, idealHeight: 250, maxHeight: 500)
                    .scrollContentBackground(.hidden)
                    .accessibilityLabel("数学笔记源文本")
            } else {
                NativeMathNoteEditor(source: $source, values: values, parsedFormulas: parsedFormulas, command: command,
                                     colorScheme: colorScheme, undoManager: undoManager, customFunctions: WorkspaceEvaluator.customFunctionNames(in: workspace),
                                     requestEdit: { editing = $0; message = nil }, reportMessage: { message = $0 })
                    .frame(minHeight: 180, idealHeight: 250, maxHeight: 500)
            }
            Text("行内公式使用 $…$，较大的公式使用 $$…$$；{{a}} 或 {{表达式}} 显示文档中的动态计算值。复制保留可编辑源文本。")
                .font(.caption).foregroundStyle(.secondary)
            if let message { Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
            if values.values.contains(where: { $0.isError || !$0.notes.isEmpty }) {
                DisclosureGroup("变量计算信息") {
                    ForEach(values.keys.sorted(), id: \.self) { expression in
                        if let value = values[expression], value.isError || !value.notes.isEmpty {
                            Text(expression).font(.caption.weight(.semibold))
                            if value.isError { Text(value.text).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
                            ForEach(Array(value.notes.enumerated()), id: \.offset) { _, note in
                                Text(note).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                        }
                    }
                }
            }
        }
        .task(id: evaluationInput) { await evaluateValues() }
        .sheet(item: $editing) { edit in
            MathNoteEditSheet(edit: edit, knownFunctions: WorkspaceEvaluator.functionNames(in: workspace),
                              customFunctions: WorkspaceEvaluator.customFunctionNames(in: workspace)) { kind, expression in
                guard let changed = edit.sourceEdit.applying(kind.encode(expression), to: source) else {
                    message = "笔记在编辑公式期间已改变。请重新选择该公式，当前内容已保留。"
                    return
                }
                source = changed
            }
        }
    }

    private func evaluateValues() async {
        let input = evaluationInput
        let worker = Task.detached(priority: .userInitiated) { try input.evaluate() }
        do {
            let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, result.current(for: evaluationInput) != nil else { return }
            evaluation = result
        } catch is CancellationError { return }
        catch { message = error.localizedDescription }
    }

}

private struct MathNoteEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    var edit: MathNoteEdit
    var knownFunctions: Set<String>
    var customFunctions: Set<String>
    var apply: (MathNoteTokenKind, String) -> Void
    @State private var expression = ""
    @State private var kind = MathNoteTokenKind.inlineFormula

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("编辑笔记公式").font(.title2)
            Picker("显示方式", selection: $kind) {
                Text("行内公式").tag(MathNoteTokenKind.inlineFormula)
                Text("大号公式").tag(MathNoteTokenKind.displayedFormula)
                Text("动态计算值").tag(MathNoteTokenKind.value)
            }.pickerStyle(.segmented)
            FormulaEditor(source: $expression, knownFunctions: knownFunctions, customFunctions: customFunctions)
            if kind == .value {
                Text("使用工作区中的变量、函数与角度设置计算；内容会随文档更新。").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("应用") { apply(kind, expression); dismiss() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24).frame(width: 600)
        .onAppear { expression = edit.expression; kind = edit.kind }
    }
}
#endif
