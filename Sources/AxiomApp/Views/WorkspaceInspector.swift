#if os(macOS)
import SwiftUI
import AppKit
import AxiomDocument
import AxiomAutomation

struct WorkspaceInspector: View {
    @Binding var workspace: WorkspaceDocument
    var selectedID: UUID?
    var evaluation: WorkspaceEvaluation?
    @State private var analysis: JSONValue?
    @State private var analyzing = false
    @State private var analysisError: String?
    @State private var seedDraft = "0"
    @State private var seedError: String?
    @FocusState private var seedFocused: Bool
    @AppStorage("showBilingualTerms") private var bilingual = true

    private var selectedIndex: Int? { workspace.blocks.firstIndex { $0.id == selectedID } }
    private var analysisSource: String { selectedIndex.map { workspace.blocks[$0].source } ?? "" }

    var body: some View {
        Form {
            Section("文档") {
                TextField("标题", text: $workspace.title)
                Picker("模式", selection: Binding(get: { workspace.mode }, set: { mode in
                    var changed = workspace
                    changed.mode = mode
                    if mode == .learning { changed.settings.precision = min(15, changed.settings.precision) }
                    workspace = changed
                })) {
                    Text("学习模式").tag(WorkspaceMode.learning)
                    Text("专业模式").tag(WorkspaceMode.professional)
                }
                Picker("角度", selection: $workspace.settings.angleMode) {
                    Text("弧度 / Radians").tag("radians")
                    Text("角度 / Degrees").tag("degrees")
                }
                Stepper("\(workspace.mode == .professional && workspace.settings.precision > 15 ? "小数位数" : "显示有效位数")：\(workspace.settings.precision)", value: $workspace.settings.precision, in: workspace.mode == .professional ? 1...256 : 1...15)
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
            if let index = selectedIndex {
                Section("页面布局") {
                    Picker("所在栏", selection: Binding(get: { workspace.blocks[index].column ?? 0 }, set: { workspace.blocks[index].column = $0 })) {
                        ForEach(0..<(workspace.settings.notebookColumns ?? 1), id: \.self) { column in
                            Text("第 \(column + 1) 栏").tag(column)
                        }
                    }
                }
                Section("样式") {
                    ColorPicker("色板", selection: colorBinding(index), supportsOpacity: false)
                        .disabled([.plot2D, .plot3D].contains(workspace.blocks[index].kind)
                                  && !(workspace.blocks[index].style.colorExpression ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if [.plot2D, .plot3D].contains(workspace.blocks[index].kind) {
                        Picker("颜色对应", selection: colorScopeBinding(index)) {
                            Text("每个采样点").tag(PlotColorScope.samples)
                            Text("每个图形对象").tag(PlotColorScope.objects)
                        }
                        .accessibilityHint("明确选择颜色列表对应采样点还是数学列表中的图形对象。切换不会改变图形表达式。")
                        TextField("颜色表达式", text: colorExpressionBinding(index), axis: .vertical)
                            .font(.system(.body, design: .monospaced))
                            .lineLimit(1...5)
                            .accessibilityHint(colorScope(index) == .objects
                                ? "留空时使用色板。图形对象模式使用文档变量和颜色列表，不注入采样坐标。"
                                : "留空时使用色板。采样点模式可引用文档变量和真实采样坐标。")
                        HStack {
                            Menu("插入颜色表达式") {
                                Button("RGB") { workspace.blocks[index].style.colorExpression = "rgb(10,132,255)" }
                                Button("HSV") { workspace.blocks[index].style.colorExpression = colorScope(index) == .objects ? "hsv([0,120,240],1,1)" : "hsv(30*x,1,1)" }
                                Button("OKHSV") { workspace.blocks[index].style.colorExpression = colorScope(index) == .objects ? "okhsv([0,120,240],0.8,0.9)" : "okhsv(30*x,0.8,0.9)" }
                                Button("OKLab") { workspace.blocks[index].style.colorExpression = "oklab(0.7,0.1,-0.1)" }
                                Button("OKLCH") { workspace.blocks[index].style.colorExpression = colorScope(index) == .objects ? "oklch(0.7,0.15,[0,120,240])" : "oklch(0.7,0.15,30*x)" }
                            }
                            if workspace.blocks[index].style.colorExpression != nil {
                                Button("使用色板") { workspace.blocks[index].style.colorExpression = nil }
                            }
                        }
                        if colorScope(index) == .objects {
                            Text("单个颜色应用于所有图形对象；颜色列表按数学列表的分量顺序对应。没有匹配颜色的对象会隐藏，计算结果与分量编号保留，并在图形旁说明。空采样分量仍占用原位置。")
                                .font(.caption).foregroundStyle(.secondary)
                            Text("此模式只使用文档上下文，不注入 x、y、z 或 t、u、v 等采样参数。polyline 的点列表共同组成一个连线对象。")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(workspace.blocks[index].kind == .plot3D
                                 ? "可使用 x、y、z 和文档变量。颜色在原始数学坐标上计算，随后插值到网格；曲面受光照影响。"
                                 : "可使用 x、y 和文档变量。曲线在采样点上计算颜色并沿边插值；不等式区域在每个网格多边形中心取色。")
                                .font(.caption).foregroundStyle(.secondary)
                            Text("参数曲线提供真实 t，参数曲面提供 u、v，极坐标提供原 theta 和带符号的 r。其他图形不补造参数。颜色列表须为单色或匹配所有分量的总采样数，不按图形数量解释。theta 遵循文档角度单位；色相始终为度数。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Slider(value: $workspace.blocks[index].style.opacity, in: 0...1) { Text("不透明度") }
                    Stepper("线宽：\(AxiomFormatting.number(workspace.blocks[index].style.lineWidth))", value: $workspace.blocks[index].style.lineWidth, in: 0.5...12, step: 0.5)
                }
                if [.expression, .plot2D].contains(workspace.blocks[index].kind), !analysisSource.isEmpty {
                    Section("数学信息") {
                        if analyzing { ProgressView("分析定义域与关键点…").controlSize(.small) }
                        if let analysisError { Text(analysisError).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                        if let analysis {
                            analysisInformation(analysis)
                        }
                    }
                }
            }
            if let evaluation, !evaluation.variables.isEmpty {
                Section("当前变量") {
                    ForEach(evaluation.variables.keys.sorted(), id: \.self) { name in
                        if let value = evaluation.variables[name] { LabeledContent(name, value: AxiomFormatting.number(value, digits: workspace.settings.precision)) }
                    }
                }
            }
            if workspace.mode == .learning {
                Section(bilingual ? "术语 / Concepts" : "术语") {
                    Text("定义域：表达式有意义的输入集合。")
                    Text("零点：函数值为 0 的位置。")
                    Text("驻点：可导函数的导数为 0 的候选点；不一定是极值。")
                    Text("交点：两条关系同时成立的坐标。")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { seedDraft = workspace.settings.randomSeed ?? "0" }
        .onChange(of: workspace.settings.randomSeed) { _, seed in seedDraft = seed ?? "0"; seedError = nil }
        .onChange(of: seedFocused) { _, focused in if !focused { applySeed() } }
        .task(id: workspace.revision) { await analyze() }
        .task(id: selectedID) { await analyze() }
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

    private func colorBinding(_ index: Int) -> Binding<Color> {
        Binding(get: { Color(axiomHex: workspace.blocks[index].style.color) }, set: { value in
            guard let rgb = NSColor(value).usingColorSpace(.sRGB) else { return }
            let old = workspace.blocks[index].style.color
            let alpha = old.count == 9 && old.first == "#" ? String(old.suffix(2)) : ""
            func byte(_ value: CGFloat) -> Int { Int((max(0, min(1, value)) * 255).rounded()) }
            workspace.blocks[index].style.color = String(format: "#%02X%02X%02X", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent)) + alpha
        })
    }

    private func colorExpressionBinding(_ index: Int) -> Binding<String> {
        Binding(get: { workspace.blocks[index].style.colorExpression ?? "" }, set: { value in
            workspace.blocks[index].style.colorExpression = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : value
        })
    }

    private func colorScope(_ index: Int) -> PlotColorScope {
        workspace.blocks[index].style.colorScope ?? .samples
    }

    private func colorScopeBinding(_ index: Int) -> Binding<PlotColorScope> {
        Binding(get: { colorScope(index) }, set: { workspace.blocks[index].style.colorScope = $0 })
    }

    @ViewBuilder private func analysisInformation(_ information: JSONValue) -> some View {
        if let classification = information["classification"].stringValue {
            LabeledContent("类型", value: ["function":"函数", "relation":"关系式", "constant":"常量"][classification] ?? classification)
        }
        if let conditions = information["domainConditions"].arrayValue, !conditions.isEmpty {
            Text(bilingual ? "定义域条件 / Domain" : "定义域条件").font(.headline)
            ForEach(Array(conditions.enumerated()), id: \.offset) { Text($0.element.stringValue ?? "").font(.caption).textSelection(.enabled) }
        }
        Text("条件与数值搜索不等同于完整的定义域证明。搜索范围使用文档的 x 范围。")
            .font(.caption).foregroundStyle(.secondary)
        if let derivative = information["derivative"].stringValue {
            LabeledContent(bilingual ? "导数 / Derivative" : "导数") { Text(derivative).textSelection(.enabled) }
        }
        if let roots = information["zeros"]["roots"].arrayValue {
            Text("零点").font(.headline)
            Text(roots.isEmpty ? "搜索范围内未找到" : roots.compactMap(\.numberValue).map { AxiomFormatting.number($0) }.joined(separator: ", "))
                .font(.caption).textSelection(.enabled)
        }
        if let roots = information["stationaryCandidates"]["roots"].arrayValue {
            Text("驻点候选").font(.headline)
            Text(roots.isEmpty ? "搜索范围内未找到" : roots.compactMap(\.numberValue).map { AxiomFormatting.number($0) }.joined(separator: ", "))
                .font(.caption).textSelection(.enabled)
        }
        if let exclusions = information["excludedCandidates"].arrayValue, !exclusions.isEmpty {
            Text("排除点候选：" + exclusions.compactMap(\.numberValue).map { AxiomFormatting.number($0) }.joined(separator: ", "))
                .font(.caption).textSelection(.enabled)
        }
    }

    private func analyze() async {
        guard let index = selectedIndex, [.expression, .plot2D].contains(workspace.blocks[index].kind), !analysisSource.isEmpty else {
            analysis = nil; analysisError = nil; return
        }
        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
        analyzing = true
        let document = workspace, expression = analysisSource
        let worker = Task.detached(priority: .utility) {
            Result {
                try AutomationService().execute(AutomationRequest(operation: "analyze", arguments: [
                    "document": try .from(document), "expression": .string(expression),
                    "lower": .number(document.settings.xMin), "upper": .number(document.settings.xMax)
                ]))
            }
        }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled, workspace.revision == document.revision, analysisSource == expression else { return }
        switch result {
        case .success(let value): analysis = value; analysisError = nil
        case .failure(let error): analysis = nil; analysisError = error.localizedDescription
        }
        analyzing = false
    }
}
#endif
