#if os(macOS)
import SwiftUI
import AxiomAutomation
import AxiomDocument
import AxiomMath

struct MathToolsView: View {
    @Environment(\.dismiss) private var dismiss
    var workspace: WorkspaceDocument
    var initialExpression: String
    var insertExpression: (String) -> Void
    var insertBlocks: (NativeODEInsertion) throws -> Void
    @State private var operation = "evaluate"
    @State private var expression = ""
    @State private var variable = "x"
    @State private var lower = ""
    @State private var upper = ""
    @State private var point = "0"
    @State private var limitSide = "both"
    @State private var calculusAbsoluteTolerance = "1e-9"
    @State private var calculusRelativeTolerance = "1e-9"
    @State private var order = 5
    @State private var seriesStart = "1"
    @State private var seriesTermBudget = 512
    @State private var seriesTolerance = "1e-10"
    @State private var method = "rref"
    @State private var parameterDrafts = MathToolParameterDrafts()
    @State private var systemInput = EquationSystemInputMode.form
    @State private var systemDraft = EquationSystemDraft()
    @State private var detectedSystemUnknowns: [String] = []
    @State private var systemDetectionError: String?
    @State private var systemDetectionTask: Task<Void, Never>?
    @State private var systemDetectionToken = UUID()
    @State private var result: JSONValue?
    @State private var resultRequest: AutomationRequest?
    @State private var derivationUnavailableReason: String?
    @State private var error: String?
    @State private var computing = false
    @State private var showJSON = false
    @State private var showDerivation = true
    @State private var odeInput = "scalar"
    @State private var calculationTask: Task<Void, Never>?
    @State private var resultGate = MathToolResultGate<NativeMathToolInputSnapshot>()
    @State private var statisticsInput = NativeStatisticalInputMode.form
    @State private var distributionInput = NativeStatisticalInputMode.form
    @State private var statisticsDraft = NativeStatisticsDraft()
    @State private var distributionDraft = NativeDistributionDraft()
    @AppStorage("showBilingualTerms") private var bilingual = true

    private let tasks: [(String, String)] = [
        ("evaluate", "计算"), ("simplify", "化简"), ("expand", "展开"), ("factor", "因式分解"),
        ("differentiate", "求导 / Derivative"), ("integrate", "积分 / Integral"),
        ("solve", "求解方程"), ("solve.system", "求解方程组"), ("limit", "极限 / Limit"), ("series", "Taylor 展开"), ("series.analyze", "无穷级数 / Series"),
        ("ode", "常微分方程"), ("matrix", "矩阵与线性代数"), ("statistics", "统计与假设检验"),
        ("distribution", "概率分布"), ("regression.fit", "回归表达式"), ("regression", "数据回归拟合"), ("convert", "单位换算"),
        ("natural", "自然语言"), ("natural.interpret", "自然语言指令预览")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("数学工具").font(.title2)
                Spacer()
                if computing { Button("取消计算") { cancelCalculation() } }
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker("运算", selection: $operation) {
                ForEach(tasks, id: \.0) { Text($0.1).tag($0.0) }
            }.disabled(computing)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if operation == "ode" {
                        Picker("方程形式", selection: $odeInput) {
                            Text("单个方程 dy/dx").tag("scalar")
                            Text("一阶方程组").tag("system")
                        }.pickerStyle(.segmented)
                    }
                    if usesExpression {
                        if operation.hasPrefix("natural") {
                            TextEditor(text: $expression).frame(minHeight: 72, maxHeight: 140).accessibilityLabel("自然语言数学指令")
                        } else {
                            FormulaEditor(source: $expression, knownFunctions: WorkspaceEvaluator.functionNames(in: workspace),
                          customFunctions: WorkspaceEvaluator.customFunctionNames(in: workspace))
                        }
                        if operation.hasPrefix("natural") {
                            Text("可以输入“对 t^3 关于 t 求导”或“integrate x^2 from 0 to 1”。指令预览会显示解析结果，便于修改后计算。")
                                .font(.caption).foregroundStyle(.secondary)
                            if workspace.mode == .professional && workspace.settings.precision > 15 {
                                Text("标量计算保留 \(workspace.settings.precision) 位小数。积分和求解使用各自的算法，请查看结果中的精确解、容差或误差估计。")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .accessibilityIdentifier("workspace.natural.precision")
                            }
                        }
                        if operation == "regression.fit" {
                            Text("例如 y1 ~ m*x1+b；x1、y1 可来自文档中的列表或表格列。也可直接写入观测列表。仅已收敛且可识别的拟合会发布参数。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if ["factor", "differentiate", "integrate", "solve", "limit", "series", "ode", "natural", "natural.interpret"].contains(operation) {
                        HStack {
                            TextField("变量", text: $variable).frame(width: 130)
                            if operation == "limit" || operation == "series" { TextField("展开点／趋近点", text: $point).frame(width: 180) }
                            if operation == "series" { Stepper("阶数 \(order)", value: $order, in: 0...20) }
                        }.textFieldStyle(.roundedBorder)
                    }
                    if operation == "limit" {
                        Picker("趋近方向", selection: $limitSide) {
                            Text("两侧").tag("both"); Text("左侧").tag("left"); Text("右侧").tag("right")
                        }.pickerStyle(.segmented)
                        Text("趋近点支持有限表达式与 +∞ / −∞。代数结论与数值迹象会分别标明。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if operation == "series.analyze" {
                        HStack {
                            TextField("下标变量", text: $variable)
                            TextField("起始下标", text: $seriesStart)
                            TextField("绝对误差目标", text: $seriesTolerance)
                        }.textFieldStyle(.roundedBorder)
                        Stepper("最多计算 \(seriesTermBudget) 项", value: $seriesTermBudget, in: 1...10_000)
                        Text("表达式表示第 n 项，例如 1/2^n 或 (-1)^(n-1)/n。结果会分别显示收敛依据、有限部分和及可证的余项界。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if operation == "limit" || (operation == "integrate" && (!lower.isEmpty || !upper.isEmpty)) {
                        HStack {
                            TextField("绝对误差目标", text: $calculusAbsoluteTolerance)
                            TextField("相对误差目标", text: $calculusRelativeTolerance)
                        }.textFieldStyle(.roundedBorder)
                    }
                    if ["differentiate", "simplify", "expand", "factor", "solve"].contains(operation), workspace.mode == .learning {
                        Toggle("显示内核生成的逐步推导", isOn: $showDerivation)
                        if operation == "solve", showDerivation {
                            Text("优先显示内核生成的逐步推导。当前方程暂无已验证推导时，仍显示求解结果和完备性说明。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if ["integrate", "solve", "ode"].contains(operation) {
                        HStack {
                            TextField(operation == "ode" ? "初始 x" : "下限", text: $lower)
                            TextField(operation == "ode" ? "目标 x" : "上限", text: $upper)
                        }.textFieldStyle(.roundedBorder)
                        Text(operation == "integrate" ? "上下限均留空时计算不定积分。定积分支持 +∞ / −∞ 和端点奇点；内部奇点可在参数中用 breakpoints 明确分隔。" : operation == "solve" ? "数值搜索区间默认 −100 到 100；结果会注明是否证明完备。" : odeInput == "system" ? "在参数中填写 expressions、stateNames 和 initialState。每个表达式对应一个状态分量的导数。" : "在参数中填写 y0（初始 y），表达式表示 dy/dx；默认使用自适应步长。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if operation == "matrix" {
                        Picker("矩阵运算", selection: $method) {
                            ForEach(matrixMethods, id: \.0) { Text($0.1).tag($0.0) }
                        }
                        Text("使用 matrix([[1,2],[3,4]]) 或矩阵变量输入。可精确执行的运算保留有理数；数值分解会明确标注所用精度。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if operation == "statistics" { statisticsInputs }
                    if operation == "distribution" { distributionInputs }
                    if operation == "solve.system" { equationSystemInputs }
                    if ["matrix", "regression", "regression.fit", "convert", "ode", "integrate", "limit", "series.analyze"].contains(operation) {
                        DisclosureGroup("其他参数") {
                            Text(parameterHelp).font(.caption).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            TextEditor(text: parameterBinding(for: operation)).font(.system(.body, design: .monospaced))
                                .frame(minHeight: 100, maxHeight: 200)
                                .accessibilityLabel("运算参数 JSON")
                        }
                    }
                    HStack {
                        Button("计算", systemImage: "equal.circle") { calculate() }
                            .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
                            .disabled(computing)
                        if computing { ProgressView().controlSize(.small) }
                        Spacer()
                        if let result, let value = insertable(result) {
                            Button(regressionResult == nil ? "将结果插入文档" : "将回归模型插入文档", systemImage: "plus") {
                                guard resultGate.canInsert(for: inputSnapshot) else { return }
                                insertExpression(value)
                            }.disabled(!resultGate.canInsert(for: inputSnapshot))
                        }
                    }
                    if let error { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red).textSelection(.enabled) }
                    if let result {
                        Divider()
                        HStack {
                            Text(resultGate.canInsert(for: inputSnapshot) ? "计算结果" : "上次计算结果（输入已更改，请重新计算）").font(.headline)
                            Spacer()
                            Toggle("结构化数据", isOn: $showJSON).toggleStyle(.button).controlSize(.small)
                        }
                        if let derivationUnavailableReason {
                            Label("此方程暂无已验证的逐步推导。以下显示求解结果。\n原因：" + derivationUnavailableReason,
                                  systemImage: "info.circle")
                                .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        if showJSON {
                            Text((try? result.json(pretty: true)) ?? "").font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        } else if let derivation { DerivationResultView(derivation: derivation, bilingual: bilingual) }
                        else if let equationDerivation { EquationDerivationResultView(derivation: equationDerivation, bilingual: bilingual) }
                        else if let resultRequest, ["statistics", "distribution"].contains(resultRequest.operation) {
                            NativeStatisticalResultView(value: result, request: resultRequest, precision: min(15, workspace.effectivePrecision))
                        }
                        else if let fit = regressionResult { NativeRegressionResultView(fit: fit, precision: workspace.effectivePrecision) }
                        else if let resultRequest, ["limit.analyze", "integrate.improper"].contains(resultRequest.operation) {
                            NativeCalculusResultView(result: result, operation: resultRequest.operation, precision: workspace.effectivePrecision)
                        }
                        else if let resultRequest, resultRequest.operation == "ode" {
                            NativeODEResultView(value: result, request: resultRequest, workspace: workspace, insertBlocks: { blocks in
                                guard resultGate.canInsert(for: inputSnapshot) else {
                                    throw AutomationError.invalidArgument("输入已更改，请重新计算后插入。")
                                }
                                try insertBlocks(blocks)
                            }).disabled(!resultGate.canInsert(for: inputSnapshot))
                        }
                        else if resultRequest?.operation == "series.analyze" {
                            NativeSeriesResultView(value: result, customFunctions: WorkspaceEvaluator.customFunctionNames(in: workspace), precision: workspace.effectivePrecision)
                        }
                        else if resultRequest?.operation == "solve.system" { NativeEquationSystemResultView(value: result) }
                        else { StructuredResultView(value: result) }
                    }
                }
            }.disabled(computing)
        }
        .padding(24)
        .frame(width: 740, height: 700)
        .onAppear { expression = initialExpression }
        .onChange(of: operation) { oldValue, newValue in
            result = nil; resultRequest = nil; derivationUnavailableReason = nil; error = nil
            if newValue == "series.analyze" { variable = "n" }
            else if oldValue == "series.analyze", variable == "n" { variable = "x" }
            refreshSystemUnknowns()
        }
        .onChange(of: systemDraft.equations) { _, _ in refreshSystemUnknowns() }
        .onChange(of: inputSnapshot) { _, input in
            if resultGate.inputChanged(to: input), computing { cancelCalculation(showMessage: false) }
        }
        .onChange(of: workspace) { _, _ in
            if computing || result != nil {
                cancelCalculation(showMessage: false)
                result = nil; resultRequest = nil; derivationUnavailableReason = nil
                error = "文档的计算上下文已改变，请重新计算。"
            }
            refreshSystemUnknowns()
        }
        .onDisappear {
            cancelCalculation(showMessage: false)
            systemDetectionToken = UUID()
            systemDetectionTask?.cancel()
        }
    }

    private var usesExpression: Bool { !["statistics", "distribution", "regression", "convert", "solve.system"].contains(operation) && !(operation == "ode" && odeInput == "system") }
    private var matrixMethods: [(String, String)] {
        [("rref", "简化行阶梯形"), ("rank", "秩"), ("determinant", "行列式"), ("inverse", "逆矩阵"), ("transpose", "转置"),
         ("trace", "迹"), ("eigen", "一般矩阵特征分解"), ("eigenSymmetric", "对称矩阵特征分解"),
         ("svd", "奇异值分解"), ("pseudoinverse", "Moore–Penrose 伪逆"),
         ("rows", "提取各行"), ("columns", "提取各列"),
         ("rowspace", "行空间基"), ("columnspace", "列空间基"),
         ("nullspace", "零空间基"), ("leftnullspace", "左零空间基"), ("solve", "线性方程组"),
         ("leastSquares", "最小二乘"), ("add", "加法"), ("subtract", "减法"), ("multiply", "乘法"),
         ("scale", "数乘"), ("power", "矩阵幂")]
    }
    private var statisticsInputs: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("输入方式", selection: $statisticsInput) {
                Text("参数表单").tag(NativeStatisticalInputMode.form)
                Text("JSON 参数").tag(NativeStatisticalInputMode.json)
            }.pickerStyle(.segmented)
            if statisticsInput == .form { NativeStatisticsForm(draft: $statisticsDraft, workspace: workspace) }
            else { statisticalJSONEditor(parameterBinding(for: "statistics"), form: .statistics(statisticsDraft)) }
        }
    }
    private var distributionInputs: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("输入方式", selection: $distributionInput) {
                Text("参数表单").tag(NativeStatisticalInputMode.form)
                Text("JSON 参数").tag(NativeStatisticalInputMode.json)
            }.pickerStyle(.segmented)
            if distributionInput == .form { NativeDistributionForm(draft: $distributionDraft, workspace: workspace) }
            else { statisticalJSONEditor(parameterBinding(for: "distribution"), form: .distribution(distributionDraft)) }
        }
    }
    private func parameterBinding(for operation: String) -> Binding<String> {
        Binding(get: { parameterDrafts[operation] }, set: { parameterDrafts[operation] = $0 })
    }
    private func equationSourceBinding(id: UUID) -> Binding<String> {
        // FormulaEditor retains this setter for local undo. Resolve the row
        // on every call instead of retaining a collection index across deletes.
        Binding(get: { systemDraft.equationSource(id: id) ?? "" },
                set: { _ = systemDraft.setEquationSource($0, id: id) })
    }
    private var inputSnapshot: NativeMathToolInputSnapshot {
        var fields = ["operation": operation]
        if usesExpression { fields["expression"] = expression }
        if ["factor", "differentiate", "integrate", "solve", "limit", "series", "series.analyze", "ode", "natural", "natural.interpret"].contains(operation) {
            fields["variable"] = variable
        }
        if ["integrate", "solve", "ode"].contains(operation) { fields["lower"] = lower; fields["upper"] = upper }
        if operation == "limit" || operation == "series" { fields["point"] = point }
        if operation == "limit" { fields["limitSide"] = limitSide }
        if operation == "limit" || (operation == "integrate" && (!lower.isEmpty || !upper.isEmpty)) {
            fields["absoluteTolerance"] = calculusAbsoluteTolerance
            fields["relativeTolerance"] = calculusRelativeTolerance
        }
        if operation == "series" { fields["order"] = String(order) }
        if operation == "series.analyze" {
            fields["seriesStart"] = seriesStart; fields["seriesTermBudget"] = String(seriesTermBudget); fields["seriesTolerance"] = seriesTolerance
        }
        if operation == "matrix" { fields["method"] = method }
        if operation == "ode" { fields["odeInput"] = odeInput }
        if workspace.mode == .learning, ["differentiate", "simplify", "expand", "factor", "solve"].contains(operation) {
            fields["showDerivation"] = String(showDerivation)
        }
        let system = operation == "solve.system" && systemInput == .form ? systemDraft : nil
        let statistics = operation == "statistics" && statisticsInput == .form ? statisticsDraft : nil
        let distribution = operation == "distribution" && distributionInput == .form ? distributionDraft : nil
        if MathToolParameterDrafts.acceptsParameters(operation), system == nil, statistics == nil, distribution == nil {
            fields["parameters"] = parameterDrafts[operation]
        }
        return NativeMathToolInputSnapshot(fields: fields, workspace: workspace, system: system,
                                          statistics: statistics, distribution: distribution)
    }
    private var equationSystemInputs: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("方程组输入方式", selection: $systemInput) {
                Text("逐行方程").tag(EquationSystemInputMode.form)
                Text("高级 JSON").tag(EquationSystemInputMode.json)
            }.pickerStyle(.segmented)
            if systemInput == .form {
                Text("每行输入一个方程，例如 x+y=1/3、x-y=1/5。没有等号的表达式按等于 0 求解；空白行不参与计算。")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(systemDraft.equations) { row in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("方程 \((systemDraft.equations.firstIndex { $0.id == row.id } ?? 0) + 1)").font(.headline)
                            Spacer()
                            Button("删除此方程", systemImage: "minus.circle") { systemDraft.removeEquation(id: row.id) }
                                .disabled(systemDraft.equations.count <= 1).controlSize(.small)
                        }
                        FormulaEditor(source: equationSourceBinding(id: row.id),
                                      knownFunctions: WorkspaceEvaluator.functionNames(in: workspace),
                                      customFunctions: WorkspaceEvaluator.customFunctionNames(in: workspace))
                    }
                }
                Button("添加方程", systemImage: "plus.circle") { systemDraft.addEquation() }
                    .disabled(systemDraft.equations.count >= 256)
                Toggle("自动识别未知数", isOn: $systemDraft.automaticallyDetectUnknowns)
                    .onChange(of: systemDraft.automaticallyDetectUnknowns) { _, automatic in
                        if !automatic, systemDraft.unknowns.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            systemDraft.unknowns = detectedSystemUnknowns.joined(separator: ", ")
                        }
                    }
                if systemDraft.automaticallyDetectUnknowns {
                    Text("未知数顺序：" + (detectedSystemUnknowns.isEmpty ? "请完成方程输入，或关闭自动识别后手动指定" : detectedSystemUnknowns.joined(separator: ", ")))
                        .font(.callout).textSelection(.enabled)
                    if let systemDetectionError { Text(systemDetectionError).font(.caption).foregroundStyle(.secondary) }
                } else {
                    TextField("未知数（逗号分隔，例如 x, y）", text: $systemDraft.unknowns).textFieldStyle(.roundedBorder)
                }
                Text("文档中的已定义参数不会自动列为未知数；关闭自动识别可以调整名称和顺序。")
                    .font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("非线性方程组初值（可选）") {
                    TextField("按未知数顺序输入，例如 1.8, 0.8", text: $systemDraft.initialValues).textFieldStyle(.roundedBorder)
                    Text("线性方程组无需初值。非线性求解仅检查一个局部数值候选，不保证唯一或找到全部解。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(parameterHelp).font(.caption).foregroundStyle(.secondary)
                Text("高级模式只读取本运算的 JSON 草稿。逐行输入保留，切回后可以继续编辑。")
                    .font(.caption).foregroundStyle(.secondary)
                TextEditor(text: parameterBinding(for: "solve.system")).font(.system(.body, design: .monospaced))
                    .frame(minHeight: 150, maxHeight: 250).accessibilityLabel("方程组参数 JSON")
                Button("用当前逐行输入生成 JSON") {
                    let draft = systemDraft
                    generateJSON(request: { try draft.request(in: $0) }, destination: parameterBinding(for: "solve.system"))
                }
            }
        }
    }
    private func refreshSystemUnknowns() {
        systemDetectionTask?.cancel()
        let token = UUID(), document = workspace, draft = systemDraft
        systemDetectionToken = token
        guard operation == "solve.system" else { return }
        detectedSystemUnknowns = []; systemDetectionError = nil
        systemDetectionTask = Task {
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            guard !Task.isCancelled, systemDetectionToken == token else { return }
            let worker = Task.detached(priority: .userInitiated) { Result { try draft.detectedUnknowns(in: document) } }
            let response = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, systemDetectionToken == token else { return }
            switch response {
            case .success(let names): detectedSystemUnknowns = names
            case .failure(let failure): systemDetectionError = failure.localizedDescription
            }
            systemDetectionTask = nil
        }
    }
    private func statisticalJSONEditor(_ source: Binding<String>, form: NativeStatisticalRequest) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(parameterHelp).font(.caption).foregroundStyle(.secondary)
            Text("JSON 模式直接使用下方参数。表单中的设置不会覆盖这些参数；计算仍使用当前文档的变量与随机种子上下文。")
                .font(.caption).foregroundStyle(.secondary)
            TextEditor(text: source).font(.system(.body, design: .monospaced))
                .frame(minHeight: 150, maxHeight: 250).accessibilityLabel("完整运算参数 JSON")
            Button("用当前表单生成 JSON") { generateStatisticalJSON(form, destination: source) }
        }
    }
    private var parameterHelp: String {
        switch operation {
        case "solve.system": return "JSON 对象：equations 为方程字符串数组，unknowns 为未知数名称数组。非线性系统还需 initial 初值数组。solutionSet 中的参数条件和原式守卫必须同时满足，仿射原点与基向量本身不代表完整解族。conditional 表示保留原定义域的条件集合，尚未完成域分类；其余结果区分完整解集、局部候选和未定状态。"
        case "matrix": return "JSON 对象：otherExpression 为第二个矩阵表达式，scalarExpression 为倍数表达式，rhsExpression 为右端向量表达式，exponent 为整数幂；rhs、other、scalar 也可直接填写数值数据。"
        case "statistics": return "JSON 对象：op 指定方法；data 为单样本列表，x、y 为双样本列表；均值检验可用 summary 或 summaryX/summaryY（count、mean、sd）替代对应列表。null 为零假设值；confidence 为置信水平；alternative 可选 twoSided、less、greater。z 检验汇总中的 sd 是已知总体标准差。"
        case "distribution": return "JSON 对象：name 选择 normal、t、chiSquare、uniform、binomial、poisson、geometric、exponential、gamma、beta、f 或 discrete；op 选择 pdf、pmf、cdf、quantile、probability、summary 或 sample，并填写分布参数。抽样默认采用文档种子；randomSeed 可填十进制 UInt64 字符串。"
        case "regression": return "JSON 对象：x、y 为数据列表，op 为 linear、polynomial 或 custom。多项式填 degree；自定义模型填 expression、parameters（参数名称）、initial（初值）。"
        case "regression.fit": return "可选参数：parameters 为拟合参数名数组，initial 为参数名到初值的对象，maxIterations 和 tolerance 控制非线性局部求解。列表、表格列和已定义函数取自当前文档。"
        case "limit": return "可选参数：maxIterations、maximumEvaluations 与 initialScale 控制数值采样预算和初始尺度。有限采样不会被标记为一般极限的证明。"
        case "integrate": return "定积分可用 breakpoints 指定内部奇点。maximumRefinements、maximumEvaluations、initialScale 与 useExtrapolation 控制计算。每个单侧分段独立检查收敛，不使用主值抵消。"
        case "series.analyze": return "可选 maximumExactDigits（16–10000）限制精确运算规模；observationWindow（2–256）控制近期项观察窗口。采样观察不替代收敛证明，浮点累计误差估计不替代余项界。"
        case "convert": return "JSON 对象：value 为数值，from 与 to 为单位名称。"
        default: return "JSON 对象：标量形式填写 y0；系统形式填写 expressions、stateNames、initialState，系统输入不会被上方的单个表达式覆盖。默认 method=dormandPrince54；absoluteTolerance、relativeTolerance 控制误差，events 可指定终止或记录事件。标量可显式选 method=rk4 与 steps 使用固定步长。"
        }
    }

    private func calculate() {
        calculationTask?.cancel()
        resultGate.invalidate()
        result = nil; resultRequest = nil; derivationUnavailableReason = nil; error = nil
        do {
            let form = currentStatisticalForm
            let systemForm = operation == "solve.system" && systemInput == .form ? systemDraft : nil
            var arguments = form == nil && systemForm == nil ? try parameterDrafts.arguments(for: operation) : [:]
            arguments["document"] = try .from(workspace)
            if ["evaluate", "natural", "natural.interpret"].contains(operation), workspace.mode == .professional, workspace.settings.precision > 15 {
                arguments["digits"] = .number(Double(workspace.settings.precision))
            }
            if operation == "ode" {
                arguments = try NativeMathToolRequests.odeArguments(arguments, scalarSource: expression, systemSelected: odeInput == "system")
                if arguments["expressions"] != nil { odeInput = "system" }
            } else if usesExpression { arguments[operation.hasPrefix("natural") ? "text" : "expression"] = .string(expression) }
            arguments["variable"] = .string(variable)
            if ["integrate", "solve", "ode"].contains(operation) {
                if !lower.isEmpty { arguments[operation == "ode" ? "x0" : "lower"] = operation == "integrate" ? try NativeMathToolRequests.calculusEndpoint(lower, workspace: workspace) : .number(try numeric(lower)) }
                if !upper.isEmpty { arguments["upper"] = operation == "integrate" ? try NativeMathToolRequests.calculusEndpoint(upper, workspace: workspace) : .number(try numeric(upper)) }
            }
            if operation == "limit" { arguments["point"] = try NativeMathToolRequests.calculusEndpoint(point, workspace: workspace); arguments["side"] = .string(limitSide) }
            if operation == "series" { arguments["point"] = .number(try numeric(point)) }
            if operation == "series" { arguments["order"] = .number(Double(order)) }
            if operation == "series.analyze" {
                arguments["index"] = .string(variable)
                arguments["from"] = .number(try NativeStatisticalValues(workspace: workspace).integer(seriesStart, label: "起始下标", range: -1_000_000_000...1_000_000_000))
                arguments["maximumTerms"] = .number(Double(seriesTermBudget))
                arguments["absoluteTolerance"] = .number(try numeric(seriesTolerance))
            }
            if operation == "matrix" {
                // The shared adapter chooses exact or numerical algorithms. Keep
                // the original expression so rational entries never pass through Double here.
                arguments["op"] = .string(method)
            }
            var requestedOperation = operation
            if operation == "limit" { requestedOperation = "limit.analyze" }
            if operation == "integrate", arguments["lower"] != nil || arguments["upper"] != nil { requestedOperation = "integrate.improper" }
            if ["limit.analyze", "integrate.improper"].contains(requestedOperation) {
                arguments["absoluteTolerance"] = .number(try numeric(calculusAbsoluteTolerance))
                arguments["relativeTolerance"] = .number(try numeric(calculusRelativeTolerance))
            }
            if workspace.mode == .learning, showDerivation {
                if operation == "differentiate" { requestedOperation = "explain.differentiate" }
                if ["simplify", "expand", "factor"].contains(operation) { requestedOperation = "explain.algebra"; arguments["op"] = .string(operation) }
                if operation == "solve" { requestedOperation = "explain.solve" }
            }
            let request = AutomationRequest(operation: requestedOperation, arguments: arguments)
            let document = workspace
            let token = resultGate.begin(for: inputSnapshot)
            computing = true; error = nil; result = nil; resultRequest = nil; derivationUnavailableReason = nil
            calculationTask = Task {
                let worker = Task.detached(priority: .userInitiated) {
                    Result {
                        let prepared = try form?.request(in: document) ?? systemForm?.request(in: document) ?? request
                        return try NativeMathToolRequests.execute(prepared)
                    }
                }
                let response = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, resultGate.isCurrent(token) else { return }
                guard workspace == document else { error = "文档的计算上下文已改变，请重新计算。"; computing = false; calculationTask = nil; return }
                switch response {
                case .success(let response):
                    guard resultGate.complete(token, currentInput: inputSnapshot) else { return }
                    result = response.value
                    resultRequest = response.request
                    derivationUnavailableReason = response.derivationUnavailableReason
                case .failure(let failure):
                    resultGate.invalidate()
                    error = failure.localizedDescription
                }
                computing = false
                calculationTask = nil
            }
        } catch {
            resultGate.invalidate()
            computing = false; calculationTask = nil
            self.error = error.localizedDescription
        }
    }

    private var currentStatisticalForm: NativeStatisticalRequest? {
        if operation == "statistics", statisticsInput == .form { return .statistics(statisticsDraft) }
        if operation == "distribution", distributionInput == .form { return .distribution(distributionDraft) }
        return nil
    }

    private func generateStatisticalJSON(_ form: NativeStatisticalRequest, destination: Binding<String>) {
        generateJSON(request: { try form.request(in: $0) }, destination: destination)
    }

    private func generateJSON(request: @escaping @Sendable (WorkspaceDocument) throws -> AutomationRequest, destination: Binding<String>) {
        calculationTask?.cancel()
        let token = resultGate.begin(for: inputSnapshot), document = workspace
        computing = true; error = nil
        calculationTask = Task {
            let worker = Task.detached(priority: .userInitiated) {
                Result {
                    let prepared = try request(document)
                    return try JSONValue.object(prepared.arguments.filter { $0.key != "document" }).json(pretty: true)
                }
            }
            let response = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, resultGate.isCurrent(token) else { return }
            guard workspace == document else { error = "文档的计算上下文已改变，请重新生成参数。"; computing = false; calculationTask = nil; return }
            guard resultGate.complete(token, currentInput: inputSnapshot, allowsInsertion: false) else { return }
            switch response { case .success(let json): destination.wrappedValue = json; case .failure(let failure): error = failure.localizedDescription }
            computing = false; calculationTask = nil
        }
    }

    private func cancelCalculation(showMessage: Bool = true) {
        let wasComputing = computing
        resultGate.invalidate()
        calculationTask?.cancel()
        calculationTask = nil
        computing = false
        if showMessage, wasComputing { error = "计算请求已取消。" }
    }

    private func numeric(_ source: String) throws -> Double {
        try WorkspaceEvaluator.makeEngine(workspace).0.evaluateReal(source)
    }
    private func insertable(_ value: JSONValue) -> String? {
        if let fit = regressionResult { return fit.isPublishable ? fit.specification.source : nil }
        if resultRequest?.operation == "series.analyze" {
            return (try? value["exactSum"].decode(MathExpression.self))?.description
        }
        if let operation = resultRequest?.operation, ["limit.analyze", "integrate.improper"].contains(operation) {
            guard value["converged"].boolValue == true else { return nil }
            if value["classification"].stringValue == "finite", let exact = value["exactValue"].stringValue { return exact }
            guard let number = value["value"].numberValue, number.isFinite else { return nil }
            return String(number)
        }
        if let values = value.arrayValue, values.allSatisfy({ $0.numberValue != nil }) { return try? value.json() }
        return derivation?.result.description ?? value["expression"].stringValue ?? value["text"].stringValue ?? value["decimal"].stringValue ?? value.numberValue.map { String($0) }
    }
    private var regressionResult: MathRegressionFit? {
        guard resultRequest?.operation == "regression.fit", let result else { return nil }
        return try? result.decode(MathRegressionFit.self)
    }
    private var derivation: SymbolicDerivation? {
        guard let result, result["steps"].arrayValue != nil else { return nil }
        return try? result.decode(SymbolicDerivation.self)
    }
    private var equationDerivation: EquationDerivation? {
        guard let result, result["solution"].objectValue != nil else { return nil }
        return try? result.decode(EquationDerivation.self)
    }
}

private struct NativeEquationSystemResultView: View {
    let value: JSONValue

    var body: some View {
        let presentation = EquationSystemResultPresentation(value)
        VStack(alignment: .leading, spacing: 12) {
            Text(presentation.title).font(.title3)
            if !presentation.solution.isEmpty {
                Text(presentation.solutionLabel).font(.headline)
                ForEach(presentation.solution, id: \.self) { Text($0).font(.system(.body, design: .serif)).textSelection(.enabled) }
            }
            if !presentation.residuals.isEmpty {
                Text("原方程代回验算").font(.headline)
                ForEach(presentation.residuals, id: \.self) { Text($0).font(.callout).textSelection(.enabled) }
                if value["exact"].boolValue != true {
                    Text("数值残差需结合容差判断；小残差不能证明解的唯一性或解集完备。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let reduced = presentation.reducedMatrix {
                DisclosureGroup("消元后的增广矩阵") {
                    Text(reduced).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    Text("显示内核返回的最终简化行阶梯形；此运算尚未提供逐行变换记录。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if value["status"].stringValue == "infinite", value["solutionSet"] == .null {
                Text(presentation.complete ? "全部解由特解与下方零空间基向量的任意线性组合组成。"
                     : "以下为数值消元给出的候选特解与零空间基向量，尚未证明完整解集。")
                    .font(.callout)
                StructuredResultView(value: .object(["nullspaceBasis": value["nullspaceBasis"]]))
            }
            if value["solutionSet"] != .null {
                Text("下方解集包含原定义域约束。仿射原点和基向量必须与所有条件、守卫一同使用。")
                    .font(.callout)
                StructuredResultView(value: .object(["solutionSet": value["solutionSet"]]))
            }
            DisclosureGroup("算法与完整结果") { StructuredResultView(value: value) }
        }
    }
}

private struct DerivationResultView: View {
    var derivation: SymbolicDerivation
    var bilingual: Bool
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            Text(derivation.result.description).font(.system(.title3, design: .serif)).textSelection(.enabled)
            VerifiedDerivationStepsView(steps: derivation.steps, domainNotes: derivation.domainNotes, bilingual: bilingual)
        }
    }
}

private struct EquationDerivationResultView: View {
    var derivation: EquationDerivation
    var bilingual: Bool
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            Text("原方程：" + derivation.source).font(.system(.title3, design: .serif)).textSelection(.enabled)
            if let solution = try? JSONValue.from(derivation.solution) { StructuredResultView(value: solution) }
            VerifiedDerivationStepsView(steps: derivation.steps, domainNotes: derivation.domainNotes, bilingual: bilingual)
        }
    }
}

private struct VerifiedDerivationStepsView: View {
    var steps: [DerivationStep]
    var domainNotes: [String]
    var bilingual: Bool
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(index + 1). \(ruleName(step.rule))").font(.headline)
                    Text(step.expression + "  →  " + step.result)
                        .font(.system(.body, design: .serif)).textSelection(.enabled)
                    Text(step.explanationChinese)
                    if bilingual { Text(step.explanationEnglish).foregroundStyle(.secondary) }
                }.font(.callout)
            }
            if !domainNotes.isEmpty {
                Divider()
                Text("适用条件").font(.headline)
                ForEach(Array(domainNotes.enumerated()), id: \.offset) { _, note in Text(note).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
    private func ruleName(_ rule: String) -> String {
        LearningReference.ruleTitle(rule, bilingual: bilingual)
    }
}

struct StructuredResultView: View {
    var value: JSONValue
    var depth = 0
    var body: some View {
        Group {
            switch value {
            case .object(let values):
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(values.keys.filter { $0 != "ast" }.sorted(), id: \.self) { key in
                        if let value = values[key] {
                            HStack(alignment: .top, spacing: 18) {
                                Text(label(key)).fontWeight(.medium).foregroundStyle(.secondary).frame(width: 125, alignment: .leading)
                                AnyView(StructuredResultView(value: value, depth: depth + 1)).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            case .array(let values):
                if values.allSatisfy({ $0.numberValue != nil || $0.stringValue != nil }) {
                    Text(values.map(scalar).joined(separator: ", ")).textSelection(.enabled)
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(values.prefix(200).enumerated()), id: \.offset) { item in
                            AnyView(StructuredResultView(value: item.element, depth: depth + 1))
                        }
                        if values.count > 200 { Text("共 \(values.count) 项；结构化数据视图可读取全部结果。 ").font(.caption).foregroundStyle(.secondary) }
                    }
                }
            default: Text(scalar(value)).textSelection(.enabled)
            }
        }
    }
    private func scalar(_ value: JSONValue) -> String {
        switch value {
        case .string(let text): return text
        case .number(let number): return AxiomFormatting.number(number, digits: 15)
        case .bool(let flag): return flag ? "是" : "否"
        case .null: return "无"
        default: return (try? value.json()) ?? ""
        }
    }
    private func label(_ key: String) -> String {
        ["expression":"表达式", "text":"结果", "value":"数值", "exact":"精确值", "roots":"实数解", "exactRoots":"精确解", "status":"求解状态", "excludedPoints":"排除点", "notes":"说明", "isComplete":"解集完备", "estimatedError":"误差估计", "evaluations":"函数计算次数", "method":"方法", "converged":"已收敛", "mean":"均值", "median":"中位数", "count":"样本数", "sampleVariance":"样本方差", "populationVariance":"总体方差", "pValue":"p 值", "statistic":"统计量", "degreesOfFreedom":"自由度", "confidenceInterval":"置信区间", "lower":"下界", "upper":"上界", "coefficients":"系数", "rSquared":"R²", "residuals":"残差", "integrationConstant":"积分常数", "solutionSet":"含定义域约束的解集", "affineOrigin":"仿射候选原点（未断言为解）", "basis":"仿射候选基向量", "parameters":"自由参数", "parameterization":"参数化", "domainConditions":"原定义域必要条件", "parameterConditions":"参数必要条件", "parameterGuards":"原式参数守卫", "parameterPredicates":"原方程参数谓词", "domainClassification":"定义域分类", "domainClassificationComplete":"定义域分类完成", "isExactCharacterization":"集合的精确条件表示", "guardSemantics":"守卫求值约定", "domainFailure":"原定义域排除原因", "rejectedAffineCandidate":"被原定义域排除的候选"][key] ?? key
    }
}
#endif
