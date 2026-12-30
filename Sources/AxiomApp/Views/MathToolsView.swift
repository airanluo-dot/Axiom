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
    @State private var operation = "evaluate"
    @State private var expression = ""
    @State private var variable = "x"
    @State private var lower = ""
    @State private var upper = ""
    @State private var point = "0"
    @State private var order = 5
    @State private var method = "rref"
    @State private var data = ""
    @State private var extraParameters = "{}"
    @State private var result: JSONValue?
    @State private var error: String?
    @State private var computing = false
    @State private var showJSON = false
    @State private var showDerivation = true
    @AppStorage("showBilingualTerms") private var bilingual = true

    private let tasks: [(String, String)] = [
        ("evaluate", "计算"), ("simplify", "化简"), ("expand", "展开"), ("factor", "因式分解"),
        ("differentiate", "求导 / Derivative"), ("integrate", "积分 / Integral"),
        ("solve", "求解方程"), ("limit", "极限 / Limit"), ("series", "Taylor 展开"),
        ("ode", "常微分方程"), ("matrix", "矩阵与线性代数"), ("statistics", "统计与假设检验"),
        ("distribution", "概率分布"), ("regression", "回归拟合"), ("convert", "单位换算"),
        ("natural", "自然语言")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("数学工具").font(.title2)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker("运算", selection: $operation) {
                ForEach(tasks, id: \.0) { Text($0.1).tag($0.0) }
            }.disabled(computing)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if usesExpression {
                        FormulaEditor(source: $expression)
                        if operation == "natural" { Text("例如：求导 x^3，或 integrate x^2。解释器只接受可确定解析的指令。")
                            .font(.caption).foregroundStyle(.secondary) }
                    }
                    if ["factor", "differentiate", "integrate", "solve", "limit", "series"].contains(operation) {
                        HStack {
                            TextField("变量", text: $variable).frame(width: 130)
                            if operation == "limit" || operation == "series" { TextField("展开点／趋近点", text: $point).frame(width: 180) }
                            if operation == "series" { Stepper("阶数 \(order)", value: $order, in: 0...20) }
                        }.textFieldStyle(.roundedBorder)
                    }
                    if operation == "differentiate", workspace.mode == .learning {
                        Toggle("显示内核生成的逐步推导", isOn: $showDerivation)
                    }
                    if ["integrate", "solve", "ode"].contains(operation) {
                        HStack {
                            TextField(operation == "ode" ? "初始 x" : "下限", text: $lower)
                            TextField(operation == "ode" ? "目标 x" : "上限", text: $upper)
                        }.textFieldStyle(.roundedBorder)
                        Text(operation == "integrate" ? "上下限均留空时计算不定积分。" : operation == "solve" ? "数值搜索区间默认 −100 到 100；结果会注明是否证明完备。" : "在其他参数中填写 y0（初始 y），表达式表示 dy/dx。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if operation == "matrix" {
                        Picker("矩阵运算", selection: $method) {
                            ForEach(matrixMethods, id: \.0) { Text($0.1).tag($0.0) }
                        }
                        Text("使用嵌套列表输入矩阵。对称矩阵可求特征分解；线性方程在其他参数中指定 rhs。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if operation == "statistics" {
                        Picker("统计方法", selection: $method) {
                            ForEach(statisticsMethods, id: \.0) { Text($0.1).tag($0.0) }
                        }
                        TextField("数据列表，例如 [1,2,3]", text: $data, axis: .vertical)
                            .font(.system(.body, design: .monospaced)).textFieldStyle(.roundedBorder)
                    }
                    if ["matrix", "statistics", "distribution", "regression", "convert", "ode"].contains(operation) {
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
                            Button("将结果插入文档", systemImage: "plus") { insertExpression(value) }
                        }
                    }
                    if let error { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red).textSelection(.enabled) }
                    if let result {
                        Divider()
                        HStack {
                            Text("结果").font(.headline)
                            Spacer()
                            Toggle("结构化数据", isOn: $showJSON).toggleStyle(.button).controlSize(.small)
                        }
                        if showJSON {
                            Text((try? result.json(pretty: true)) ?? "").font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        } else if let derivation { DerivationResultView(derivation: derivation, bilingual: bilingual) }
                        else { StructuredResultView(value: result) }
                    }
                }
            }.disabled(computing)
        }
        .padding(24)
        .frame(width: 740, height: 700)
        .onAppear { expression = initialExpression }
        .onChange(of: operation) { _, newValue in
            method = newValue == "statistics" ? "summary" : "rref"
            result = nil; error = nil
        }
    }

    private var usesExpression: Bool { !["statistics", "distribution", "regression", "convert"].contains(operation) }
    private var matrixMethods: [(String, String)] {
        [("rref", "简化行阶梯形"), ("determinant", "行列式"), ("inverse", "逆矩阵"), ("transpose", "转置"),
         ("trace", "迹"), ("eigen", "对称矩阵特征分解"), ("nullspace", "零空间"), ("solve", "线性方程组"),
         ("leastSquares", "最小二乘"), ("add", "加法"), ("subtract", "减法"), ("multiply", "乘法"),
         ("scale", "数乘"), ("power", "矩阵幂")]
    }
    private var statisticsMethods: [(String, String)] {
        [("summary", "描述统计"), ("quantile", "分位数"), ("correlation", "相关系数"), ("covariance", "协方差"),
         ("spearman", "Spearman 相关"), ("histogram", "直方图"), ("dotplot", "点图"), ("boxplot", "箱线图"),
         ("ttest", "单样本 t 检验"), ("ztest", "单样本 z 检验"), ("twoSampleT", "双样本 t 检验"),
         ("pairedT", "配对 t 检验"), ("twoSampleZ", "双样本 z 检验"), ("proportionZ", "单比例 z 检验"),
         ("twoProportionZ", "双比例 z 检验"), ("proportionInterval", "比例置信区间"),
         ("chiSquareIndependence", "卡方独立性检验"), ("chiSquareGoodnessOfFit", "卡方拟合优度检验")]
    }
    private var parameterHelp: String {
        switch operation {
        case "matrix": return "JSON 对象：rhs 为右端向量，other 为第二个矩阵，scalar 为倍数，exponent 为整数幂。"
        case "statistics": return "JSON 对象：x、y 为双样本列表；null 为零假设值；sigma 为已知标准差；confidence 为置信水平；alternative 可选 twoSided、less、greater。"
        case "distribution": return "JSON 对象：name 选择 normal、t、chiSquare、uniform、binomial、poisson、geometric、exponential、gamma、beta、f 或 discrete；op 选择 pdf、cdf、quantile、probability 或 sample，并填写分布参数。"
        case "regression": return "JSON 对象：x、y 为数据列表，op 为 linear、polynomial 或 custom。多项式填 degree；自定义模型填 expression、parameters（参数名称）、initial（初值）。"
        case "convert": return "JSON 对象：value 为数值，from 与 to 为单位名称。"
        default: return "JSON 对象：y0 为初始值，steps 为积分步数。"
        }
    }

    private func calculate() {
        do {
            var arguments = try JSONDecoder().decode([String: JSONValue].self, from: Data(extraParameters.utf8))
            arguments["document"] = try .from(workspace)
            if operation == "evaluate", workspace.mode == .professional, workspace.settings.precision > 15 {
                arguments["digits"] = .number(Double(workspace.settings.precision))
            }
            if usesExpression { arguments[operation == "natural" ? "text" : "expression"] = .string(expression) }
            arguments["variable"] = .string(variable)
            if ["integrate", "solve", "ode"].contains(operation) {
                if !lower.isEmpty { arguments[operation == "ode" ? "x0" : "lower"] = .number(try numeric(lower)) }
                if !upper.isEmpty { arguments["upper"] = .number(try numeric(upper)) }
            }
            if operation == "limit" || operation == "series" { arguments["point"] = .number(try numeric(point)) }
            if operation == "series" { arguments["order"] = .number(Double(order)) }
            if operation == "matrix" {
                let (engine, _) = try WorkspaceEvaluator.makeEngine(workspace)
                guard case .list(let rows) = try engine.evaluate(expression) else { throw AutomationError.invalidArgument("矩阵应输入为嵌套列表。") }
                arguments["values"] = .array(try rows.map { row in
                    guard case .list(let entries) = row else { throw AutomationError.invalidArgument("每一行都必须是列表。") }
                    return .array(try entries.map { entry in
                        guard let number = entry.realValue, number.isFinite else { throw AutomationError.invalidArgument("矩阵需要有限实数。") }
                        return .number(number)
                    })
                })
                arguments["op"] = .string(method)
            }
            if operation == "statistics" {
                arguments["op"] = .string(method)
                if !data.isEmpty {
                    let (engine, _) = try WorkspaceEvaluator.makeEngine(workspace)
                    guard case .list(let values) = try engine.evaluate(data) else { throw AutomationError.invalidArgument("数据应输入为列表。") }
                    arguments["data"] = .array(try values.map {
                        guard let number = $0.realValue, number.isFinite else { throw AutomationError.invalidArgument("统计数据需要有限实数。") }
                        return .number(number)
                    })
                }
            }
            let requestedOperation = operation == "differentiate" && workspace.mode == .learning && showDerivation ? "explain.differentiate" : operation
            let request = AutomationRequest(operation: requestedOperation, arguments: arguments)
            computing = true; error = nil
            Task {
                let response = await Task.detached(priority: .userInitiated) { Result { try AutomationService().execute(request) } }.value
                switch response { case .success(let value): result = value; case .failure(let failure): error = failure.localizedDescription }
                computing = false
            }
        } catch { self.error = error.localizedDescription }
    }

    private func numeric(_ source: String) throws -> Double {
        try WorkspaceEvaluator.makeEngine(workspace).0.evaluateReal(source)
    }
    private func insertable(_ value: JSONValue) -> String? {
        derivation?.result.description ?? value["expression"].stringValue ?? value["text"].stringValue ?? value["decimal"].stringValue ?? value.numberValue.map { String($0) }
    }
    private var derivation: SymbolicDerivation? {
        guard let result, result["steps"].arrayValue != nil else { return nil }
        return try? result.decode(SymbolicDerivation.self)
    }
}

private struct DerivationResultView: View {
    var derivation: SymbolicDerivation
    var bilingual: Bool
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            Text(derivation.result.description).font(.system(.title3, design: .serif)).textSelection(.enabled)
            ForEach(Array(derivation.steps.enumerated()), id: \.offset) { index, step in
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(index + 1). \(step.rule)").font(.headline)
                    Text(step.expression + "  →  " + step.result)
                        .font(.system(.body, design: .serif)).textSelection(.enabled)
                    Text(step.explanationChinese)
                    if bilingual { Text(step.explanationEnglish).foregroundStyle(.secondary) }
                }.font(.callout)
            }
            if !derivation.domainNotes.isEmpty {
                Divider()
                Text("适用条件").font(.headline)
                ForEach(derivation.domainNotes, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
            }
        }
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
        ["expression":"表达式", "text":"结果", "value":"数值", "exact":"精确值", "roots":"实数解", "exactRoots":"精确解", "status":"求解状态", "excludedPoints":"排除点", "notes":"说明", "isComplete":"解集完备", "estimatedError":"误差估计", "evaluations":"函数计算次数", "method":"方法", "converged":"已收敛", "mean":"均值", "median":"中位数", "count":"样本数", "sampleVariance":"样本方差", "populationVariance":"总体方差", "pValue":"p 值", "statistic":"统计量", "degreesOfFreedom":"自由度", "confidenceInterval":"置信区间", "lower":"下界", "upper":"上界", "coefficients":"系数", "rSquared":"R²", "residuals":"残差", "integrationConstant":"积分常数"][key] ?? key
    }
}
#endif
