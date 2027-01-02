#if os(macOS)
import SwiftUI
import AppKit
import AxiomDocument
import AxiomAutomation
import AxiomMath

/// The document surface follows the system appearance. These preferences
/// change the panel, leaving user-selected graph and fill opacity intact.
struct WorkspaceCardBackground: View {
    let reduceTransparency: Bool
    let increasedContrast: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        let border = increasedContrast ? Color.primary :
            Color(nsColor: .separatorColor).opacity(reduceTransparency ? 1 : 0.45)
        shape.fill(Color(nsColor: .textBackgroundColor).opacity(reduceTransparency ? 1 : 0.65))
            .overlay(shape.stroke(border, lineWidth: increasedContrast ? 1.5 : 1))
    }
}

struct WorkspaceBlockCard: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Binding var block: MathBlock
    var workspace: WorkspaceDocument
    var result: BlockEvaluation?
    var showGraph: (String) -> Void
    var convertToPlot: () -> Void
    var runAction: (String) -> Void
    var timerRunning: Bool
    var toggleTimer: () -> Void
    var sliderRunning: Bool
    var toggleSliderAnimation: () -> Void
    var chooseImage: () -> Void
    var showTools: () -> Void
    var duplicate: () -> Void
    var remove: () -> Void
    var toneCount: Int = 0
    var toneMuted: Bool = true
    var toneGloballyMuted: Bool = true
    var toggleTone: () -> Void = {}
    var compactLayout: Bool = false
    private enum ExplanationOutcome {
        case suggestion(String)
        case failure(String)
    }

    @State private var explanation: ExplanationOutcome?
    @State private var explaining = false
    @State private var explanationTask: Task<Void, Never>?
    @AppStorage("localAIEnabled") private var localAIEnabled = false
    @AppStorage("localAIEndpoint") private var localAIEndpoint = "http://127.0.0.1:1234/v1"
    @AppStorage("localAIModel") private var localAIModel = ""

    private var explanationRequest: LocalExplanationRequest? {
        LocalExplanationRequest(enabled: localAIEnabled, document: workspace, block: block, result: result,
                                endpoint: localAIEndpoint, model: localAIModel)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compactLayout ? 6 : 12) {
            HStack {
                Image(systemName: block.kind.symbol).foregroundStyle(Color(axiomHex: block.style.color))
                // Some keyboards commit canonically equivalent CJK forms
                // that lack glyphs in the sidebar font. Only edited titles
                // are normalized. The formula retains its original spelling.
                TextField(block.kind.displayName, text: Binding(
                    get: { block.title },
                    set: { block.title = $0.precomposedStringWithCanonicalMapping }
                )).font(.headline).textFieldStyle(.plain)
                    .accessibilityIdentifier("workspace.block.title")
                Spacer()
                if block.kind != .note && block.kind != .image {
                    Toggle("启用", isOn: $block.enabled).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                        .accessibilityLabel("启用\(block.kind.displayName)")
                }
                Menu {
                    Button("复制内容块", systemImage: "plus.square.on.square", action: duplicate)
                    Button("删除内容块", systemImage: "trash", role: .destructive, action: remove)
                } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize()
            }
            content
            if let result {
                if let error = result.error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.red).font(.callout).textSelection(.enabled)
                    if let range = result.sourceRange { SourceErrorFragment(source: block.source, range: range) }
                } else if let fit = result.value?.regressionValue {
                    NativeRegressionResultView(fit: fit, precision: workspace.effectivePrecision)
                } else if !result.text.isEmpty {
                    HStack(alignment: .top) {
                        Text("=").foregroundStyle(.secondary)
                        Text(result.text).font(.system(.title3, design: .serif)).textSelection(.enabled)
                            .accessibilityIdentifier("workspace.block.result")
                        Spacer()
                        if workspace.mode == .learning {
                            Button("数学工具", systemImage: "function", action: showTools)
                                .labelStyle(.iconOnly).help("求导、积分、求解和统计")
                        }
                    }
                }
                ForEach(Array(result.notes.enumerated()), id: \.offset) { _, note in
                    Text(note).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            if toneCount > 0 {
                HStack {
                    Button(toneMuted ? "播放此项" : "静音此项",
                           systemImage: toneMuted ? "speaker.wave.2" : "speaker.slash", action: toggleTone)
                        .disabled(!block.enabled)
                        .accessibilityIdentifier("workspace.tone.item")
                    Text(toneCount == 1 ? "正弦音" : "\(toneCount) 个正弦音")
                        .font(.caption).foregroundStyle(.secondary)
                    if toneGloballyMuted {
                        Text("文档静音").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .help("频率和增益来自当前已计算的结果；播放不会再次执行公式。多个音使用共同余量归一化。")
            }
            if let request = explanationRequest {
                HStack {
                    Button("解释计算结果", systemImage: "text.bubble") { explain(request) }
                        .disabled(explaining)
                        .help("仅将此表达式及已计算的结果发给设置中指定的本机服务。")
                        .accessibilityIdentifier("workspace.explain-local")
                    if explaining {
                        ProgressView().controlSize(.small)
                        Button("取消解释") { cancelExplanation() }
                    }
                }.controlSize(.small)
                if let explanation {
                    switch explanation {
                    case .suggestion(let text):
                        Text("本机 AI 解释 · 内容未经验证，以计算结果为准")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(verbatim: text).font(.callout).textSelection(.enabled)
                    case .failure(let text):
                        Label("本机解释不可用", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(verbatim: text).font(.callout).textSelection(.enabled)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, compactLayout ? 8 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            WorkspaceCardBackground(reduceTransparency: reduceTransparency, increasedContrast: contrast == .increased)
        }
        .onChange(of: explanationRequest) { _, _ in cancelExplanation() }
        .onDisappear { cancelExplanation() }
    }

    @ViewBuilder private var content: some View {
        switch block.kind {
        case .expression:
            FormulaEditor(source: $block.source, usesDocumentUndo: true, knownFunctions: WorkspaceEvaluator.functionNames(in: workspace),
                          customFunctions: WorkspaceEvaluator.customFunctionNames(in: workspace))
            if NativePlotWorkflow.converted(block) != nil {
                Button("转为二维图形", systemImage: "chart.xyaxis.line", action: convertToPlot)
                    .help("保留原式和样式，在同一坐标系中绘图并分析交点。可以撤销。")
                    .accessibilityHint("将此内容块改为二维图形，并在检查器中分析其他已启用函数的交点。")
            }
        case .plot2D, .plot3D:
            FormulaEditor(source: $block.source, usesDocumentUndo: true, knownFunctions: WorkspaceEvaluator.functionNames(in: workspace),
                          customFunctions: WorkspaceEvaluator.customFunctionNames(in: workspace))
            HStack {
                Picker("图形类型", selection: Binding(get: { block.plotKind ?? (block.kind == .plot3D ? "surface" : "automatic") },
                                                    set: { block.plotKind = $0 == "automatic" ? nil : $0 })) {
                    if block.kind == .plot3D {
                        Text("曲面／隐式曲面").tag("surface")
                        Text("空间参数曲线").tag("curve")
                    } else { Text("自动识别表达式").tag("automatic") }
                    Text("几何图元").tag("primitive")
                }.frame(maxWidth: 280)
                Button("查看图像", systemImage: block.kind.symbol) { showGraph(block.kind == .plot2D ? "2d" : "3d") }
                Spacer()
            }
            Text(block.plotKind == "primitive"
                 ? "输入 segment(A,B)、triangle(A,B,C)、vector(A,B) 或 sphere(C,r)，也可与点组成列表。坐标维数须与图像一致；二维图支持线段、三角形和向量。图元保持各自边界，不连接不同列表项。"
                 : block.kind == .plot2D ? "支持 y=、隐式关系、极坐标 r=、参数坐标 (x(t),y(t))、不等式、点及数字列表。polyline(点列表) 可连接已有采样点；静态几何图元会自动识别。"
                 : block.plotKind == "curve" ? "输入 (x(t),y(t),z(t))、三维点或点列表；polyline(点列表) 可按顺序连接。参数 t 使用文档 x 轴的范围；静态几何图元会自动识别。"
                 : "支持 z=f(x,y)、空间隐式关系、(x(u,v),y(u,v),z(u,v))、不等式与列表曲面；静态几何图元会自动识别。")
                .font(.caption).foregroundStyle(.secondary)
        case .geometry:
            GeometryEditor(source: $block.source, settings: workspace.settings, workspace: workspace, blockID: block.id)
        case .table:
            DataTableEditor(table: Binding(get: { block.table ?? TableData() }, set: { block.table = $0 }))
        case .note:
            MathNoteEditor(source: $block.source, workspace: workspace)
        case .image:
            if let asset = block.asset, let image = NSImage(data: asset.data) {
                Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 440)
                    .accessibilityLabel(block.source.isEmpty ? asset.name : block.source)
                TextField("图片说明与替代文字", text: $block.source, axis: .vertical)
                Button("替换图片…", action: chooseImage).controlSize(.small)
            } else {
                Button("选择图片…", systemImage: "photo", action: chooseImage)
            }
        case .slider:
            SliderBlockEditor(configuration: Binding(get: { block.slider ?? SliderConfiguration() }, set: { block.slider = $0 }),
                              workspace: workspace, blockID: block.id,
                              animating: sliderRunning, toggleAnimation: toggleSliderAnimation)
        case .action:
            TextField("a -> a+1; b -> 2*a", text: $block.source, axis: .vertical)
                .font(.system(.body, design: .monospaced)).textFieldStyle(.roundedBorder)
            HStack {
                Button("执行一次", systemImage: "play.fill") { runAction(block.source) }.disabled(!block.enabled || block.source.isEmpty)
                Toggle("定时执行", isOn: Binding(get: { block.timerInterval != nil }, set: { block.timerInterval = $0 ? 1 : nil }))
                    .toggleStyle(.checkbox)
                if block.timerInterval != nil {
                    TextField("间隔（秒）", value: Binding(get: { block.timerInterval ?? 1 }, set: { block.timerInterval = $0 }), format: .number)
                        .frame(width: 100).textFieldStyle(.roundedBorder).accessibilityLabel("动作间隔，秒")
                    Button(timerRunning ? "暂停定时器" : "启动定时器", systemImage: timerRunning ? "pause.fill" : "timer") { toggleTimer() }
                        .disabled(!timerRunning && (!block.enabled || block.source.isEmpty || !validTimerInterval))
                }
            }
            if block.timerInterval != nil && !validTimerInterval {
                Text("间隔须为 0.02 至 86400 秒。 ").font(.caption).foregroundStyle(.red)
            }
            Text("动作按执行前的同一状态更新。定时器每次运行形成一次撤销；编辑文档、关闭窗口或发生错误时停止，重新打开文档不会自动执行。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var validTimerInterval: Bool {
        guard let interval = block.timerInterval else { return false }
        return interval.isFinite && (0.02...86_400).contains(interval)
    }

    private func explain(_ request: LocalExplanationRequest) {
        cancelExplanation()
        guard explanationRequest == request else { return }
        explaining = true
        explanationTask = Task {
            let outcome: ExplanationOutcome
            do {
                outcome = .suggestion(try await LocalExplanationService.explain(request))
            } catch {
                outcome = .failure(error.localizedDescription)
            }
            guard !Task.isCancelled, explanationRequest == request else { return }
            explanation = outcome
            explaining = false
            explanationTask = nil
        }
    }

    private func cancelExplanation() {
        explanationTask?.cancel()
        explanationTask = nil
        explaining = false
        explanation = nil
    }
}

private struct SourceErrorFragment: View {
    var source: String
    var range: SourceSpan
    var body: some View {
        if let fragment {
            VStack(alignment: .leading, spacing: 4) {
                Text("原始输入中的错误位置").font(.caption).foregroundStyle(.secondary)
                Text("\(fragment.0)\(Text(fragment.1).foregroundColor(.red).underline())\(fragment.2)")
                    .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
            }
        }
    }
    private var fragment: (String, String, String)? {
        let bytes = Array(source.utf8)
        guard range.start >= 0, range.end >= range.start, range.end <= bytes.count else { return nil }
        let prefix = String(decoding: bytes[..<range.start], as: UTF8.self)
        let selected = String(decoding: bytes[range.start..<range.end], as: UTF8.self)
        let suffix = String(decoding: bytes[range.end...], as: UTF8.self)
        return ((prefix.count > 50 ? "…" : "") + String(prefix.suffix(50)), selected.isEmpty ? "▏" : selected,
                String(suffix.prefix(50)) + (suffix.count > 50 ? "…" : ""))
    }
}

#endif
