#if os(macOS)
import SwiftUI
import AxiomDocument

struct NativeStatisticsForm: View {
    @Binding var draft: NativeStatisticsDraft
    var workspace: WorkspaceDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("统计方法", selection: $draft.method) {
                ForEach(NativeStatisticsDraft.methods) { Text($0.title).tag($0.id) }
            }
            inputFields
            testFields
            chartFields
            if draft.method == "quantile" { NativeParameterField("分位概率 p", source: $draft.probability, hint: "0 到 1") }
            if draft.method == "covariance" { Toggle("使用样本协方差（分母 n − 1）", isOn: $draft.covarianceSample) }
            if let note = methodNote { Text(note).font(.caption).foregroundStyle(.secondary) }
            Text("参数可输入数学表达式；统计计算使用二进制 64 位数值算法。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var inputFields: some View {
        if draft.isProportion {
            proportionFields
        } else if draft.method == "chiSquareIndependence" {
            NativeStatisticalListField("列联表：行与列为两个分类变量", source: $draft.contingency, workspace: workspace, allowsTableColumn: false)
            Text("输入 matrix([[12,8],[5,15]]) 或二维列表。各项为观察频数。")
                .font(.caption).foregroundStyle(.secondary)
        } else if draft.method == "chiSquareGoodnessOfFit" {
            NativeStatisticalListField("各类别的观察频数", source: $draft.first.source, workspace: workspace)
            Toggle("各类别的期望频数相等", isOn: $draft.equalExpected)
            if !draft.equalExpected { NativeStatisticalListField("各类别的期望频数", source: $draft.expected, workspace: workspace) }
            NativeParameterField("由数据估计的参数数量", source: $draft.estimatedParameters, hint: "默认 0；用于自由度修正")
        } else {
            NativeSampleForm(title: draft.method == "regressionT" ? "自变量 x" : draft.isTwoSample ? "第一组" : "样本", sample: $draft.first,
                             supportsSummary: draft.supportsSummary, knownDeviation: draft.usesKnownDeviation, workspace: workspace)
            if draft.isTwoSample {
                NativeSampleForm(title: draft.method == "regressionT" ? "因变量 y" : "第二组", sample: $draft.second, supportsSummary: draft.supportsSummary,
                                 knownDeviation: draft.usesKnownDeviation, workspace: workspace)
            }
        }
    }

    @ViewBuilder private var proportionFields: some View {
        GroupBox(draft.method == "twoProportionZ" ? "第一组" : "二项计数") {
            HStack(alignment: .top) {
                NativeParameterField("成功次数", source: $draft.successes)
                NativeParameterField("试验次数", source: $draft.trials)
            }.padding(6)
        }
        if draft.method == "twoProportionZ" {
            GroupBox("第二组") {
                HStack(alignment: .top) {
                    NativeParameterField("成功次数", source: $draft.secondSuccesses)
                    NativeParameterField("试验次数", source: $draft.secondTrials)
                }.padding(6)
            }
            Text("检验 p₁ − p₂ 的零假设差值。零差值时采用合并比例 z 统计量；其他差值使用约束 score 检验。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var testFields: some View {
        if draft.showsNull || draft.showsConfidence {
            HStack(alignment: .top) {
                if draft.showsNull {
                    NativeParameterField(nullTitle, source: $draft.nullValue)
                }
                if draft.showsConfidence { NativeParameterField("双侧区间的置信水平", source: $draft.confidence, hint: "例如 0.95") }
            }
        }
        if draft.isTest, !draft.isChiSquare {
            Picker("备择假设", selection: $draft.alternative) {
                Text("双侧：≠ 零假设值").tag("twoSided")
                Text("左侧：< 零假设值").tag("less")
                Text("右侧：> 零假设值").tag("greater")
            }
        }
        if draft.method == "twoSampleT" {
            Toggle("假定两总体方差相等，合并估计方差", isOn: $draft.equalVariances)
            Text(draft.equalVariances ? "采用合并方差 t 检验；请确认方差齐性假定适合数据。" : "默认采用 Welch t 检验，不要求两组方差相等。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var chartFields: some View {
        if ["histogram", "dotplot"].contains(draft.method) {
            NativeParameterField("分箱宽度", source: $draft.binWidth)
            Picker("分箱对齐", selection: $draft.alignment) {
                Text("整数倍位于箱中心").tag("center")
                Text("整数倍位于箱左端").tag("left")
            }
            if draft.method == "histogram" {
                Picker("纵轴", selection: $draft.scale) {
                    Text("频数").tag("count"); Text("相对频率").tag("relative"); Text("密度").tag("density")
                }
            } else {
                Picker("点的横坐标", selection: $draft.position) {
                    Text("原始值").tag("exact"); Text("所在箱中心").tag("binned")
                }
            }
        }
        if draft.method == "boxplot" {
            Toggle("单独标记离群值", isOn: $draft.excludeOutliers)
            HStack {
                NativeParameterField("纵向位置", source: $draft.verticalOffset)
                NativeParameterField("箱体高度", source: $draft.boxHeight)
            }
        }
        if ["histogram", "dotplot", "boxplot"].contains(draft.method) {
            Text("这里返回可编辑的图表数据。要在文档中保存和显示图形，请在数据表块中选择对应统计图。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var methodNote: String? {
        if draft.method == "regressionT" { return "拟合含截距的直线 y = β₀ + β₁x。输入至少三对观测，检验斜率 β₁；精确的 t 推断要求独立、正态且方差相同的误差。" }
        if draft.method == "pairedT" { return "按列表位置一一配对，检验第一组减第二组的差。配对关系不能从两组独立汇总数据恢复。" }
        if draft.usesKnownDeviation { return "z 检验需要已知的总体标准差 σ，不能用样本标准差 s 代替。" }
        if draft.method == "proportionInterval" { return "使用 Wilson 比例区间。成功次数必须介于 0 与试验次数之间。" }
        if draft.isChiSquare { return "使用 Pearson 卡方渐近近似；请检查独立抽样条件以及期望频数是否适合该近似。" }
        if draft.isMeanTest { return "请检查抽样独立性与 t 检验的适用条件。汇总模式只使用填写的样本数、均值和标准差，不生成替代观测数据。" }
        return nil
    }
    private var nullTitle: String {
        if draft.method == "regressionT" { return "零假设斜率 β₁" }
        if draft.method == "proportionZ" { return "零假设比例 p₀" }
        if draft.method == "twoProportionZ" { return "零假设比例差 p₁ − p₂" }
        return draft.isTwoSample ? "零假设均值差 μ₁ − μ₂" : "零假设均值 μ₀"
    }
}

private struct NativeSampleForm: View {
    var title: String
    @Binding var sample: NativeSampleDraft
    var supportsSummary: Bool
    var knownDeviation: Bool
    var workspace: WorkspaceDocument

    var body: some View {
        GroupBox(title) {
            VStack(alignment: .leading, spacing: 10) {
                if supportsSummary {
                    Picker("\(title)输入", selection: $sample.mode) {
                        Text("原始数据").tag(NativeSampleInputMode.data)
                        Text("汇总数据").tag(NativeSampleInputMode.summary)
                    }.pickerStyle(.segmented)
                }
                if supportsSummary, sample.mode == .summary {
                    HStack(alignment: .top) {
                        NativeParameterField("样本数 n", source: $sample.count)
                        NativeParameterField("样本均值", source: $sample.mean)
                    }
                    NativeParameterField(knownDeviation ? "已知总体标准差 σ" : "样本标准差 s", source: $sample.deviation,
                                         hint: knownDeviation ? nil : "使用分母 n − 1 的样本标准差")
                } else {
                    NativeStatisticalListField("\(title)数据列表", source: $sample.source, workspace: workspace)
                    if knownDeviation { NativeParameterField("已知总体标准差 σ", source: $sample.deviation) }
                }
            }.padding(6)
        }
    }
}

struct NativeDistributionForm: View {
    @Binding var draft: NativeDistributionDraft
    var workspace: WorkspaceDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("分布", selection: $draft.name) {
                ForEach(NativeDistributionDraft.names) { Text($0.title).tag($0.id) }
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 12) {
                ForEach(draft.parameterFields) { field in
                    NativeParameterField(field.title, source: Binding(get: { draft.parameters[field.id] ?? "" }, set: { draft.parameters[field.id] = $0 }))
                }
            }
            if draft.name == "discrete" {
                NativeStatisticalListField("取值列表", source: $draft.values, workspace: workspace)
                Toggle("每个取值的权重相同", isOn: $draft.equalWeights)
                if !draft.equalWeights { NativeStatisticalListField("对应的非负权重", source: $draft.weights, workspace: workspace) }
                Text("权重会由计算内核归一化；重复取值的权重会合并。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if draft.name == "geometric" {
                Text("随机变量表示首次成功之前的失败次数，可能取值为 0、1、2、… 。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Picker("计算", selection: $draft.query) {
                ForEach(draft.queries) { Text($0.title).tag($0.id) }
            }
            queryFields
            Text("参数可输入数学表达式；分布计算使用二进制 64 位数值算法。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onChange(of: draft.name) { _, _ in
            if !draft.queries.contains(where: { $0.id == draft.query }) { draft.query = "value" }
        }
    }

    @ViewBuilder private var queryFields: some View {
        switch draft.query {
        case "value", "roundedMass", "cdf":
            NativeParameterField("位置 x", source: $draft.x)
            if draft.query == "value", !draft.isDiscrete {
                Text("连续分布在单点的概率为 0；这里计算的密度可以大于 1。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if draft.query == "roundedMass" {
                Text("先将 x 取为最近整数，再计算概率质量；恰好位于两整数之间时向远离零的方向取整。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case "quantile": NativeParameterField("累计概率 p", source: $draft.p, hint: "0 到 1；无穷端点会由内核明确报告")
        case "probability":
            HStack {
                NativeParameterField("下界 a", source: $draft.lower)
                NativeParameterField("上界 b", source: $draft.upper)
            }
            Text("计算闭区间 a ≤ X ≤ b 的概率；离散分布包含边界处的概率质量。")
                .font(.caption).foregroundStyle(.secondary)
        case "sample":
            NativeParameterField("抽样数量", source: $draft.count, hint: "0 到 100000")
            Toggle("使用文档随机种子", isOn: $draft.usesDocumentSeed)
            if draft.usesDocumentSeed {
                LabeledContent("当前种子", value: workspace.settings.randomSeed ?? "0").font(.system(.caption, design: .monospaced))
            } else {
                NativeParameterField("此次抽样的种子", source: $draft.seed, hint: "十进制 UInt64 整数文本")
            }
            Text("相同分布、参数、抽样数量与种子可复现同一结果。此次种子选项不会修改文档设置。")
                .font(.caption).foregroundStyle(.secondary)
        default: EmptyView()
        }
    }
}

struct NativeParameterField: View {
    var title: String
    @Binding var source: String
    var hint: String?
    init(_ title: String, source: Binding<String>, hint: String? = nil) { self.title = title; self._source = source; self.hint = hint }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextField(title, text: $source, axis: .vertical)
                .textFieldStyle(.roundedBorder).font(.system(.body, design: .monospaced))
                .accessibilityLabel(title)
            if let hint { Text(hint).font(.caption2).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct NativeStatisticalListField: View {
    var title: String
    @Binding var source: String
    var workspace: WorkspaceDocument
    var allowsTableColumn: Bool
    init(_ title: String, source: Binding<String>, workspace: WorkspaceDocument, allowsTableColumn: Bool = true) {
        self.title = title; self._source = source; self.workspace = workspace; self.allowsTableColumn = allowsTableColumn
    }
    private var tables: [MathBlock] { workspace.blocks.filter { $0.enabled && $0.kind == .table && $0.table != nil } }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if allowsTableColumn, !tables.isEmpty {
                    Menu("复制表格列") {
                        ForEach(Array(tables.enumerated()), id: \.element.id) { index, block in
                            if let table = block.table {
                                Menu(block.title.isEmpty ? "表格 \(index + 1)" : block.title) {
                                    ForEach(Array(table.columns.enumerated()), id: \.offset) { column, name in
                                        Button(name.isEmpty ? "第 \(column + 1) 列" : name) {
                                            source = "[" + table.rows.map { "(" + $0[column] + ")" }.joined(separator: ",") + "]"
                                        }
                                        .disabled((try? table.numericColumn(column)) == nil)
                                    }
                                }
                            }
                        }
                    }.controlSize(.small)
                }
            }
            TextField(title, text: $source, axis: .vertical)
                .lineLimit(2...6).font(.system(.body, design: .monospaced)).textFieldStyle(.roundedBorder)
                .accessibilityLabel(title)
            if allowsTableColumn {
                Text("可输入 [1,2,3]、列表表达式或文档中的数值列名。复制表格列会保留此刻的数据快照。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
#endif
