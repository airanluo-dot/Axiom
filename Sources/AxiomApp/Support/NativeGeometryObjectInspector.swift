#if os(macOS)
import SwiftUI
import AxiomDocument
import AxiomGeometry

/// Local field drafts are never document bindings. Each explicit application
/// produces one validated replacement for the existing document undo path.
struct NativeGeometryObjectInspector: View {
    let node: GeometryNode
    let geometry: GeometryDocument
    let source: String
    let values: [String: GeometryValue]
    let workspace: WorkspaceDocument
    let blockID: UUID
    let submit: (GeometryDocument, GeometryDocument) throws -> Void
    @State private var drafts: [String: NativeGeometryDraft] = [:]
    @State private var errors: [String: String] = [:]

    private var fields: [NativeGeometryParameter] {
        NativeGeometryEditing.parameters(for: node.construction, values: values)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            symbolEditor
            if !fields.isEmpty {
                Text("参数表达式").font(.caption.weight(.semibold))
                Text("应用后随文档变量联动。留空可恢复该参数的存储值。")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(fields) { field in parameterEditor(field) }
            }
        }
    }

    private var symbolEditor: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("表达式中的名称").font(.caption.weight(.semibold))
            HStack {
                TextField("可选名称，如 C", text: binding("symbol", current: node.symbol ?? "", usesAngle: false))
                    .textFieldStyle(.roundedBorder).onSubmit(applySymbol)
                    .accessibilityIdentifier("geometry.symbol." + node.id)
                Button("应用", action: applySymbol).controlSize(.small)
            }
            draftStatus("symbol")
            if let error = errors["symbol"] { errorText(error) }
        }
    }

    private func parameterEditor(_ field: NativeGeometryParameter) -> some View {
        let key = "parameter." + field.id
        return VStack(alignment: .leading, spacing: 4) {
            Text(field.inputTitle(degrees: workspace.settings.angleMode == "degrees")).font(.caption)
            Text("存储值：" + field.storedDescription).font(.caption2).foregroundStyle(.secondary)
            TextField("变量或表达式", text: binding(key, current: node.parameterExpressions?[field.id] ?? "", usesAngle: true))
                .textFieldStyle(.roundedBorder).onSubmit { applyParameter(field) }
                .accessibilityLabel(field.title + "表达式")
                .accessibilityIdentifier("geometry.parameter." + node.id + "." + field.id)
            HStack {
                Button("应用表达式") { applyParameter(field) }
                Button("恢复存储值") { applyParameter(field, restore: true) }
                    .disabled(node.parameterExpressions?[field.id] == nil && drafts[key] == nil)
            }.controlSize(.small)
            if !field.detail.isEmpty { Text(field.detail).font(.caption2).foregroundStyle(.secondary) }
            draftStatus(key)
            if let error = errors[key] { errorText(error) }
        }
    }

    @ViewBuilder private func draftStatus(_ key: String) -> some View {
        if let draft = drafts[key], isStale(draft) {
            Text("文档或角度单位已改变，草稿仍已保留。检查当前对象后再应用。")
                .font(.caption).foregroundStyle(.orange)
            HStack {
                Button("基于当前版本") {
                    var updated = draft
                    updated.originalSource = source
                    if updated.angleUnit != nil { updated.angleUnit = workspace.settings.angleMode }
                    drafts[key] = updated; errors[key] = nil
                }
                Button("放弃草稿") { drafts[key] = nil; errors[key] = nil }
            }.controlSize(.small)
        }
    }

    private func errorText(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.red).textSelection(.enabled)
    }
    private func isStale(_ draft: NativeGeometryDraft) -> Bool {
        do {
            try draft.check(currentSource: source, currentAngleUnit: workspace.settings.angleMode)
            return false
        } catch { return true }
    }
    private func binding(_ key: String, current: String, usesAngle: Bool) -> Binding<String> {
        Binding(get: { drafts[key]?.text ?? current }, set: { value in
            var draft = drafts[key] ?? NativeGeometryDraft(text: current, originalSource: source,
                angleUnit: usesAngle ? workspace.settings.angleMode : nil)
            draft.text = value; drafts[key] = draft; errors[key] = nil
        })
    }
    private func checkedDraft(_ key: String, current: String, usesAngle: Bool) throws -> NativeGeometryDraft {
        let draft = drafts[key] ?? NativeGeometryDraft(text: current, originalSource: source,
            angleUnit: usesAngle ? workspace.settings.angleMode : nil)
        try draft.check(currentSource: source, currentAngleUnit: workspace.settings.angleMode)
        return draft
    }
    private func applySymbol() {
        do {
            let draft = try checkedDraft("symbol", current: node.symbol ?? "", usesAngle: false)
            let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let replacement = try NativeGeometryEditing.settingSymbol(text.isEmpty ? nil : text, nodeID: node.id,
                in: geometry, workspace: workspace, blockID: blockID)
            if replacement != geometry { try submit(replacement, geometry) }
            drafts["symbol"] = nil; errors["symbol"] = nil
        } catch { errors["symbol"] = error.localizedDescription }
    }
    private func applyParameter(_ field: NativeGeometryParameter, restore: Bool = false) {
        let key = "parameter." + field.id
        do {
            let draft = try checkedDraft(key, current: node.parameterExpressions?[field.id] ?? "", usesAngle: true)
            let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let replacement = try NativeGeometryEditing.settingParameter(restore || text.isEmpty ? nil : text,
                key: field.id, nodeID: node.id, in: geometry, workspace: workspace, blockID: blockID)
            if replacement != geometry { try submit(replacement, geometry) }
            drafts[key] = nil; errors[key] = nil
        } catch { errors[key] = error.localizedDescription }
    }
}
#endif
