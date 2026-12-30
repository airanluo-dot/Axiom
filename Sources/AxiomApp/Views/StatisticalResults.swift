#if os(macOS)
import SwiftUI
import Charts
import AxiomAutomation
import AxiomNumerics

struct NativeStatisticalResultView: View {
    var value: JSONValue
    var request: AutomationRequest
    var precision: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if request.operation == "statistics", let test = try? value.decode(HypothesisTestResult.self) {
                hypothesis(test)
            } else if request.operation == "statistics", let interval = try? value.decode(ConfidenceInterval.self) {
                NativeConfidenceIntervalView(interval: interval, estimate: nil, precision: precision)
            } else if request.operation == "distribution" {
                distribution
            } else { StructuredResultView(value: value) }
            DisclosureGroup("本次计算的参数") {
                StructuredResultView(value: .object(request.arguments.filter { !["document", "variables", "mathModules"].contains($0.key) }))
                    .font(.caption)
            }
        }
    }

    private func hypothesis(_ test: HypothesisTestResult) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(hypothesisDescription(test)).font(.headline)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 12) {
                metric("p 值", test.pValue)
                metric("检验统计量", test.statistic)
                if let estimate = test.estimate { metric("样本估计", estimate) }
                if let null = test.nullValue { metric("零假设值", null) }
                if let degrees = test.degreesOfFreedom { metric("自由度", degrees) }
                if let error = test.standardError { metric("标准误", error) }
            }
            Text("p 值是在零假设及检验条件成立时，取得当前或更极端统计量的概率；它不是零假设为真的概率。")
                .font(.caption).foregroundStyle(.secondary)
            if let interval = test.confidenceInterval {
                Divider()
                NativeConfidenceIntervalView(interval: interval, estimate: test.estimate, precision: precision)
                Text("此置信区间是双侧区间；检验的左侧、右侧或双侧选择用于计算上方 p 值。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            LabeledContent("内核方法", value: test.method).font(.caption).textSelection(.enabled)
        }
    }

    @ViewBuilder private var distribution: some View {
        if let result = value.numberValue {
            Text(distributionResultTitle).font(.headline)
            Text(number(result)).font(.system(.title, design: .rounded)).textSelection(.enabled)
        } else if let summary = try? value.decode(DistributionSummary.self) {
            Text("分布特征").font(.headline)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 12) {
                optionalMetric("均值", summary.mean)
                optionalMetric("中位数", summary.median)
                optionalMetric("方差", summary.variance)
                optionalMetric("标准差", summary.standardDeviation)
            }
            ForEach(Array(summary.notes.enumerated()), id: \.offset) { _, note in
                Text(note).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        } else if let samples = value.arrayValue, samples.allSatisfy({ $0.numberValue != nil }) {
            Text("抽样结果：\(samples.count) 个值").font(.headline)
            Text(samples.prefix(100).compactMap(\.numberValue).map(number).joined(separator: ", "))
                .font(.system(.body, design: .monospaced)).textSelection(.enabled)
            if samples.count > 100 {
                Text("当前显示前 100 个值；结构化数据与插入文档操作均保留全部 \(samples.count) 个值。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            LabeledContent("实际随机种子", value: actualSeed).font(.system(.caption, design: .monospaced))
        } else { StructuredResultView(value: value) }
    }

    private var actualSeed: String {
        if let seed = request.arguments["randomSeed"] ?? request.arguments["seed"] {
            return seed.stringValue ?? seed.numberValue.map { String(format: "%.0f", $0) } ?? "无法表示"
        }
        return request.arguments["document"]?["settings"]["randomSeed"].stringValue ?? "0"
    }
    private var distributionResultTitle: String {
        let operation = request.arguments["op"]?.stringValue ?? "pdf"
        let x = request.arguments["x"]?.numberValue.map(number) ?? "x"
        switch operation {
        case "pmf": return "P(X = \(x))"
        case "pdf":
            let name = request.arguments["name"]?.stringValue ?? ""
            return ["binomial", "binomialdist", "poisson", "poissondist", "geometric", "geodist", "discrete", "discretedist"].contains(name)
                ? "取整位置的概率质量（x = \(x)）" : "概率密度 f(\(x))"
        case "cdf": return "P(X ≤ \(x))"
        case "probability":
            let lower = request.arguments["lower"]?.numberValue.map(number) ?? "a"
            let upper = request.arguments["upper"]?.numberValue.map(number) ?? "b"
            return "P(\(lower) ≤ X ≤ \(upper))"
        case "quantile", "inversecdf": return "分位数（p = \(request.arguments["p"]?.numberValue.map(number) ?? "p")）"
        default: return "计算结果"
        }
    }
    private func hypothesisDescription(_ test: HypothesisTestResult) -> String {
        let operation = request.arguments["op"]?.stringValue ?? ""
        if operation == "chiSquareIndependence" { return "检验分类变量是否独立" }
        if operation == "chiSquareGoodnessOfFit" { return "检验观察频数是否符合期望分布" }
        let symbol: String
        switch operation {
        case "twoSampleT", "twoSampleZ", "pairedT": symbol = "μ₁ − μ₂"
        case "proportionZ": symbol = "p"
        case "twoProportionZ": symbol = "p₁ − p₂"
        default: symbol = "μ"
        }
        let comparison = test.alternative == .twoSided ? "≠" : test.alternative == .less ? "<" : ">"
        return "H₁：\(symbol) \(comparison) \(test.nullValue.map(number) ?? "0")"
    }
    private func metric(_ title: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(number(value)).font(.system(.title3, design: .rounded)).textSelection(.enabled)
        }.accessibilityElement(children: .combine)
    }
    @ViewBuilder private func optionalMetric(_ title: String, _ value: Double?) -> some View {
        if let value { metric(title, value) }
        else { VStack(alignment: .leading, spacing: 4) { Text(title).font(.caption).foregroundStyle(.secondary); Text("无有限结果").foregroundStyle(.secondary) } }
    }
    private func number(_ value: Double) -> String { AxiomFormatting.number(value, digits: precision) }
}

private struct NativeConfidenceIntervalView: View {
    var interval: ConfidenceInterval
    var estimate: Double?
    var precision: Int
    private var lower: String { AxiomFormatting.number(interval.lower, digits: precision) }
    private var upper: String { AxiomFormatting.number(interval.upper, digits: precision) }
    private var chartDomain: ClosedRange<Double>? {
        let span = interval.upper - interval.lower
        guard interval.lower.isFinite, interval.upper.isFinite, span.isFinite, span > 0 else { return nil }
        return interval.lower...interval.upper
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(AxiomFormatting.number(interval.confidence * 100, digits: 8))% 置信区间").font(.headline)
            Text("[\(lower), \(upper)]").font(.system(.title3, design: .serif)).textSelection(.enabled)
            if let chartDomain {
                Chart {
                    RuleMark(xStart: .value("下界", interval.lower), xEnd: .value("上界", interval.upper), y: .value("区间", 0))
                        .lineStyle(StrokeStyle(lineWidth: 4))
                        .accessibilityLabel("置信区间").accessibilityValue("\(lower) 到 \(upper)")
                    if let estimate, estimate.isFinite, chartDomain.contains(estimate) {
                        PointMark(x: .value("估计值", estimate), y: .value("区间", 0))
                            .symbolSize(80).foregroundStyle(.primary)
                            .accessibilityLabel("估计值").accessibilityValue(AxiomFormatting.number(estimate, digits: precision))
                    }
                }
                .chartXScale(domain: chartDomain).chartYScale(domain: -1.0...1.0)
                .chartYAxis(.hidden).frame(height: 70)
            }
            Text(interval.method).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        }
    }
}
#endif
