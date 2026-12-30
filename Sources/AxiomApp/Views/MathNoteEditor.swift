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
    @State private var values: [String: MathNoteValue] = [:]
    @State private var parsedFormulas: [String: MathExpression] = [:]
    @State private var message: String?

    private struct EvaluationKey: Hashable {
        var revision: UUID
        var source: String
    }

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
        .task(id: EvaluationKey(revision: workspace.revision, source: source)) { await evaluateValues() }
        .sheet(item: $editing) { edit in
            MathNoteEditSheet(edit: edit, knownFunctions: WorkspaceEvaluator.functionNames(in: workspace),
                              customFunctions: WorkspaceEvaluator.customFunctionNames(in: workspace)) { kind, expression in
                let original = source as NSString
                guard edit.range.location >= 0, NSMaxRange(edit.range) <= original.length,
                      original.substring(with: edit.range) == edit.original else {
                    message = "笔记在编辑公式期间已改变。请重新选择该公式，当前内容已保留。"
                    return
                }
                source = original.replacingCharacters(in: edit.range, with: kind.encode(expression))
            }
        }
    }

    private func evaluateValues() async {
        let snapshot = workspace, noteSource = source
        let runs = MathNoteMarkup.runs(noteSource)
        let expressions = Array(Set(runs.filter { $0.kind == .value }.map(\.expression))).sorted()
        let formulas = Array(Set(runs.filter { $0.kind == .inlineFormula || $0.kind == .displayedFormula }.map(\.expression))).sorted()
        guard !expressions.isEmpty || !formulas.isEmpty else { values = [:]; parsedFormulas = [:]; return }
        let worker = Task.detached(priority: .userInitiated) {
            var values: [String: MathNoteValue] = [:]
            var parsed: [String: MathExpression] = [:]
            // Reserve the same document functions used for calculation. A fresh
            // standalone parser could misread f(x) as multiplication instead.
            if let parser = try? WorkspaceEvaluator.makeEngine(snapshot, deferScalarDefinitions: true).0 {
                for formula in formulas.prefix(128) {
                    if Task.isCancelled { break }
                    if let expression = try? parser.parse(formula) { parsed[formula] = expression }
                }
            }
            do {
                let document = try JSONValue.from(snapshot)
                let service = AutomationService()
                for (index, expression) in expressions.enumerated() {
                    if Task.isCancelled { break }
                    guard index < 128 else {
                        values[expression] = MathNoteValue(text: "每篇笔记最多计算 128 个不同变量标记；请拆分笔记。", isError: true)
                        continue
                    }
                    do {
                        var arguments: [String: JSONValue] = ["document": document, "expression": .string(expression)]
                        if snapshot.mode == .professional, snapshot.settings.precision > 15 {
                            arguments["digits"] = .number(Double(snapshot.settings.precision))
                        }
                        let result = try service.execute(AutomationRequest(operation: "evaluate", arguments: arguments))
                        let text = try result["decimal"].stringValue ?? result["text"].stringValue ?? result.json()
                        values[expression] = MathNoteValue(text: text, notes: result["notes"].arrayValue?.compactMap(\.stringValue) ?? [])
                    } catch { values[expression] = MathNoteValue(text: error.localizedDescription, isError: true) }
                }
            } catch {
                for expression in expressions { values[expression] = MathNoteValue(text: error.localizedDescription, isError: true) }
            }
            return (values: values, formulas: parsed)
        }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled, workspace.revision == snapshot.revision, source == noteSource else { return }
        values = result.values
        parsedFormulas = result.formulas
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
