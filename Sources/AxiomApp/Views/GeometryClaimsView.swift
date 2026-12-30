#if os(macOS)
import SwiftUI
import AppKit
import AxiomGeometry
import AxiomDocument
import AxiomAutomation

private struct GeometryClaimEvaluationIdentity: Equatable {
    let geometry: GeometryDocument
    let workspace: WorkspaceDocument
}

struct GeometryClaimsPanel: View {
    var document: GeometryDocument
    var values: [String: GeometryValue]
    var selection: [String]
    var replace: (GeometryDocument, GeometryDocument) -> Bool
    var workspace: WorkspaceDocument = .init()
    var blockID: UUID? = nil
    @State private var composerVisible = false
    @State private var reports: [GeometryClaimReport] = []
    @State private var evaluatedDocument: GeometryDocument?
    @State private var evaluationError: String?
    @State private var toleranceText = "1e-9"
    @State private var toleranceError: String?
    @State private var expanded = true
    @AppStorage("showBilingualTerms") private var bilingual = true

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Text("数值检验只描述当前配置。构造推导仅在所列依赖始终有定义、满足非退化条件时成立；这里不将数值接近当作全称证明。")
                    .font(.caption).foregroundStyle(.secondary)
                if !(document.claims ?? []).isEmpty {
                    HStack(alignment: .firstTextBaseline) {
                        Text("归一化容差").font(.caption)
                        TextField("容差", text: $toleranceText).textFieldStyle(.roundedBorder)
                            .font(.system(.caption, design: .monospaced)).frame(width: 120)
                            .onSubmit(applyTolerance)
                        Button("应用容差", action: applyTolerance).controlSize(.small)
                        Spacer()
                        if evaluatedDocument != document { ProgressView().controlSize(.small); Text("正在更新检验").font(.caption).foregroundStyle(.secondary) }
                    }
                    if let toleranceError { Text(toleranceError).font(.caption).foregroundStyle(.red) }
                    if let evaluationError, evaluatedDocument == document {
                        Text(evaluationError).font(.caption).foregroundStyle(.red).textSelection(.enabled)
                    }
                    DisclosureGroup("命题与检验结果（\(document.claims?.count ?? 0)）", isExpanded: $expanded) {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(document.claims ?? []) { claim in
                                VStack(alignment: .leading, spacing: 7) {
                                    HStack(alignment: .top) {
                                        Text(claim.label.isEmpty ? GeometryClaimPresentation.title(claim.relation, in: document) : claim.label)
                                            .font(.headline).textSelection(.enabled)
                                        Spacer()
                                        Button(role: .destructive) { remove(claim.id) } label: { Label("删除命题", systemImage: "trash") }
                                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                                    }
                                    if !claim.label.isEmpty {
                                        Text(GeometryClaimPresentation.title(claim.relation, in: document)).font(.caption).foregroundStyle(.secondary)
                                    }
                                    if evaluatedDocument == document, let report = reports.first(where: { $0.id == claim.id }) {
                                        GeometryClaimReportView(report: report, document: document, bilingual: bilingual)
                                    } else { Text("文档已改变，等待共享内核重新检验。").font(.caption).foregroundStyle(.secondary) }
                                }
                                Divider()
                            }
                        }.padding(.top, 8)
                    }
                } else {
                    Text("选择画布或对象列表中的对象后，添加要持续检查的关系。拖动自由点时命题会自动重新检验。")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }.padding(5)
        } label: {
            HStack {
                Label("几何证明辅助", systemImage: "checkmark.seal")
                Spacer()
                Button("添加命题", systemImage: "plus") { composerVisible = true }.controlSize(.small)
            }
        }
        .onAppear { toleranceText = String(document.claimTolerance ?? 1e-9) }
        .onChange(of: document.claimTolerance) { _, value in toleranceText = String(value ?? 1e-9); toleranceError = nil }
        .task(id: GeometryClaimEvaluationIdentity(geometry: document, workspace: workspace)) { await evaluate() }
        .sheet(isPresented: $composerVisible) {
            GeometryClaimComposer(document: document, values: values, selection: selection) { claim in
                var changed = document
                var claims = changed.claims ?? []
                claims.append(claim); changed.claims = claims
                let applied = replace(changed, document)
                if applied { expanded = true }
                return applied
            }
        }
    }

    private func remove(_ id: String) {
        var changed = document
        changed.claims?.removeAll { $0.id == id }
        if changed.claims?.isEmpty == true { changed.claims = nil }
        _ = replace(changed, document)
    }
    private func applyTolerance() {
        guard let value = Double(toleranceText.trimmingCharacters(in: .whitespacesAndNewlines)), value.isFinite, value > 0 else {
            toleranceError = "容差尚未应用：请输入有限正数。"; return
        }
        var changed = document
        changed.claimTolerance = value
        if replace(changed, document) { toleranceError = nil }
        else { toleranceError = "文档已改变；请检查当前对象后重新应用容差。" }
    }
    private func evaluate() async {
        let snapshot = document, claims = document.claims ?? [], workspaceSnapshot = workspace, id = blockID
        guard !claims.isEmpty else { reports = []; evaluatedDocument = snapshot; evaluationError = nil; return }
        do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
        let worker = Task.detached(priority: .userInitiated) {
            Result { try WorkspaceGeometryEvaluator.claims(claims, in: snapshot, workspace: workspaceSnapshot, blockID: id, tolerance: snapshot.claimTolerance ?? 1e-9) }
        }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled else { return }
        evaluatedDocument = snapshot
        switch result {
        case .success(let values): reports = values; evaluationError = nil
        case .failure(let error): reports = []; evaluationError = error.localizedDescription
        }
    }
}

private struct GeometryClaimReportView: View {
    var report: GeometryClaimReport
    var document: GeometryDocument
    var bilingual: Bool
    @State private var copyError: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(statusTitle, systemImage: statusSymbol).foregroundStyle(statusColor)
            if let residual = report.residual {
                HStack {
                    Text("残差：\(AxiomFormatting.number(residual, digits: 12))")
                    Text("容差：\(AxiomFormatting.number(report.tolerance, digits: 8))")
                }.font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            }
            if report.status == .counterexample {
                Text("当前数值配置超出容差。下方保留本次检验的坐标；这不是精确算术的反证。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if report.status == .numericalMismatch {
                Text("构造规则与浮点求值在此容差下不一致。请检查坐标尺度与数值实现，不能据此否定构造恒等式。")
                    .font(.caption).foregroundStyle(.red)
            }
            if let certificate = report.certificate {
                DisclosureGroup("构造推导（\(certificate.steps.count) 条规则）") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(certificate.steps.enumerated()), id: \.offset) { index, step in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(index + 1). " + step.statement).font(.system(.callout, design: .serif)).textSelection(.enabled)
                                Text(step.explanationChinese).font(.caption)
                                if bilingual { Text(step.explanationEnglish).font(.caption).foregroundStyle(.secondary) }
                                Text("规则：" + step.rule).font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
                            }
                        }
                        Text("成立条件：依赖对象始终有定义且非退化；改变依赖后须重新生成证书。约束求解的近似结果不会作为公理。")
                            .font(.caption).foregroundStyle(.secondary)
                        Text("推导针对理想欧氏构造，不保证浮点坐标精确，也不保证任意自由输入下构造都存在。")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("复制完整构造证书 JSON") { copy(certificate) }.controlSize(.small)
                    }.padding(.top, 6)
                }
            }
            DisclosureGroup("坐标、残差定义与说明") {
                VStack(alignment: .leading, spacing: 5) {
                    Text(report.metric).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    if let raw = report.rawResidual { LabeledContent("未归一化残差", value: AxiomFormatting.number(raw, digits: 12)).font(.caption) }
                    if let scale = report.normalizationScale { LabeledContent("归一化尺度", value: AxiomFormatting.number(scale, digits: 12)).font(.caption) }
                    ForEach(report.witness.keys.sorted(), id: \.self) { id in
                        if case .point(let point)? = report.witness[id] {
                            LabeledContent(GeometryClaimPresentation.name(id, in: document),
                                           value: "(\(AxiomFormatting.number(point.x, digits: 15)), \(AxiomFormatting.number(point.y, digits: 15)))")
                                .font(.caption).textSelection(.enabled)
                        }
                    }
                    ForEach(Array(report.notes.enumerated()), id: \.offset) { _, note in
                        Text(note).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }.padding(.top, 6)
            }
            Button("复制检验报告 JSON") { copy(report) }.controlSize(.small)
            if let copyError { Text(copyError).font(.caption).foregroundStyle(.red) }
        }
    }
    private var statusTitle: String {
        switch report.status {
        case .constructionIdentity: return "构造恒等式（条件性推导）"
        case .numericallyConsistent: return "当前数值一致，尚无结构推导"
        case .counterexample: return "当前配置不满足命题"
        case .degenerate: return "当前配置退化"
        case .undefined: return "当前无法检验"
        case .numericalMismatch: return "构造与数值不一致"
        }
    }
    private var statusColor: Color {
        switch report.status {
        case .constructionIdentity: return .green
        case .numericallyConsistent: return .blue
        case .counterexample, .numericalMismatch: return .red
        case .degenerate: return .orange
        case .undefined: return .secondary
        }
    }
    private var statusSymbol: String {
        switch report.status {
        case .constructionIdentity: return "checkmark.seal"
        case .numericallyConsistent: return "equal.circle"
        case .counterexample: return "xmark.circle"
        case .degenerate, .undefined, .numericalMismatch: return "exclamationmark.triangle"
        }
    }
    private func copy<T: Encodable>(_ value: T) {
        do {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let text = String(decoding: try encoder.encode(value), as: UTF8.self)
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(text, forType: .string) else { copyError = "无法写入剪贴板。"; return }
            copyError = nil
        } catch { copyError = error.localizedDescription }
    }
}

private struct GeometryClaimComposer: View {
    @Environment(\.dismiss) private var dismiss
    var document: GeometryDocument
    var values: [String: GeometryValue]
    var selection: [String]
    var append: (GeometryClaim) -> Bool
    @State private var kind = GeometryClaimKind.collinear
    @State private var slots = Array(repeating: "", count: 4)
    @State private var selectedPoints: Set<String> = []
    @State private var label = ""
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("添加几何命题").font(.title2)
            TextField("名称（可选）", text: $label).textFieldStyle(.roundedBorder)
            Picker("关系", selection: $kind) {
                ForEach(GeometryClaimKind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if kind == .concyclic {
                Text("选择 3 到 64 个点").font(.caption).foregroundStyle(.secondary)
                ScrollView {
                    LazyVStack(alignment: .leading) {
                        ForEach(eligible(.point)) { node in
                            Toggle(GeometryClaimPresentation.name(node.id, in: document), isOn: Binding(get: { selectedPoints.contains(node.id) }, set: { selected in
                                if selected { selectedPoints.insert(node.id) } else { selectedPoints.remove(node.id) }
                            }))
                        }
                    }
                }.frame(minHeight: 130, maxHeight: 240)
            } else {
                ForEach(Array(kind.slots.enumerated()), id: \.offset) { index, slot in
                    Picker(slot.0, selection: $slots[index]) {
                        Text("选择对象").tag("")
                        ForEach(eligible(slot.1)) { node in Text(GeometryClaimPresentation.name(node.id, in: document)).tag(node.id) }
                    }
                }
            }
            Text(kind == .parallelDirections ? "这里检验无向的平行方向，也包含重合直线和反向平行。" : "命题会保存在几何文档中，并随自由点或构造的变化重新检验。")
                .font(.caption).foregroundStyle(.secondary)
            if let message { Text(message).font(.caption).foregroundStyle(.red) }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("添加并检验") {
                    guard let relation else { return }
                    if append(GeometryClaim(label: label, relation: relation)) { dismiss() }
                    else { message = "文档已改变或当前构造无效。请检查对象后再添加命题。" }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(relation == nil)
            }
        }.padding(24).frame(width: 560)
            .onAppear(perform: prefill)
            .onChange(of: kind) { _, _ in prefill() }
    }
    private func eligible(_ category: GeometryClaimObjectKind) -> [GeometryNode] {
        document.nodes.filter { node in values[node.id].map { category.accepts($0) } ?? false }
    }
    private func prefill() {
        slots = Array(repeating: "", count: 4)
        var used: Set<String> = []
        for (index, slot) in kind.slots.enumerated() {
            if let id = selection.first(where: { !used.contains($0) && values[$0].map { slot.1.accepts($0) } == true }) {
                slots[index] = id; used.insert(id)
            }
        }
        selectedPoints = Set(selection.filter { values[$0].map { GeometryClaimObjectKind.point.accepts($0) } ?? false })
    }
    private var relation: GeometryClaimRelation? {
        if kind == .concyclic {
            let current = document.nodes.filter { selectedPoints.contains($0.id) && values[$0.id].map { GeometryClaimObjectKind.point.accepts($0) } == true }.map(\.id)
            return (3...64).contains(current.count) ? .concyclic(points: current) : nil
        }
        for (index, slot) in kind.slots.enumerated() {
            guard !slots[index].isEmpty, values[slots[index]].map({ slot.1.accepts($0) }) == true else { return nil }
        }
        switch kind {
        case .collinear: return .collinear(first: slots[0], second: slots[1], third: slots[2])
        case .parallelDirections: return .parallelDirections(first: slots[0], second: slots[1])
        case .perpendicular: return .perpendicular(first: slots[0], second: slots[1])
        case .equalLength: return .equalLength(firstStart: slots[0], firstEnd: slots[1], secondStart: slots[2], secondEnd: slots[3])
        case .pointOnLine: return .pointOnLine(point: slots[0], line: slots[1])
        case .pointOnCircle: return .pointOnCircle(point: slots[0], circle: slots[1])
        case .midpoint: return .midpoint(point: slots[0], first: slots[1], second: slots[2])
        case .concyclic: return nil
        }
    }
}

private enum GeometryClaimKind: String, CaseIterable {
    case collinear, parallelDirections, perpendicular, equalLength, pointOnLine, pointOnCircle, midpoint, concyclic
    var title: String {
        switch self {
        case .collinear: "三点共线"
        case .parallelDirections: "方向平行"
        case .perpendicular: "方向垂直"
        case .equalLength: "两线段等长"
        case .pointOnLine: "点在直线上"
        case .pointOnCircle: "点在圆上"
        case .midpoint: "中点"
        case .concyclic: "点集共圆"
        }
    }
    var slots: [(String, GeometryClaimObjectKind)] {
        switch self {
        case .collinear: return [("点 A", .point), ("点 B", .point), ("点 C", .point)]
        case .parallelDirections, .perpendicular: return [("第一个方向对象", .direction), ("第二个方向对象", .direction)]
        case .equalLength: return [("第一条线段起点", .point), ("第一条线段终点", .point), ("第二条线段起点", .point), ("第二条线段终点", .point)]
        case .pointOnLine: return [("点", .point), ("直线", .line)]
        case .pointOnCircle: return [("点", .point), ("圆", .circle)]
        case .midpoint: return [("待检验的中点 M", .point), ("端点 A", .point), ("端点 B", .point)]
        case .concyclic: return []
        }
    }
}
private enum GeometryClaimObjectKind {
    case point, line, circle, direction
    func accepts(_ value: GeometryValue) -> Bool {
        switch (self, value) {
        case (.point, .point), (.line, .line), (.circle, .circle), (.direction, .line), (.direction, .segment), (.direction, .ray): return true
        default: return false
        }
    }
}

private enum GeometryClaimPresentation {
    static func name(_ id: String, in document: GeometryDocument) -> String {
        guard let node = document.nodes.first(where: { $0.id == id }), !node.label.isEmpty else { return id }
        return node.label + " [" + id + "]"
    }
    static func title(_ relation: GeometryClaimRelation, in document: GeometryDocument) -> String {
        func n(_ id: String) -> String { document.nodes.first(where: { $0.id == id }).map { $0.label.isEmpty ? $0.id : $0.label } ?? id }
        switch relation {
        case .collinear(let a, let b, let c): return "\(n(a))、\(n(b))、\(n(c)) 共线"
        case .parallelDirections(let a, let b): return "\(n(a)) ∥ \(n(b))（方向）"
        case .perpendicular(let a, let b): return "\(n(a)) ⟂ \(n(b))"
        case .equalLength(let a, let b, let c, let d): return "|\(n(a))\(n(b))| = |\(n(c))\(n(d))|"
        case .pointOnLine(let p, let l): return "\(n(p)) 在直线 \(n(l)) 上"
        case .pointOnCircle(let p, let c): return "\(n(p)) 在圆 \(n(c)) 上"
        case .midpoint(let m, let a, let b): return "\(n(m)) 是 \(n(a)) 与 \(n(b)) 的中点"
        case .concyclic(let points): return points.map(n).joined(separator: "、") + " 共圆"
        }
    }
}
#endif
