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
            NativeInferenceDiagramView(test: test, operation: request.arguments["op"]?.stringValue ?? "", precision: precision)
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
        case "regressionT": symbol = "β₁"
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

/// The Canvas consumes the automation diagram, including its exact numeric tail
/// probabilities. No inference or pixel-area integration is duplicated in UI.
private struct NativeInferenceDiagramView: View {
    var test: HypothesisTestResult
    var operation: String
    var precision: Int
    @State private var diagram: InferenceDiagram?
    @State private var failure: String?

    private var taskIdentity: String {
        "\(operation)|\(test.statistic)|\(test.pValue)|\(test.degreesOfFreedom.map { String($0) } ?? "nil")|\(test.alternative.rawValue)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("零假设分布与 p 值区域").font(.headline)
            if let diagram {
                Text(distributionName(diagram)).font(.caption).foregroundStyle(.secondary)
                Canvas { context, size in draw(diagram, context: context, size: size) }
                    .frame(minHeight: 210, idealHeight: 260, maxHeight: 320)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("零假设分布图")
                    .accessibilityValue(accessibilityDescription(diagram))
                    .accessibilityHint("橙色区域表示本次检验的尾部。屏幕曲线有限采样；数值概率由共享计算内核直接求得。")
                ForEach(Array(diagram.tails.enumerated()), id: \.offset) { _, tail in
                    let comparison = tail.side == .left ? "≤" : "≥"
                    Text("P(X \(comparison) \(number(tail.threshold))) = \(number(tail.probability))；窗口内 \(number(tail.visibleProbability))，窗口外 \(number(tail.clippedProbability))")
                        .font(.caption).textSelection(.enabled)
                }
                Text("绘图窗口 [\(number(diagram.xMinimum)), \(number(diagram.xMaximum))]；左侧未显示概率 \(number(diagram.omittedLeftProbability))，右侧未显示概率 \(number(diagram.omittedRightProbability))。")
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                if diagram.distribution == .chiSquared, let degrees = diagram.degreesOfFreedom, degrees < 2 {
                    Text("此卡方密度在零点发散，图从正横坐标开始；上方已列出未显示的概率，没有为零点编造有限高度。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !diagram.statisticVisible {
                    Label("实际统计量 \(number(diagram.statistic)) 位于当前窗口\(diagram.statistic < diagram.xMinimum ? "左侧" : "右侧")；数值和尾概率仍完整保留。", systemImage: "arrow.left.and.right")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if diagram.pValue == 0, diagram.statistic != 0 {
                    Text("当前双精度概率计算返回零；这不表示数学上的尾概率恰好为零。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("橙色阴影分别表示各尾部。很小的概率可能无法用屏幕像素分辨；p 值来自数值内核，不由图上面积估算。")
                    .font(.caption).foregroundStyle(.secondary)
            } else if let failure {
                Label("分布图未生成：\(failure)", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            } else {
                ProgressView("计算零假设分布图…").controlSize(.small)
            }
        }
        .task(id: taskIdentity) {
            diagram = nil; failure = nil
            let snapshot = test, requestedOperation = operation
            let worker = Task.detached(priority: .userInitiated) {
                try InferenceDiagrams.make(test: snapshot, operation: requestedOperation)
            }
            do {
                let result = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                try Task.checkCancellation()
                diagram = result
            } catch is CancellationError {
                // A new result or a closed sheet owns the next display.
            } catch { failure = error.localizedDescription }
        }
    }

    private func draw(_ diagram: InferenceDiagram, context: GraphicsContext, size: CGSize) {
        let plot = CGRect(x: 56, y: 21, width: max(1, size.width - 72), height: max(1, size.height - 52))
        let span = diagram.xMaximum - diagram.xMinimum
        func x(_ value: Double) -> CGFloat { plot.minX + CGFloat((value - diagram.xMinimum) / span) * plot.width }
        func y(_ value: Double) -> CGFloat { plot.maxY - CGFloat(value / diagram.yMaximum) * plot.height }
        func point(_ value: InferenceDensityPoint) -> CGPoint { CGPoint(x: x(value.x), y: y(value.density)) }
        var axes = Path()
        axes.move(to: CGPoint(x: plot.minX, y: plot.minY))
        axes.addLine(to: CGPoint(x: plot.minX, y: plot.maxY))
        axes.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
        context.stroke(axes, with: .color(.secondary.opacity(0.6)), lineWidth: 1)
        for tail in diagram.tails {
            guard tail.points.count >= 2, let first = tail.points.first, let last = tail.points.last else { continue }
            var path = Path()
            path.move(to: CGPoint(x: x(first.x), y: plot.maxY))
            for sample in tail.points { path.addLine(to: point(sample)) }
            path.addLine(to: CGPoint(x: x(last.x), y: plot.maxY))
            path.closeSubpath()
            context.fill(path, with: .color(.orange.opacity(0.3)))
        }
        if let first = diagram.density.first {
            var curve = Path()
            curve.move(to: point(first))
            for sample in diagram.density.dropFirst() { curve.addLine(to: point(sample)) }
            context.stroke(curve, with: .color(.accentColor), lineWidth: 2)
        }
        for threshold in diagram.thresholds where threshold >= diagram.xMinimum && threshold <= diagram.xMaximum {
            var boundary = Path()
            boundary.move(to: CGPoint(x: x(threshold), y: plot.minY))
            boundary.addLine(to: CGPoint(x: x(threshold), y: plot.maxY))
            context.stroke(boundary, with: .color(.orange), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
        if diagram.statisticVisible {
            var actual = Path()
            actual.move(to: CGPoint(x: x(diagram.statistic), y: plot.minY))
            actual.addLine(to: CGPoint(x: x(diagram.statistic), y: plot.maxY))
            context.stroke(actual, with: .color(.primary), lineWidth: 1.5)
        } else {
            let isLeft = diagram.statistic < diagram.xMinimum
            context.draw(Text(isLeft ? "← 统计量" : "统计量 →").font(.caption).foregroundColor(.primary),
                         at: CGPoint(x: isLeft ? plot.minX + 5 : plot.maxX - 5, y: plot.minY + 8), anchor: isLeft ? .leading : .trailing)
        }
        for index in 0...4 {
            let fraction = Double(index) / 4
            let value = diagram.xMinimum * (1 - fraction) + diagram.xMaximum * fraction
            context.draw(Text(AxiomFormatting.number(value, digits: 5)).font(.system(size: 10)).foregroundColor(.secondary),
                         at: CGPoint(x: x(value), y: plot.maxY + 7), anchor: .top)
        }
        context.draw(Text("0").font(.system(size: 10)).foregroundColor(.secondary), at: CGPoint(x: plot.minX - 7, y: plot.maxY), anchor: .trailing)
        context.draw(Text(AxiomFormatting.number(diagram.yMaximum, digits: 4)).font(.system(size: 10)).foregroundColor(.secondary),
                     at: CGPoint(x: plot.minX - 7, y: plot.minY), anchor: .trailing)
    }

    private func distributionName(_ diagram: InferenceDiagram) -> String {
        switch diagram.distribution {
        case .standardNormal: return "标准正态分布 N(0, 1)"
        case .studentT: return "Student t 分布，自由度 \(diagram.degreesOfFreedom.map(number) ?? "未知")"
        case .chiSquared: return "卡方分布，自由度 \(diagram.degreesOfFreedom.map(number) ?? "未知")"
        }
    }
    private func accessibilityDescription(_ diagram: InferenceDiagram) -> String {
        let tails = diagram.tails.map { tail in
            let direction = tail.side == .left ? "小于等于" : "大于等于"
            return "统计量\(direction)\(number(tail.threshold))的概率为\(number(tail.probability))，其中窗口外概率为\(number(tail.clippedProbability))"
        }.joined(separator: "；")
        let offscreen = diagram.statisticVisible ? "" : "实际统计量位于绘图窗口外。"
        return "\(distributionName(diagram))。实际统计量\(number(diagram.statistic))，p值\(number(diagram.pValue))。\(tails)。绘图窗口从\(number(diagram.xMinimum))到\(number(diagram.xMaximum))。\(offscreen)"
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
