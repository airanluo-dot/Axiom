#if os(macOS)
import SwiftUI
import AxiomDocument
import AxiomAutomation
import AxiomMath

struct NativeODEResultView: View {
    let value: JSONValue
    let request: AutomationRequest
    let workspace: WorkspaceDocument
    var insertBlocks: (NativeODEInsertion) throws -> Void
    @State private var solution: NativeODESolution?
    @State private var error: String?
    @State private var plotMode = "none"
    @State private var timeState = -1
    @State private var horizontalState = 0
    @State private var verticalState = 1
    @State private var depthState = 2
    @State private var fitViewport = false
    @State private var isSaving = false
    @State private var saved = false
    @State private var savingTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let solution {
                summary(solution)
                preview(solution)
                saveOptions(solution)
            } else if error == nil {
                ProgressView("读取实际求解样本…").controlSize(.small)
            }
            if let error { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red).textSelection(.enabled) }
        }
        .task { await prepare() }
        .onDisappear { savingTask?.cancel(); savingTask = nil }
    }

    private func summary(_ solution: NativeODESolution) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(solution.statusLabel, systemImage: solution.adaptive?.success == false ? "exclamationmark.triangle" : "waveform.path")
                .font(.headline)
            LabeledContent("方法", value: solution.method)
            LabeledContent("实际最后坐标 \(solution.variable)", value: number(solution.finalTime))
            LabeledContent("请求终点", value: number(solution.requestedEndTime))
            LabeledContent("返回样本", value: "\(solution.samples.count) 个；\(solution.stateNames.count) 个状态分量")
            if let result = solution.adaptive {
                LabeledContent("接受／拒绝的试步", value: "\(result.acceptedSteps) / \(result.rejectedSteps)")
                LabeledContent("导数／事件求值次数", value: "\(result.functionEvaluations) / \(result.eventEvaluations)")
                Text(result.message).font(.callout).textSelection(.enabled)
                ForEach(Array(result.diagnostics.enumerated()), id: \.offset) { _, note in
                    Text(note).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
                if !result.events.isEmpty {
                    DisclosureGroup("实际报告的事件（\(result.events.count)）") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(result.events.enumerated()), id: \.offset) { _, event in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(event.id)：\(solution.variable) = \(number(event.time))\(event.terminal ? " · 终止" : "")").font(.callout)
                                    Text(zip(solution.stateNames, event.state).map { pair in "\(pair.0) = \(number(pair.1))" }.joined(separator: "，"))
                                    Text("事件值 \(number(event.value))；数值定位区间 [\(number(event.timeBracket[0])), \(number(event.timeBracket[1]))]；方向 \(event.crossingDirection.rawValue)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }.textSelection(.enabled).accessibilityElement(children: .combine)
                            }
                            Text("方向沿本次积分路径判断。事件区间与误差控制来自数值求解器，不构成严格的全局误差证明。")
                                .font(.caption).foregroundStyle(.secondary)
                        }.padding(.top, 6)
                    }
                }
            } else {
                Text("固定步长接口只返回采样点，没有停止状态、事件或误差估计；本视图保留这些信息的缺失。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func preview(_ solution: NativeODESolution) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("实际样本预览").font(.subheadline).bold()
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 7) {
                    GridRow {
                        Text(solution.variable).bold()
                        ForEach(Array(solution.stateNames.prefix(4).enumerated()), id: \.offset) { _, name in Text(name).bold() }
                    }
                    ForEach(Array(solution.samples.prefix(8).enumerated()), id: \.offset) { _, sample in
                        GridRow {
                            Text(number(sample.time)).monospacedDigit()
                            ForEach(Array(sample.state.prefix(4).enumerated()), id: \.offset) { _, state in Text(number(state)).monospacedDigit() }
                        }.accessibilityElement(children: .combine)
                    }
                }.textSelection(.enabled)
            }
            Text("预览最多显示前 8 行与 4 个状态；保存会保留全部 \(solution.samples.count) 行及所有状态，使用可往返读取的数值文本。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func saveOptions(_ solution: NativeODESolution) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Text("保存到当前工作区").font(.subheadline).bold()
            Picker("附加图形", selection: $plotMode) {
                Text("仅保存数据表与求解记录").tag("none")
                Text("随独立变量变化的轨迹").tag("time")
                Text("二维状态相图").tag("phase2D").disabled(solution.stateNames.count < 2)
                Text("三维状态相图").tag("phase3D").disabled(solution.stateNames.count < 3)
            }.disabled(isSaving || saved || solution.plotResourceMessage != nil)
            if plotMode == "time" {
                Picker("状态", selection: $timeState) {
                    Text("全部状态").tag(-1)
                    ForEach(solution.stateNames.indices, id: \.self) { index in Text(solution.stateNames[index]).tag(index) }
                }.disabled(isSaving || saved)
            }
            if plotMode == "phase2D" || plotMode == "phase3D" {
                HStack {
                    statePicker("横轴", selection: $horizontalState, solution: solution)
                    statePicker("纵轴", selection: $verticalState, solution: solution)
                    if plotMode == "phase3D" { statePicker("深度轴", selection: $depthState, solution: solution) }
                }.disabled(isSaving || saved)
            }
            if plotMode != "none" {
                Toggle("按实际样本调整坐标范围", isOn: $fitViewport).disabled(isSaving || saved)
                Text("折线只连接已经返回并保存的采样点。没有添加稠密输出点，也不会将最后样本延长到未到达的终点。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message = solution.plotResourceMessage { Text(message).font(.caption).foregroundStyle(.secondary) }
            Text("一次保存包含采样表、停止状态表、实际事件表（如有）及完整原始请求与结果。全部使用同一文档撤销、自动保存和通用导出系统。")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(saved ? "已保存到工作区" : "保存采样表与求解记录", systemImage: saved ? "checkmark.circle" : "plus.square.on.square") {
                    save(solution)
                }.disabled(isSaving || saved)
                if isSaving { ProgressView().controlSize(.small) }
            }
        }
    }

    private func statePicker(_ title: String, selection: Binding<Int>, solution: NativeODESolution) -> some View {
        Picker(title, selection: selection) {
            ForEach(solution.stateNames.indices, id: \.self) { index in Text(solution.stateNames[index]).tag(index) }
        }
    }

    private func prepare() async {
        let value = value, request = request
        let worker = Task.detached(priority: .userInitiated) { Result { try NativeODESolution(value: value, request: request) } }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let decoded):
            solution = decoded
            verticalState = min(1, decoded.stateNames.count - 1)
            depthState = min(2, decoded.stateNames.count - 1)
        case .failure(let failure): error = failure.localizedDescription
        }
    }

    private func save(_ solution: NativeODESolution) {
        let selection: NativeODEPlotSelection
        switch plotMode {
        case "time": selection = .timeSeries(states: timeState == -1 ? Array(solution.stateNames.indices) : [timeState])
        case "phase2D": selection = .phase2D(x: horizontalState, y: verticalState)
        case "phase3D": selection = .phase3D(x: horizontalState, y: verticalState, z: depthState)
        default: selection = .none
        }
        let document = workspace, fit = fitViewport
        isSaving = true; error = nil
        savingTask?.cancel()
        savingTask = Task {
            let worker = Task.detached(priority: .userInitiated) {
                Result { try solution.insertion(in: document, plot: selection, fitBounds: fit) }
            }
            let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled else { return }
            do {
                let insertion = try result.get()
                // The owning document validates the calculation revision again
                // synchronously before its one undoable document mutation.
                try insertBlocks(insertion)
                saved = true
            } catch { self.error = error.localizedDescription }
            isSaving = false; savingTask = nil
        }
    }

    private func number(_ value: Double) -> String {
        WorkspaceEvaluator.display(.real(value), precision: min(15, max(1, workspace.settings.precision)))
    }
}
#endif
