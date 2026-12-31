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
    @State private var extraParameters = "{}"
    @State private var result: JSONValue?
    @State private var resultRequest: AutomationRequest?
    @State private var derivationUnavailableReason: String?
    @State private var error: String?
    @State private var computing = false
    @State private var showJSON = false
    @State private var showDerivation = true
    @State private var odeInput = "scalar"
    @State private var calculationTask: Task<Void, Never>?
    @State private var calculationToken = UUID()
    @State private var statisticsInput = NativeStatisticalInputMode.form
    @State private var distributionInput = NativeStatisticalInputMode.form
    @State private var statisticsDraft = NativeStatisticsDraft()
    @State private var distributionDraft = NativeDistributionDraft()
    @State private var statisticsJSON = "{}"
    @State private var distributionJSON = "{}"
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
                    if ["matrix", "regression", "regression.fit", "convert", "ode", "solve.system", "integrate", "limit", "series.analyze"].contains(operation) {
                        DisclosureGroup("其他参数") {
                            Text(parameterHelp).font(.caption).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            TextEditor(text: $extraParameters).font(.system(.body, design: .monospaced))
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
                            Button(regressionResult == nil ? "将结果插入文档" : "将回归模型插入文档", systemImage: "plus") { insertExpression(value) }
                        }
                    }
                    if let error { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red).textSelection(.enabled) }
                    if let result {
                        Divider()
                        HStack {
                            Text("上次计算结果").font(.headline)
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
                            NativeStatisticalResultView(value: result, request: resultRequest, precision: min(15, workspace.settings.precision))
                        }
                        else if let fit = regressionResult { NativeRegressionResultView(fit: fit, precision: workspace.settings.precision) }
                        else if let resultRequest, ["limit.analyze", "integrate.improper"].contains(resultRequest.operation) {
                            NativeCalculusResultView(result: result, operation: resultRequest.operation, precision: workspace.settings.precision)
                        }
                        else if let resultRequest, resultRequest.operation == "ode" {
                            NativeODEResultView(value: result, request: resultRequest, workspace: workspace, insertBlocks: insertBlocks)
                        }
                        else if resultRequest?.operation == "series.analyze" {
                            NativeSeriesResultView(value: result, customFunctions: WorkspaceEvaluator.customFunctionNames(in: workspace), precision: workspace.settings.precision)
                        }
                        else { StructuredResultView(value: result) }
                    }
                }
            }.disabled(computing)
        }
        .padding(24)
        .frame(width: 740, height: 700)
        .onAppear { expression = initialExpression }
        .onChange(of: operation) { oldValue, newValue in
            method = "rref"
            result = nil; resultRequest = nil; derivationUnavailableReason = nil; error = nil
            if newValue == "series.analyze" { variable = "n" }
            else if oldValue == "series.analyze", variable == "n" { variable = "x" }
        }
        .onDisappear { cancelCalculation(showMessage: false) }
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
            else { statisticalJSONEditor($statisticsJSON, form: .statistics(statisticsDraft)) }
        }
    }
    private var distributionInputs: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("输入方式", selection: $distributionInput) {
                Text("参数表单").tag(NativeStatisticalInputMode.form)
                Text("JSON 参数").tag(NativeStatisticalInputMode.json)
            }.pickerStyle(.segmented)
            if distributionInput == .form { NativeDistributionForm(draft: $distributionDraft, workspace: workspace) }
            else { statisticalJSONEditor($distributionJSON, form: .distribution(distributionDraft)) }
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
        do {
            let form = currentStatisticalForm
            let parameterSource = operation == "statistics" ? statisticsJSON : operation == "distribution" ? distributionJSON : extraParameters
            var arguments = form == nil ? try JSONDecoder().decode([String: JSONValue].self, from: Data(parameterSource.utf8)) : [:]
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
            calculationTask?.cancel()
            let token = UUID(), document = workspace
            calculationToken = token
            computing = true; error = nil; result = nil; resultRequest = nil; derivationUnavailableReason = nil
            calculationTask = Task {
                let worker = Task.detached(priority: .userInitiated) {
                    Result {
                        let prepared = try form?.request(in: document) ?? request
                        return try NativeMathToolRequests.execute(prepared)
                    }
                }
                let response = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, calculationToken == token else { return }
                guard workspace.revision == document.revision else { error = "文档的计算上下文已改变，请重新计算。"; computing = false; calculationTask = nil; return }
                switch response {
                case .success(let response):
                    result = response.value
                    resultRequest = response.request
                    derivationUnavailableReason = response.derivationUnavailableReason
                case .failure(let failure): error = failure.localizedDescription
                }
                computing = false
                calculationTask = nil
            }
        } catch { self.error = error.localizedDescription }
    }

    private var currentStatisticalForm: NativeStatisticalRequest? {
        if operation == "statistics", statisticsInput == .form { return .statistics(statisticsDraft) }
        if operation == "distribution", distributionInput == .form { return .distribution(distributionDraft) }
        return nil
    }

    private func generateStatisticalJSON(_ form: NativeStatisticalRequest, destination: Binding<String>) {
        calculationTask?.cancel()
        let token = UUID(), document = workspace
        calculationToken = token; computing = true; error = nil
        calculationTask = Task {
            let worker = Task.detached(priority: .userInitiated) {
                Result {
                    let prepared = try form.request(in: document)
                    return try JSONValue.object(prepared.arguments.filter { $0.key != "document" }).json(pretty: true)
                }
            }
            let response = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, calculationToken == token else { return }
            guard workspace.revision == document.revision else { error = "文档的计算上下文已改变，请重新生成参数。"; computing = false; calculationTask = nil; return }
            switch response { case .success(let json): destination.wrappedValue = json; case .failure(let failure): error = failure.localizedDescription }
            computing = false; calculationTask = nil
        }
    }

    private func cancelCalculation(showMessage: Bool = true) {
        let wasComputing = computing
        calculationToken = UUID()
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
        func title(_ chinese: String, _ english: String) -> String {
            bilingual ? chinese + " / " + english : chinese
        }
        if rule.hasPrefix("chain-") { return "链式法则 · " + String(rule.dropFirst(6)) }
        if rule.hasPrefix("builtin-") {
            return title("标准函数求导", "Differentiating a standard function") + " · " + String(rule.dropFirst(8))
        }
        return ["constant": "常数求导", "variable": "自变量求导", "constant-parameter": "常数参数", "constant-factor": "常数因子", "sum-difference": "和差法则", "product": "乘积法则", "quotient": "商法则", "variable-power": "对数求导", "power-chain": "幂函数与链式法则", "list": "逐项求导", "piecewise-interior": "分段内部求导", "equal-subtraction": "等式两边同减", "collect-polynomial-terms": "合并同次幂", "identity": "恒等式", "contradiction": "矛盾等式", "isolate-linear-term": "分离一次项", "divide-nonzero-coefficient": "除以非零系数", "complete-square": "配方法", "negative-discriminant": "负判别式", "double-root": "重根", "both-square-root-signs": "保留正负平方根", "original-domain-and-interval-check": "原式与区间检验", "distributive-law": "分配律", "finite-integer-power": "非负整数幂展开", "exact-algebraic-identity": "精确代数恒等式", "factor-theorem-and-synthetic-division": "因式定理与综合除法",
                "empty-original-domain": "原定义域为空",
                "collect-rational-terms": "整理有理式",
                "clear-nonzero-denominator": "清除非零分母",
                "divide-domain-excluded-factor": "除去定义域排除因式",
                "zero-product-branches": "零积法则与解分支",
                "discard-nonzero-remainder": "排除非零常数余式",
                "unresolved-polynomial-remainder": "未解决的多项式余式",
                "square-free-distinct-roots": "去重因子并保留不同实根",
                "retained-domain": title("保留原式定义域", "Original domain retained"),
                "prime-chain": title("导函数的链式法则", "Chain rule for derivative functions"),
                "piecewise-constant": title("分段常量求导", "Differentiating piecewise constants"),
                "native-exact-polynomial-factorization": title("经验证的精确因式分解恒等式", "Verified exact factorization identity"),
                "zero-product-factor-branches": title("零积法则与因式分支", "Zero-product rule and factor branches")][rule] ?? rule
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
