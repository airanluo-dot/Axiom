#if os(macOS)
import SwiftUI
import AppKit
import AxiomDocument
import AxiomAutomation
import AxiomMath

struct WorkspaceBlockCard: View {
    @Binding var block: MathBlock
    var workspace: WorkspaceDocument
    var result: BlockEvaluation?
    var showGraph: (String) -> Void
    var runAction: (String) -> Void
    var timerRunning: Bool
    var toggleTimer: () -> Void
    var chooseImage: () -> Void
    var showTools: () -> Void
    var duplicate: () -> Void
    var remove: () -> Void
    @State private var explanation: String?
    @State private var explaining = false
    @State private var explanationTask: Task<Void, Never>?
    @AppStorage("localAIEnabled") private var localAIEnabled = false
    @AppStorage("localAIEndpoint") private var localAIEndpoint = "http://127.0.0.1:1234/v1"
    @AppStorage("localAIModel") private var localAIModel = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: block.kind.symbol).foregroundStyle(Color(axiomHex: block.style.color))
                TextField(block.kind.displayName, text: $block.title).font(.headline).textFieldStyle(.plain)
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
                } else if !result.text.isEmpty {
                    HStack(alignment: .top) {
                        Text("=").foregroundStyle(.secondary)
                        Text(result.text).font(.system(.title3, design: .serif)).textSelection(.enabled)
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
            if workspace.mode == .learning, block.kind == .expression, localAIEnabled, let result, result.error == nil {
                HStack {
                    Button("解释计算结果", systemImage: "text.bubble") { explain(([result.text] + result.notes).joined(separator: "\n")) }.disabled(explaining)
                    if explaining {
                        ProgressView().controlSize(.small)
                        Button("取消解释") { cancelExplanation() }
                    }
                }.controlSize(.small)
                if let explanation {
                    Text("本机 AI 解释").font(.caption).foregroundStyle(.secondary)
                    Text(explanation).font(.callout).textSelection(.enabled)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: .separatorColor).opacity(0.45)))
        .onChange(of: block.source) { _, _ in cancelExplanation(); explanation = nil }
        .onChange(of: result?.text) { _, _ in cancelExplanation(); explanation = nil }
        .onChange(of: result?.notes) { _, _ in cancelExplanation(); explanation = nil }
        .onChange(of: localAIEnabled) { _, enabled in if !enabled { cancelExplanation() } }
        .onDisappear { cancelExplanation() }
    }

    @ViewBuilder private var content: some View {
        switch block.kind {
        case .expression:
            FormulaEditor(source: $block.source)
        case .plot2D, .plot3D:
            FormulaEditor(source: $block.source)
            HStack {
                if block.kind == .plot3D {
                    Picker("图形类型", selection: Binding(get: { block.plotKind ?? "surface" }, set: { block.plotKind = $0 })) {
                        Text("曲面／隐式曲面").tag("surface")
                        Text("空间参数曲线").tag("curve")
                    }.frame(maxWidth: 280)
                }
                Button("查看图像", systemImage: block.kind.symbol) { showGraph(block.kind == .plot2D ? "2d" : "3d") }
                Spacer()
            }
            Text(block.kind == .plot2D ? "支持 y=、隐式关系、极坐标 r=、参数坐标 (x(t),y(t)) 和不等式。" : block.plotKind == "curve" ? "输入 (x(t),y(t),z(t))；t 使用文档 x 轴的参数范围。" : "支持 z=f(x,y)、空间隐式关系、(x(u,v),y(u,v),z(u,v)) 及不等式。")
                .font(.caption).foregroundStyle(.secondary)
        case .geometry:
            GeometryEditor(source: $block.source, settings: workspace.settings)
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
            SliderBlockEditor(configuration: Binding(get: { block.slider ?? SliderConfiguration() }, set: { block.slider = $0 }))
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

    private func explain(_ result: String) {
        cancelExplanation()
        explaining = true
        let requestedExpression = block.source
        explanationTask = Task {
            do {
                let text = try await LocalExplanationService(endpoint: localAIEndpoint, model: localAIModel)
                    .explain(expression: requestedExpression, verifiedResult: result, language: "简体中文，并在重要术语后附英文")
                if !Task.isCancelled, block.source == requestedExpression { explanation = text }
            } catch { if !Task.isCancelled, block.source == requestedExpression { explanation = error.localizedDescription } }
            if !Task.isCancelled { explaining = false }
        }
    }

    private func cancelExplanation() {
        explanationTask?.cancel()
        explanationTask = nil
        explaining = false
    }
}

private struct SourceErrorFragment: View {
    var source: String
    var range: SourceSpan
    var body: some View {
        if let fragment {
            VStack(alignment: .leading, spacing: 4) {
                Text("原始输入中的错误位置").font(.caption).foregroundStyle(.secondary)
                (Text(fragment.0) + Text(fragment.1).foregroundColor(.red).underline() + Text(fragment.2))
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

private struct SliderBlockEditor: View {
    @Binding var configuration: SliderConfiguration
    @Environment(\.undoManager) private var undoManager
    @State private var animating = false
    @State private var startValue: Double?
    @State private var notice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("变量", text: $configuration.variable).frame(width: 80).font(.system(.title3, design: .serif))
                Text("=")
                TextField("值", value: $configuration.value, format: .number).frame(width: 120)
                Spacer()
                Button(animating ? "暂停" : "播放", systemImage: animating ? "pause.fill" : "play.fill") {
                    if animating { stopAnimation() } else { startValue = configuration.value; animating = true }
                }.disabled(!valid)
            }
            if valid {
                Slider(value: $configuration.value, in: configuration.minimum...configuration.maximum, step: configuration.step)
                    .accessibilityLabel("变量 \(configuration.variable)")
            }
            HStack {
                TextField("最小", value: $configuration.minimum, format: .number)
                TextField("最大", value: $configuration.maximum, format: .number)
                TextField("步长", value: $configuration.step, format: .number)
                TextField("周期（秒）", value: $configuration.period, format: .number)
            }
            .textFieldStyle(.roundedBorder)
            if !valid { Text("范围必须递增，步长与周期必须为正数。当前值需在范围内。 ").font(.caption).foregroundStyle(.red) }
            if let notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
        }
        .task(id: animating) {
            guard animating, valid else { return }
            let start = Date(), initial = configuration.value
            while !Task.isCancelled && animating && valid {
                let span = configuration.maximum - configuration.minimum
                let phase = ((initial - configuration.minimum) / span + Date().timeIntervalSince(start) / configuration.period).truncatingRemainder(dividingBy: 1)
                let value = configuration.minimum + phase * span
                let snapped = min(configuration.maximum, max(configuration.minimum,
                    configuration.minimum + ((value - configuration.minimum) / configuration.step).rounded() * configuration.step))
                undoManager?.disableUndoRegistration()
                configuration.value = snapped
                undoManager?.enableUndoRegistration()
                do { try await Task.sleep(for: .milliseconds(40)) } catch { break }
            }
        }
        .onDisappear { stopAnimation() }
    }

    private var valid: Bool {
        [configuration.minimum, configuration.maximum, configuration.value, configuration.step, configuration.period].allSatisfy(\.isFinite)
        && configuration.minimum < configuration.maximum && configuration.step > 0 && configuration.period > 0
        && (configuration.minimum...configuration.maximum).contains(configuration.value)
    }

    private func stopAnimation() {
        guard animating else { return }
        animating = false
        if let initial = startValue {
            let final = configuration.value
            undoManager?.disableUndoRegistration()
            configuration.value = initial
            undoManager?.enableUndoRegistration()
            configuration.value = final
            startValue = nil
        }
    }
}
#endif
