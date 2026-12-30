#if os(macOS)
import SwiftUI
import AxiomDocument
import AxiomAutomation

struct SliderBlockEditor: View {
    @Binding var configuration: SliderConfiguration
    var workspace: WorkspaceDocument
    var blockID: UUID
    var animating: Bool
    var toggleAnimation: () -> Void
    @State private var resolved: ResolvedSlider?
    @State private var validationError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("变量", text: $configuration.variable)
                    .frame(width: 80).font(.system(.title3, design: .serif))
                Text("=")
                TextField("值", value: $configuration.value, format: .number).frame(width: 120)
                Spacer()
                Button(animating ? "暂停" : "播放", systemImage: animating ? "pause.fill" : "play.fill", action: toggleAnimation)
                    .disabled(!animating && resolved == nil)
                    .help("暂停保留未取整位置与当前方向；编辑或撤销会结束本次运行。单次模式到达端点后，可移动滑块或改变方向再播放。")
            }
            if let resolved {
                Slider(value: Binding(get: { min(resolved.maximum, max(resolved.minimum, configuration.value)) },
                                      set: { configuration.value = $0 }),
                       in: resolved.minimum...resolved.maximum, step: resolved.step)
                    .accessibilityLabel("变量 \(configuration.variable)")
                    .accessibilityValue("\(configuration.value)，范围 \(resolved.minimum) 至 \(resolved.maximum)，步长 \(resolved.step)")
                Text("范围 \(resolved.minimum.formatted()) … \(resolved.maximum.formatted()) · 步长 \(resolved.step.formatted())")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    Text("最小值")
                    TextField("数值或公式", text: expression(\.minimumExpression, fallback: configuration.minimum))
                        .accessibilityLabel("滑块最小值公式")
                    Text("最大值")
                    TextField("数值或公式", text: expression(\.maximumExpression, fallback: configuration.maximum))
                        .accessibilityLabel("滑块最大值公式")
                }
                GridRow {
                    Text("步长")
                    TextField("数值或公式", text: expression(\.stepExpression, fallback: configuration.step))
                        .accessibilityLabel("滑块步长公式")
                    Text("单程秒数")
                    TextField("秒", value: $configuration.period, format: .number)
                        .accessibilityLabel("滑块走完一个范围所需秒数")
                }
            }
            .textFieldStyle(.roundedBorder)
            HStack {
                Picker("动画", selection: Binding(get: { configuration.resolvedMode }, set: { configuration.animationMode = $0 })) {
                    Text("循环").tag(SliderAnimationMode.loop)
                    Text("往返").tag(SliderAnimationMode.pingPong)
                    Text("单次").tag(SliderAnimationMode.once)
                }
                Picker("初始方向", selection: Binding(get: { configuration.resolvedDirection }, set: { configuration.animationDirection = $0 })) {
                    Text("正向").tag(SliderAnimationDirection.forward)
                    Text("反向").tag(SliderAnimationDirection.reverse)
                }
            }
            Text("边界与步长可引用文档变量和函数，沿用当前角度设置。往返一周为两个单程；动画使用实际经过的时间。")
                .font(.caption).foregroundStyle(.secondary)
            if let validationError {
                Label(validationError, systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(.red).textSelection(.enabled)
            }
        }
        .task(id: workspace.revision) { await resolve() }
    }

    private func expression(_ keyPath: WritableKeyPath<SliderConfiguration, String?>, fallback: Double) -> Binding<String> {
        Binding(get: { configuration[keyPath: keyPath] ?? String(fallback) },
                set: { configuration[keyPath: keyPath] = $0.isEmpty ? nil : $0 })
    }

    private func resolve() async {
        let snapshot = workspace, id = blockID
        let worker = Task.detached(priority: .userInitiated) {
            Result { try WorkspaceSliders.resolve(blockID: id, in: snapshot) }
        }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let value): resolved = value; validationError = nil
        case .failure(let error): resolved = nil; validationError = error.localizedDescription
        }
    }
}
#endif
