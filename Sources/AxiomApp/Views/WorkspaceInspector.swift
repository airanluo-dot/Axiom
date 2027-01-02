#if os(macOS)
import SwiftUI
import AppKit
import AxiomDocument
import AxiomAutomation
import AxiomPlot

struct WorkspaceInspector: View {
    @Binding var workspace: WorkspaceDocument
    var selectedID: UUID?
    var evaluation: WorkspaceEvaluation?
    @State private var analysisState = NativePlotSnapshotState<NativePlotInspectionInput, NativePlotInspectionResult>()
    @State private var seedDraft = "0"
    @State private var seedError: String?
    @FocusState private var seedFocused: Bool
    @AppStorage("showBilingualTerms") private var bilingual = true

    private var selectedBlock: MathBlock? { workspace.blocks.first { $0.id == selectedID } }
    private var analysisInput: NativePlotInspectionInput { .init(document: workspace, selectedID: selectedID) }
    private var analysis: NativePlotWorkflow.Inspection? { analysisState.current(for: analysisInput)?.analysis }
    private var analysisError: String? { analysisState.current(for: analysisInput)?.error }
    private var analyzing: Bool { analysisState.isPending(for: analysisInput) }
    private var coordinateAssignmentName: String? {
        guard let block = selectedBlock else { return nil }
        return NativeExpressionRole.coordinateAssignmentName(in: block)
    }
    private var analysisBlock: MathBlock? {
        guard let block = selectedBlock else { return nil }
        guard [.expression, .plot2D].contains(block.kind), block.enabled,
              block.isValueDefinition != true, !block.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return block
    }

    var body: some View {
        Form {
            if analysisBlock?.kind == .plot2D { featureSection }
            if let block = selectedBlock, block.kind == .plot2D,
               case .statistics(let series) = analysis {
                StatisticalPlotSettingsView(kinds: series.members.compactMap { $0.geometry?.source.kind },
                    configuration: blockBinding(NativeBlockAccess(block, in: workspace), \.statisticalPlot))
                    .id(block.id)
            }

            Section("文档") {
                TextField("标题", text: $workspace.title)
                Picker("模式", selection: Binding(get: { workspace.mode }, set: { mode in
                    var changed = workspace
                    changed.mode = mode
                    workspace = changed
                })) {
                    Text("学习模式").tag(WorkspaceMode.learning)
                    Text("专业模式").tag(WorkspaceMode.professional)
                }
                Picker("角度", selection: $workspace.settings.angleMode) {
                    Text("弧度 / Radians").tag("radians")
                    Text("角度 / Degrees").tag("degrees")
                }
                Stepper("\(workspace.mode == .professional && workspace.settings.precision > 15 ? "小数位数" : "显示有效位数")：\(workspace.effectivePrecision)", value: Binding(
                    get: { workspace.effectivePrecision },
                    set: { workspace.setEffectivePrecision($0) }
                ), in: workspace.mode == .professional ? 1...256 : 1...15)
                if workspace.mode == .learning, workspace.settings.precision > 15 {
                    Text("专业模式的 \(workspace.settings.precision) 位精度已保留；学习模式仅调整显示有效位数。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if workspace.mode == .professional {
                    Menu("常用精度") {
                        ForEach([15, 30, 50, 100, 256], id: \.self) { digits in
                            Button("\(digits) 位") { workspace.settings.precision = digits }
                        }
                    }
                }
                Text(workspace.mode == .professional && workspace.settings.precision > 15
                     ? "标量高精度计算使用指定精度；不支持的运算会明确报告。绘图和数值算法使用二进制 64 位精度。"
                     : "整数与分数使用精确运算；数值算法与超越函数使用二进制 64 位精度。")
                    .font(.caption).foregroundStyle(.secondary)
                TextField("随机种子", text: $seedDraft)
                    .font(.system(.body, design: .monospaced))
                    .focused($seedFocused).onSubmit(applySeed)
                    .accessibilityHint("输入十进制非负整数，按 Return 应用。")
                Button("生成新种子", systemImage: "dice") {
                    var value = UInt64.random(in: UInt64.min...UInt64.max)
                    if value == UInt64(workspace.settings.randomSeed ?? "0") { value &+= 1 }
                    seedDraft = String(value)
                    applySeed()
                }
                Text("种子作为整数文本随文档保存。相同调用在相同种子下可复现；默认种子为 0。")
                    .font(.caption).foregroundStyle(.secondary)
                if let seedError { Text("尚未应用：" + seedError).font(.caption).foregroundStyle(.red) }
            }
            Section("坐标范围") {
                coordinateFields("x", minimum: $workspace.settings.xMin, maximum: $workspace.settings.xMax)
                coordinateFields("y", minimum: $workspace.settings.yMin, maximum: $workspace.settings.yMax)
                coordinateFields("z", minimum: $workspace.settings.zMin, maximum: $workspace.settings.zMax)
                Toggle("显示网格", isOn: $workspace.settings.showGrid)
            }
            if let block = selectedBlock {
                let access = NativeBlockAccess(block, in: workspace)
                if let name = coordinateAssignmentName {
                    Section("表达式用途") {
                        Toggle("定义变量 " + name, isOn: Binding(
                            get: { access.read(in: workspace).isValueDefinition == true },
                            set: { value in updateBlock(access) { $0.isValueDefinition = value ? true : nil } }))
                            .accessibilityHint("开启后可在其他表达式、几何和动作中引用这个变量。关闭时保留为坐标等式。")
                        Text("开启后，其他表达式、几何和动作可引用 \(name)。关闭时保留为坐标等式。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("页面布局") {
                    Picker("所在栏", selection: Binding(
                        get: { access.read(in: workspace).column ?? 0 },
                        set: { column in updateBlock(access) { $0.column = column } })) {
                        ForEach(0..<(workspace.settings.notebookColumns ?? 1), id: \.self) { column in
                            Text("第 \(column + 1) 栏").tag(column)
                        }
                    }
                }
                Section("样式") {
                    ColorPicker("色板", selection: colorBinding(access), supportsOpacity: false)
                        .disabled([.plot2D, .plot3D].contains(block.kind)
                                  && !(block.style.colorExpression ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if [.plot2D, .plot3D].contains(block.kind) {
                        Picker("颜色对应", selection: colorScopeBinding(access)) {
                            Text("每个采样点").tag(PlotColorScope.samples)
                            Text("每个图形对象").tag(PlotColorScope.objects)
                        }
                        .accessibilityHint("明确选择颜色列表对应采样点还是数学列表中的图形对象。切换不会改变图形表达式。")
                        TextField("颜色表达式", text: colorExpressionBinding(access), axis: .vertical)
                            .font(.system(.body, design: .monospaced))
                            .lineLimit(1...5)
                            .accessibilityHint(colorScope(access) == .objects
                                ? "留空时使用色板。图形对象模式使用文档变量和颜色列表，不注入采样坐标。"
                                : "留空时使用色板。采样点模式可引用文档变量和真实采样坐标。")
                        HStack {
                            Menu("插入颜色表达式") {
                                Button("RGB") { updateBlock(access) { $0.style.colorExpression = "rgb(10,132,255)" } }
                                Button("HSV") { updateBlock(access) { $0.style.colorExpression = $0.style.colorScope == .objects ? "hsv([0,120,240],1,1)" : "hsv(30*x,1,1)" } }
                                Button("OKHSV") { updateBlock(access) { $0.style.colorExpression = $0.style.colorScope == .objects ? "okhsv([0,120,240],0.8,0.9)" : "okhsv(30*x,0.8,0.9)" } }
                                Button("OKLab") { updateBlock(access) { $0.style.colorExpression = "oklab(0.7,0.1,-0.1)" } }
                                Button("OKLCH") { updateBlock(access) { $0.style.colorExpression = $0.style.colorScope == .objects ? "oklch(0.7,0.15,[0,120,240])" : "oklch(0.7,0.15,30*x)" } }
                            }
                            if block.style.colorExpression != nil {
                                Button("使用色板") { updateBlock(access) { $0.style.colorExpression = nil } }
                            }
                        }
                        if colorScope(access) == .objects {
                            Text("单个颜色应用于所有图形对象；颜色列表按数学列表的分量顺序对应。没有匹配颜色的对象会隐藏，计算结果与分量编号保留，并在图形旁说明。空采样分量仍占用原位置。")
                                .font(.caption).foregroundStyle(.secondary)
                            Text("此模式只使用文档上下文，不注入 x、y、z 或 t、u、v 等采样参数。polyline 的点列表共同组成一个连线对象。")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(block.kind == .plot3D
                                 ? "可使用 x、y、z 和文档变量。颜色在原始数学坐标上计算，随后插值到网格；曲面受光照影响。"
                                 : "可使用 x、y 和文档变量。曲线在采样点上计算颜色并沿边插值；不等式区域在每个网格多边形中心取色。")
                                .font(.caption).foregroundStyle(.secondary)
                            Text("参数曲线提供真实 t，参数曲面提供 u、v，极坐标提供原 theta 和带符号的 r。其他图形不补造参数。颜色列表须为单色或匹配所有分量的总采样数，不按图形数量解释。theta 遵循文档角度单位；色相始终为度数。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Slider(value: blockBinding(access, \.style.opacity), in: 0...1) { Text("不透明度") }
                    Stepper("线宽：\(AxiomFormatting.number(block.style.lineWidth))", value: blockBinding(access, \.style.lineWidth), in: 0.5...12, step: 0.5)
                }
                if [.plot2D, .plot3D].contains(block.kind) {
                    Section("图形交互") {
                        if block.kind == .plot2D {
                            Picker("点拖动", selection: interactionMode(access)) {
                                Text("自动识别坐标").tag(PlotDragMode.automatic)
                                Text("关闭").tag(PlotDragMode.none)
                                Text("仅横向").tag(PlotDragMode.x)
                                Text("仅纵向").tag(PlotDragMode.y)
                                Text("双向").tag(PlotDragMode.xy)
                            }
                            TextField("横坐标赋给", text: interactionText(access, field: \.xTarget), prompt: Text("例如 a 或 L[index]"))
                            TextField("纵坐标赋给", text: interactionText(access, field: \.yTarget), prompt: Text("例如 b"))
                            Text("留空时调整点的直接坐标、点变量或列表项。拖动派生点会保留函数关系；无法直接确定时可填写目标变量。Option 与方向键移动当前追踪点。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        TextField("点击动作", text: interactionText(access, field: \.clickAction), prompt: Text("例如 a -> a+1"), axis: .vertical)
                            .font(.system(.body, design: .monospaced)).lineLimit(1...5)
                        Text("动作使用原始列表分量的一基 index。图形被隐藏或某个分量计算失败时，其他分量的编号保持不变。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if analysisBlock?.kind == .expression { featureSection }
            }
            if let evaluation, !evaluation.variables.isEmpty {
                Section("当前变量") {
                    ForEach(evaluation.variables.keys.sorted(), id: \.self) { name in
                        if let value = evaluation.variables[name] { LabeledContent(name, value: AxiomFormatting.number(value, digits: workspace.effectivePrecision)) }
                    }
                }
            }
            if workspace.mode == .learning {
                LearningConceptSection(bilingual: bilingual)
            }
        }
        .formStyle(.grouped)
        .onAppear { seedDraft = workspace.settings.randomSeed ?? "0" }
        .onChange(of: workspace.settings.randomSeed) { _, seed in seedDraft = seed ?? "0"; seedError = nil }
        .onChange(of: seedFocused) { _, focused in if !focused { applySeed() } }
        .task(id: analysisInput) { await analyze() }
        .onDisappear { analysisState.cancel() }
    }

    private var featureSection: some View {
        Section("数学信息") {
            if analyzing { ProgressView("分析数学信息…").controlSize(.small) }
            if let analysisError { Text(analysisError).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
            if case .points(let points) = analysis {
                pointDetails(points)
            }
            if case .statistics(let series) = analysis {
                statisticalDetails(series)
            }
            if case .function(let analysis) = analysis {
                NativeFunctionFeatureView(report: analysis, bilingual: bilingual)
                if let omitted = analysis.selection?.omittedComparisonCount, omitted > 0 {
                    Text("已分析文档顺序中的前 \(WorkspaceFeatureSelection.comparisonLimit) 个其他二维图形。其余 \(omitted) 个未参与本次交点分析。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func pointDetails(_ points: PlotInteractionDescription) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("类型", value: bilingual ? "平面点 / Point" : "平面点")
            ForEach(points.members.prefix(32), id: \.path) { member in
                if let point = member.point {
                    let name = member.path.map { "[\($0)]" }.joined()
                    let x = AxiomFormatting.number(point.x, digits: workspace.effectivePrecision)
                    let y = AxiomFormatting.number(point.y, digits: workspace.effectivePrecision)
                    NativePointCoordinateReadout(name: name, x: x, y: y)
                    let horizontal = member.dragAxes.contains("x")
                    let vertical = member.dragAxes.contains("y")
                    Text(horizontal && vertical ? "可沿两个坐标轴移动" :
                         horizontal ? "可水平移动" : vertical ? "可竖直移动" : "坐标由表达式确定")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if points.members.count > 32 {
                Text("已显示前 32 个点，共 \(points.members.count) 个。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func statisticalDetails(_ series: PlotSeries<StatisticalPlotGeometry>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(series.members.prefix(32), id: \.path) { member in
                VStack(alignment: .leading, spacing: 4) {
                    if !member.path.isEmpty {
                        Text(NativePlotMemberID.componentLabel(member.path)).font(.caption).foregroundStyle(.secondary)
                    }
                    if let geometry = member.geometry {
                        statisticRow("类型", value: NativePlotWorkflow.statisticalTitle(geometry.source.kind, bilingual: bilingual), id: "kind")
                        statisticRow("观测值", value: String(geometry.source.data.count), id: "count")
                        if let histogram = geometry.chart.histogram {
                            statisticRow("分组数", value: String(histogram.bins.count), id: "binCount")
                            statisticRow("组距", value: statisticNumber(histogram.binWidth), id: "binWidth")
                            statisticRow("纵轴", value: histogram.scale == .count ? "频数" :
                                histogram.scale == .relative ? "相对频率" : "概率密度", id: "scale")
                        }
                        if let dots = geometry.chart.dotplot {
                            statisticRow("组距", value: statisticNumber(dots.binWidth), id: "binWidth")
                            statisticRow("横坐标", value: dots.position == .exact ? "原始观测值" : "分组中心", id: "position")
                        }
                        if let box = geometry.chart.boxplot {
                            statisticRow("第一四分位数", value: statisticNumber(box.firstQuartile), id: "q1")
                            statisticRow("中位数", value: statisticNumber(box.median), id: "median")
                            statisticRow("第三四分位数", value: statisticNumber(box.thirdQuartile), id: "q3")
                            statisticRow("下须", value: statisticNumber(box.lowerWhisker), id: "lowerWhisker")
                            statisticRow("上须", value: statisticNumber(box.upperWhisker), id: "upperWhisker")
                            statisticRow("离群值", value: String(box.identifiedOutlierCount), id: "outlierCount")
                        }
                    } else if let error = member.componentError {
                        Text(error.message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    ForEach(Array(member.diagnostics.enumerated()), id: \.offset) { _, message in
                        Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("workspace.analysis.statistical")
            }
            if series.members.count > 32 {
                Text("已显示前 32 个统计图，共 \(series.members.count) 个。").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(series.diagnostics.enumerated()), id: \.offset) { _, message in
                Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
    }

    private func statisticRow(_ title: String, value: String, id: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).fixedSize().accessibilityHidden(true)
            NativeStatisticReadout(title: title, value: value, key: id)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func statisticNumber(_ value: Double) -> String {
        AxiomFormatting.number(value, digits: workspace.effectivePrecision)
    }

    private func applySeed() {
        let text = seedDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }), let value = UInt64(text) else {
            seedError = "请输入 0 到 18446744073709551615 的十进制整数。"
            return
        }
        let canonical = String(value)
        if canonical != (workspace.settings.randomSeed ?? "0") { workspace.settings.randomSeed = canonical }
        seedDraft = canonical
        seedError = nil
    }

    private func coordinateFields(_ axis: String, minimum: Binding<Double>, maximum: Binding<Double>) -> some View {
        HStack {
            Text(axis).font(.system(.body, design: .serif)).frame(width: 14)
            TextField("下界", value: minimum, format: .number)
            Text("…").foregroundStyle(.secondary)
            TextField("上界", value: maximum, format: .number)
        }
    }

    private func updateBlock(_ access: NativeBlockAccess, _ edit: (inout MathBlock) -> Void) {
        var changed = workspace
        guard access.update(in: &changed, edit) else { return }
        workspace = changed
    }

    private func blockBinding<Value>(_ access: NativeBlockAccess, _ field: WritableKeyPath<MathBlock, Value>) -> Binding<Value> {
        Binding(get: { access.read(in: workspace)[keyPath: field] }, set: { value in
            updateBlock(access) { $0[keyPath: field] = value }
        })
    }

    private func colorBinding(_ access: NativeBlockAccess) -> Binding<Color> {
        Binding(get: { Color(axiomHex: access.read(in: workspace).style.color) }, set: { value in
            guard let rgb = NSColor(value).usingColorSpace(.sRGB) else { return }
            func byte(_ value: CGFloat) -> Int { Int((max(0, min(1, value)) * 255).rounded()) }
            updateBlock(access) { block in
                let old = block.style.color
                let alpha = old.count == 9 && old.first == "#" ? String(old.suffix(2)) : ""
                block.style.color = String(format: "#%02X%02X%02X", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent)) + alpha
            }
        })
    }

    private func colorExpressionBinding(_ access: NativeBlockAccess) -> Binding<String> {
        Binding(get: { access.read(in: workspace).style.colorExpression ?? "" }, set: { value in
            updateBlock(access) { $0.style.colorExpression = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : value }
        })
    }

    private func colorScope(_ access: NativeBlockAccess) -> PlotColorScope {
        access.read(in: workspace).style.colorScope ?? .samples
    }

    private func colorScopeBinding(_ access: NativeBlockAccess) -> Binding<PlotColorScope> {
        Binding(get: { colorScope(access) }, set: { value in updateBlock(access) { $0.style.colorScope = value } })
    }

    private func interactionMode(_ access: NativeBlockAccess) -> Binding<PlotDragMode> {
        Binding(get: { access.read(in: workspace).interaction?.dragMode ?? .automatic }, set: { mode in
            updateBlock(access) { block in
                var value = block.interaction ?? .init(); value.dragMode = mode
                block.interaction = value
            }
        })
    }

    private func interactionText(_ access: NativeBlockAccess, field: WritableKeyPath<PlotInteractionConfiguration, String?>) -> Binding<String> {
        Binding(get: { access.read(in: workspace).interaction?[keyPath: field] ?? "" }, set: { text in
            updateBlock(access) { block in
                var value = block.interaction ?? .init()
                value[keyPath: field] = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
                block.interaction = value
            }
        })
    }

    private func analyze() async {
        guard !Task.isCancelled else { return }
        analysisState.cancel()
        guard let block = analysisBlock else { return }
        let request = analysisState.begin(analysisInput)
        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
        let document = request.input.document
        let worker = Task.detached(priority: .utility) {
            Result { try NativePlotWorkflow.inspect(block, in: document) }
        }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let value): analysisState.complete(.init(analysis: value), for: request)
        case .failure(let error): analysisState.complete(.init(error: error.localizedDescription), for: request)
        }
    }
}
private struct LearningConceptSection: View {
    let bilingual: Bool
    @State private var query = ""
    @State private var showAll = false

    var body: some View {
        Section(bilingual ? "术语 / Concepts" : "术语") {
            TextField("搜索中文或英文术语", text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("workspace.concepts.search")
            let matches = LearningReference.search(query)
            let limited = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if matches.isEmpty {
                Text("未找到匹配的术语").foregroundStyle(.secondary)
            }
            ForEach(limited && !showAll ? Array(matches.prefix(4)) : matches) { item in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.explanationChinese)
                        if bilingual { Text(item.explanationEnglish).foregroundStyle(.secondary) }
                        Text(item.example).font(.system(.body, design: .serif))
                    }
                    .textSelection(.enabled)
                    .padding(.vertical, 4)
                } label: {
                    Text(item.title(bilingual: bilingual))
                }
                .accessibilityIdentifier("workspace.concepts." + item.id)
            }
            if limited {
                Button(showAll ? "只显示常用术语" : "查看全部 \(matches.count) 个术语") { showAll.toggle() }
                    .buttonStyle(.link)
                    .accessibilityIdentifier("workspace.concepts.all")
            }
        }
        .font(.callout)
    }
}
#endif
