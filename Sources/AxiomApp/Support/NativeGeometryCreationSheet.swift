#if os(macOS)
import SwiftUI
import AxiomDocument
import AxiomGeometry

struct NativeGeometryCreationSheet: View {
    @Environment(\.dismiss) private var dismiss
    let kind: NativeGeometryCreationKind
    let geometry: GeometryDocument
    let source: String
    let values: [String: GeometryValue]
    let workspace: WorkspaceDocument
    let submit: (GeometryNode, String, GeometryDocument) throws -> Void
    @State private var conicKind = NativeConicKind.ellipse
    @State private var hostID: String
    @State private var inputs: [String: NativeGeometryInput]
    @State private var label: String
    @State private var symbol = ""
    @State private var originalSource: String
    @State private var originalGeometry: GeometryDocument
    @State private var originalAngleUnit: String
    @State private var error: String?

    init(kind: NativeGeometryCreationKind, geometry: GeometryDocument, source: String,
         values: [String: GeometryValue], workspace: WorkspaceDocument, selection: [String],
         submit: @escaping (GeometryNode, String, GeometryDocument) throws -> Void) {
        self.kind = kind; self.geometry = geometry; self.source = source
        self.values = values; self.workspace = workspace; self.submit = submit
        let supported = geometry.nodes.filter { node in
            guard let value = values[node.id] else { return false }
            return (try? NativeGeometryEditing.gliderConstruction(hostID: node.id, value: value)) != nil
        }
        let host = supported.first { selection.contains($0.id) } ?? supported.first
        _hostID = State(initialValue: host?.id ?? "")
        let construction: GeometryConstruction
        if kind == .glider, let host, let value = values[host.id],
           let glider = try? NativeGeometryEditing.gliderConstruction(hostID: host.id, value: value) {
            construction = glider
        } else { construction = NativeConicKind.ellipse.construction }
        _inputs = State(initialValue: NativeGeometryEditing.inputs(
            for: NativeGeometryEditing.parameters(for: construction, values: values), degrees: workspace.settings.angleMode == "degrees"))
        _label = State(initialValue: kind == .conic ? "圆锥曲线" : "滑动点")
        _originalSource = State(initialValue: source)
        _originalGeometry = State(initialValue: geometry)
        _originalAngleUnit = State(initialValue: workspace.settings.angleMode)
    }

    private var hosts: [GeometryNode] {
        geometry.nodes.filter { node in
            guard let value = values[node.id] else { return false }
            return (try? NativeGeometryEditing.gliderConstruction(hostID: node.id, value: value)) != nil
        }
    }
    private var fields: [NativeGeometryParameter] {
        if kind == .conic { return NativeGeometryEditing.parameters(for: conicKind.construction) }
        guard let value = values[hostID],
              let construction = try? NativeGeometryEditing.gliderConstruction(hostID: hostID, value: value) else { return [] }
        return NativeGeometryEditing.parameters(for: construction, values: values)
    }
    private var stale: Bool { source != originalSource || workspace.settings.angleMode != originalAngleUnit }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(kind == .conic ? "创建圆锥曲线" : "创建滑动点").font(.title2)
            if stale {
                VStack(alignment: .leading, spacing: 6) {
                    Text("文档或角度单位已改变，当前输入已保留。请检查最新对象和参数后再创建。")
                    Button("基于当前文档") {
                        originalSource = source; originalGeometry = geometry
                        originalAngleUnit = workspace.settings.angleMode; error = nil
                    }
                }.font(.callout).foregroundStyle(.orange)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if kind == .conic {
                        Picker("曲线类型", selection: $conicKind) {
                            ForEach(NativeConicKind.allCases) { Text($0.title).tag($0) }
                        }
                        if conicKind == .quadratic { Text("Ax² + Bxy + Cy² + Dx + Ey + F = 0").font(.callout) }
                    } else {
                        Picker("依附对象", selection: $hostID) {
                            Text("请选择对象").tag("")
                            if !hostID.isEmpty, !hosts.contains(where: { $0.id == hostID }) {
                                Text("原依附对象已不可用").tag(hostID)
                            }
                            ForEach(hosts) { node in
                                Text(node.label.isEmpty ? String(node.id.prefix(8)) : node.label).tag(node.id)
                            }
                        }
                        if hosts.isEmpty {
                            Text("先创建直线、线段、圆或圆锥曲线，再添加其滑动点。")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    Text("数值在创建时计算一次。开启“联动”后，表达式会随文档变量更新；联动的滑动点通过参数控制位置。")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(fields) { field in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(field.inputTitle(degrees: workspace.settings.angleMode == "degrees")).frame(width: 155, alignment: .leading)
                                TextField("数值或表达式", text: text(field))
                                    .textFieldStyle(.roundedBorder)
                                    .accessibilityIdentifier("geometry.create.parameter." + field.id)
                                Toggle("联动", isOn: linked(field)).toggleStyle(.checkbox)
                                    .accessibilityLabel(field.title + "随表达式联动")
                            }
                            if !field.detail.isEmpty { Text(field.detail).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    Divider()
                    TextField("显示标签", text: $label).textFieldStyle(.roundedBorder)
                    TextField("表达式中的名称（可选）", text: $symbol).textFieldStyle(.roundedBorder)
                        .help("例如 C 或 P；其他表达式可引用该对象的属性。")
                }.padding(.trailing, 8)
            }
            if let error { Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("创建", action: create).keyboardShortcut(.defaultAction)
                    .disabled(stale || fields.isEmpty)
                    .accessibilityIdentifier("geometry.create.submit")
            }
        }
        .padding(20).frame(minWidth: 570, idealWidth: 620, minHeight: 480, idealHeight: 610)
        .onChange(of: conicKind) { _, _ in resetInputs() }
        .onChange(of: hostID) { _, _ in resetInputs() }
    }

    private func text(_ field: NativeGeometryParameter) -> Binding<String> {
        Binding(get: { inputs[field.id]?.text ?? "" }, set: { value in
            var input = inputs[field.id] ?? NativeGeometryInput(text: "")
            input.text = value; inputs[field.id] = input
        })
    }
    private func linked(_ field: NativeGeometryParameter) -> Binding<Bool> {
        Binding(get: { inputs[field.id]?.linked ?? false }, set: { value in
            var input = inputs[field.id] ?? NativeGeometryInput(text: "")
            input.linked = value; inputs[field.id] = input
        })
    }
    private func resetInputs() {
        inputs = NativeGeometryEditing.inputs(for: fields, degrees: workspace.settings.angleMode == "degrees")
        error = nil
    }
    private func create() {
        do {
            try NativeGeometryDraft(text: "", originalSource: originalSource, angleUnit: originalAngleUnit)
                .check(currentSource: source, currentAngleUnit: workspace.settings.angleMode)
            let node: GeometryNode
            if kind == .conic {
                node = try NativeGeometryEditing.conicNode(kind: conicKind, inputs: inputs, label: label, symbol: symbol, workspace: workspace)
            } else {
                guard let value = values[hostID] else { throw GeometryError.missingObject(hostID) }
                node = try NativeGeometryEditing.gliderNode(hostID: hostID, value: value, inputs: inputs, label: label, symbol: symbol, workspace: workspace)
            }
            try submit(node, originalSource, originalGeometry)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
#endif
