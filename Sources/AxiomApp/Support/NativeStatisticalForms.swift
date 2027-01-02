import Foundation
import AxiomAutomation
import AxiomDocument
import AxiomMath

struct NativeToolChoice: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    init(_ id: String, _ title: String) { self.id = id; self.title = title }
}

enum NativeStatisticalInputMode: String, CaseIterable, Sendable { case form, json }
enum NativeSampleInputMode: String, CaseIterable, Sendable { case data, summary }

struct NativeSampleDraft: Equatable, Sendable {
    var mode = NativeSampleInputMode.data
    var source = ""
    var count = ""
    var mean = ""
    var deviation = ""
}

/// These drafts only translate native controls into the public Automation API.
/// All statistical methods are executed by that API's shared numerical engine.
struct NativeStatisticsDraft: Equatable, Sendable {
    var method = "summary"
    var first = NativeSampleDraft()
    var second = NativeSampleDraft()
    var nullValue = "0"
    var alternative = "twoSided"
    var confidence = "0.95"
    var equalVariances = false
    var probability = "0.5"
    var covarianceSample = true
    var successes = ""
    var trials = ""
    var secondSuccesses = ""
    var secondTrials = ""
    var contingency = ""
    var expected = ""
    var equalExpected = true
    var estimatedParameters = "0"
    var binWidth = "1"
    var alignment = "center"
    var scale = "count"
    var position = "exact"
    var excludeOutliers = true
    var verticalOffset = "1"
    var boxHeight = "1"

    static let methods = [
        NativeToolChoice("summary", "描述统计"), .init("quantile", "分位数"),
        .init("correlation", "Pearson 相关系数"), .init("covariance", "协方差"), .init("spearman", "Spearman 相关"),
        .init("histogram", "直方图数据"), .init("dotplot", "点图数据"), .init("boxplot", "箱线图数据"),
        .init("ttest", "单样本 t 检验"), .init("ztest", "单样本 z 检验"),
        .init("twoSampleT", "独立双样本 t 检验"), .init("pairedT", "配对 t 检验"), .init("twoSampleZ", "独立双样本 z 检验"),
        .init("proportionZ", "单比例 z 检验"), .init("twoProportionZ", "双比例 z 检验"),
        .init("proportionInterval", "比例置信区间"), .init("chiSquareIndependence", "卡方独立性检验"),
        .init("chiSquareGoodnessOfFit", "卡方拟合优度检验"), .init("regressionT", "线性回归斜率 t 检验")
    ]

    var supportsSummary: Bool { ["ttest", "ztest", "twoSampleT", "twoSampleZ"].contains(method) }
    var isTwoSample: Bool { ["correlation", "covariance", "spearman", "twoSampleT", "pairedT", "twoSampleZ", "regressionT"].contains(method) }
    var usesKnownDeviation: Bool { ["ztest", "twoSampleZ"].contains(method) }
    var isMeanTest: Bool { ["ttest", "ztest", "twoSampleT", "pairedT", "twoSampleZ"].contains(method) }
    var isProportion: Bool { ["proportionZ", "twoProportionZ", "proportionInterval"].contains(method) }
    var isChiSquare: Bool { method.hasPrefix("chiSquare") }
    var isTest: Bool { isMeanTest || ["proportionZ", "twoProportionZ", "regressionT"].contains(method) || isChiSquare }
    var showsConfidence: Bool { isMeanTest || isProportion || method == "regressionT" }
    var showsNull: Bool { isMeanTest || ["proportionZ", "twoProportionZ", "regressionT"].contains(method) }

    func arguments(in workspace: WorkspaceDocument) throws -> [String: JSONValue] {
        let input = try NativeStatisticalValues(workspace: workspace)
        var result: [String: JSONValue] = ["op": .string(method)]
        if showsConfidence { result["confidence"] = .number(try input.real(confidence, label: "置信水平")) }
        if isTest, !isChiSquare { result["alternative"] = .string(alternative) }
        if showsNull { result["null"] = .number(try input.real(nullValue, label: "零假设值")) }

        switch method {
        case "ttest", "ztest":
            try addSample(first, label: "样本", dataKey: "data", summaryKey: "summary", sigmaKey: "sigma", input: input, into: &result)
        case "twoSampleT", "twoSampleZ":
            try addSample(first, label: "第一组", dataKey: "x", summaryKey: "summaryX", sigmaKey: "sigmaX", input: input, into: &result)
            try addSample(second, label: "第二组", dataKey: "y", summaryKey: "summaryY", sigmaKey: "sigmaY", input: input, into: &result)
            if method == "twoSampleT" { result["equalVariances"] = .bool(equalVariances) }
        case "pairedT", "correlation", "covariance", "spearman", "regressionT":
            // Paired observations cannot be recovered from separate summaries.
            result["x"] = try input.list(first.source, label: "第一组数据")
            result["y"] = try input.list(second.source, label: "第二组数据")
            if method == "covariance" { result["sample"] = .bool(covarianceSample) }
        case "proportionZ", "proportionInterval", "twoProportionZ":
            if method == "twoProportionZ" {
                result["successesX"] = .number(try input.integer(successes, label: "第一组成功次数", range: 0...1_000_000))
                result["trialsX"] = .number(try input.integer(trials, label: "第一组试验次数", range: 1...1_000_000))
                result["successesY"] = .number(try input.integer(secondSuccesses, label: "第二组成功次数", range: 0...1_000_000))
                result["trialsY"] = .number(try input.integer(secondTrials, label: "第二组试验次数", range: 1...1_000_000))
            } else {
                result["successes"] = .number(try input.integer(successes, label: "成功次数", range: 0...1_000_000))
                result["trials"] = .number(try input.integer(trials, label: "试验次数", range: 1...1_000_000))
            }
        case "chiSquareIndependence": result["values"] = try input.matrix(contingency, label: "列联表")
        case "chiSquareGoodnessOfFit":
            result["data"] = try input.list(first.source, label: "观察频数")
            if !equalExpected { result["expected"] = try input.list(expected, label: "期望频数") }
            result["estimatedParameters"] = .number(try input.integer(estimatedParameters, label: "估计参数数量", range: 0...1000))
        case "summary", "quantile", "histogram", "dotplot", "boxplot":
            result["data"] = try input.list(first.source, label: "数据")
            if method == "quantile" { result["probability"] = .number(try input.real(probability, label: "分位概率")) }
            if ["histogram", "dotplot"].contains(method) {
                result["binWidth"] = .number(try input.real(binWidth, label: "分箱宽度"))
                result["alignment"] = .string(alignment)
                result[method == "histogram" ? "scale" : "position"] = .string(method == "histogram" ? scale : position)
            }
            if method == "boxplot" {
                result["excludeOutliers"] = .bool(excludeOutliers)
                result["verticalOffset"] = .number(try input.real(verticalOffset, label: "纵向位置"))
                result["boxHeight"] = .number(try input.real(boxHeight, label: "箱体高度"))
            }
        default: throw AutomationError.invalidArgument("未知统计方法：\(method)")
        }
        return result
    }

    private func addSample(_ sample: NativeSampleDraft, label: String, dataKey: String, summaryKey: String, sigmaKey: String,
                           input: NativeStatisticalValues, into result: inout [String: JSONValue]) throws {
        if sample.mode == .summary {
            result[summaryKey] = .object([
                "count": .number(try input.integer(sample.count, label: label + "样本数", range: 1...9_007_199_254_740_991)),
                "mean": .number(try input.real(sample.mean, label: label + "均值")),
                "sd": .number(try input.real(sample.deviation, label: label + (usesKnownDeviation ? "总体标准差" : "样本标准差")))
            ])
        } else {
            result[dataKey] = try input.list(sample.source, label: label + "数据")
            if usesKnownDeviation { result[sigmaKey] = .number(try input.real(sample.deviation, label: label + "总体标准差")) }
        }
    }
}

struct NativeDistributionParameter: Identifiable, Sendable {
    var id: String
    var title: String
    init(_ id: String, _ title: String) { self.id = id; self.title = title }
}

struct NativeDistributionDraft: Equatable, Sendable {
    var name = "normal"
    var query = "value"
    var parameters = ["mean": "0", "sd": "1", "df": "10", "shift": "0", "scale": "1", "minimum": "0", "maximum": "1",
                      "trials": "10", "probability": "0.5", "rate": "1", "shape": "2", "alpha": "2", "beta": "2", "df1": "5", "df2": "10"]
    var x = "0"
    var p = "0.5"
    var lower = "0"
    var upper = "1"
    var count = "100"
    var values = ""
    var weights = ""
    var equalWeights = true
    var usesDocumentSeed = true
    var seed = "0"

    static let names = [
        NativeToolChoice("normal", "正态分布 / Normal"), .init("t", "Student t 分布"), .init("chiSquare", "卡方分布 / χ²"),
        .init("uniform", "均匀分布 / Uniform"), .init("binomial", "二项分布 / Binomial"), .init("poisson", "Poisson 分布"),
        .init("geometric", "几何分布 / Geometric"), .init("exponential", "指数分布 / Exponential"),
        .init("gamma", "Gamma 分布"), .init("beta", "Beta 分布"), .init("f", "F 分布"), .init("discrete", "自定义离散分布")
    ]

    var isDiscrete: Bool { ["binomial", "poisson", "geometric", "discrete"].contains(name) }
    var operation: String { query == "value" ? (isDiscrete ? "pmf" : "pdf") : query == "roundedMass" ? "pdf" : query }
    var parameterFields: [NativeDistributionParameter] {
        switch name {
        case "normal": return [.init("mean", "均值 μ"), .init("sd", "标准差 σ")]
        case "t": return [.init("df", "自由度 ν"), .init("shift", "位置"), .init("scale", "尺度")]
        case "chiSquare": return [.init("df", "自由度 ν")]
        case "uniform": return [.init("minimum", "最小值 a"), .init("maximum", "最大值 b")]
        case "binomial": return [.init("trials", "试验次数 n"), .init("probability", "成功概率 p")]
        case "poisson": return [.init("rate", "均值 λ")]
        case "geometric": return [.init("probability", "成功概率 p")]
        case "exponential": return [.init("rate", "速率 λ")]
        case "gamma": return [.init("shape", "形状 k"), .init("scale", "尺度 θ")]
        case "beta": return [.init("alpha", "形状 α"), .init("beta", "形状 β")]
        case "f": return [.init("df1", "分子自由度"), .init("df2", "分母自由度")]
        default: return []
        }
    }
    var queries: [NativeToolChoice] {
        var result = [NativeToolChoice("value", isDiscrete ? "概率质量 P(X = x)" : "概率密度 f(x)"),
                      .init("cdf", "累计概率 P(X ≤ x)"), .init("quantile", "分位数 / Inverse CDF"),
                      .init("probability", "区间概率 P(a ≤ X ≤ b)"), .init("summary", "均值、方差与中位数"),
                      .init("sample", "可复现随机抽样")]
        if ["binomial", "poisson", "geometric"].contains(name) { result.insert(.init("roundedMass", "取整位置的概率质量"), at: 1) }
        return result
    }

    func arguments(in workspace: WorkspaceDocument) throws -> [String: JSONValue] {
        guard Self.names.contains(where: { $0.id == name }), queries.contains(where: { $0.id == query }) else {
            throw AutomationError.invalidArgument("请选择有效的分布与计算方法。")
        }
        let input = try NativeStatisticalValues(workspace: workspace)
        var result: [String: JSONValue] = ["name": .string(name), "op": .string(operation)]
        for field in parameterFields {
            if field.id == "trials" {
                result[field.id] = .number(try input.integer(parameters[field.id] ?? "", label: field.title, range: 0...10_000_000))
            } else { result[field.id] = .number(try input.real(parameters[field.id] ?? "", label: field.title)) }
        }
        if name == "discrete" {
            result["values"] = try input.list(values, label: "取值列表")
            if !equalWeights { result["weights"] = try input.list(weights, label: "权重列表") }
        }
        switch query {
        case "value", "roundedMass", "cdf": result["x"] = .number(try input.real(x, label: "位置 x"))
        case "quantile": result["p"] = .number(try input.real(p, label: "累计概率 p"))
        case "probability":
            result["lower"] = .number(try input.real(lower, label: "区间下界"))
            result["upper"] = .number(try input.real(upper, label: "区间上界"))
        case "sample":
            result["count"] = .number(try input.integer(count, label: "抽样数量", range: 0...100_000))
            if !usesDocumentSeed { result["randomSeed"] = .string(try NativeStatisticalValues.seed(seed)) }
        case "summary": break
        default: throw AutomationError.invalidArgument("未知分布计算方法。")
        }
        return result
    }
}

enum NativeStatisticalRequest: Sendable {
    case statistics(NativeStatisticsDraft)
    case distribution(NativeDistributionDraft)

    func request(in workspace: WorkspaceDocument) throws -> AutomationRequest {
        let operation: String
        var arguments: [String: JSONValue]
        switch self {
        case .statistics(let form): operation = "statistics"; arguments = try form.arguments(in: workspace)
        case .distribution(let form): operation = "distribution"; arguments = try form.arguments(in: workspace)
        }
        arguments["document"] = try .from(workspace)
        return AutomationRequest(operation: operation, arguments: arguments)
    }
}

/// Shared source-preserving numeric input checks for native calculation forms.
struct NativeStatisticalValues {
    var engine: MathEngine
    init(workspace: WorkspaceDocument) throws { engine = try WorkspaceEvaluator.makeEngine(workspace).0 }

    func real(_ source: String, label: String) throws -> Double {
        try scoped(label) {
            let value = try engine.evaluateReal(source)
            guard value.isFinite else { throw AutomationError.invalidArgument("需要有限实数。") }
            return value
        }
    }
    func integer(_ source: String, label: String, range: ClosedRange<Int64>) throws -> Double {
        try scoped(label) {
            let value = try engine.evaluate(source)
            let integer: Int64?
            if case .exact(let rational) = value {
                integer = rational.isInteger ? rational.numerator.int64Value : nil
            } else if let real = value.realValue, real.isFinite, abs(real) <= 9_007_199_254_740_991 {
                integer = Int64(exactly: real)
            } else { integer = nil }
            guard let integer, range.contains(integer) else {
                throw AutomationError.invalidArgument("需要 \(range.lowerBound)...\(range.upperBound) 范围内的整数。")
            }
            return Double(integer)
        }
    }
    func list(_ source: String, label: String) throws -> JSONValue {
        try scoped(label) {
            guard case .list(let values) = try engine.evaluate(source) else { throw AutomationError.invalidArgument("需要一维数据列表，例如 [1,2,3]，或文档中的列表变量。") }
            return .array(try numbers(values))
        }
    }
    func matrix(_ source: String, label: String) throws -> JSONValue {
        try scoped(label) {
            let value = try engine.evaluate(source)
            if case .matrix(let matrix) = value { return .array(try matrix.values.map { .array(try numbers($0)) }) }
            guard case .list(let rows) = value else { throw AutomationError.invalidArgument("需要矩阵或二维列表。") }
            return .array(try rows.map {
                guard case .list(let values) = $0 else { throw AutomationError.invalidArgument("每一行都必须是列表。") }
                return .array(try numbers(values))
            })
        }
    }
    static func seed(_ source: String) throws -> String {
        let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }), let value = UInt64(text) else {
            throw AutomationError.invalidArgument("随机种子需要 0...18446744073709551615 范围内的十进制整数文本。")
        }
        return String(value)
    }
    private func number(_ value: MathValue) throws -> JSONValue {
        guard let number = try value.projectedReal(), number.isFinite else { throw AutomationError.invalidArgument("数据必须全部为有限实数。") }
        return .number(number)
    }
    private func numbers(_ values: [MathValue]) throws -> [JSONValue] {
        try values.enumerated().map { index, value in
            if index % 1024 == 0 { try Task.checkCancellation() }
            return try number(value)
        }
    }
    private func scoped<T>(_ label: String, calculation: () throws -> T) throws -> T {
        do { try Task.checkCancellation(); return try calculation() }
        catch is CancellationError { throw CancellationError() }
        catch { throw AutomationError.invalidArgument(label + "：" + error.localizedDescription) }
    }
}
