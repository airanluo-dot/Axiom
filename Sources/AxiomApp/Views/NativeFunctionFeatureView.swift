#if os(macOS)
import SwiftUI
import AxiomMath
import AxiomAutomation

/// Displays the typed report returned by the same analyze operation used by
/// CLI and MCP. No screen-pixel sampling or duplicate mathematics lives here.
struct NativeFunctionFeatureView: View {
    let report: FunctionFeatureAnalysis
    let bilingual: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent("类型", value: ["function": "函数", "constant": "常量", "unresolved": "依赖关系尚未确定"][report.classification] ?? report.classification)
            Text("分析范围：\(report.variable) ∈ [\(number(report.searchInterval.first ?? 0)), \(number(report.searchInterval.last ?? 0))]")
                .font(.caption).foregroundStyle(.secondary)
            domain
            if let derivative = report.derivative {
                heading("导数", english: "Derivative")
                formula(derivative)
            }
            if let diagnostic = report.derivativeDiagnostic { detail(diagnostic) }
            if let zeros = report.zeros {
                heading("零点", english: "Zeros")
                solution(zeros)
            }
            if let diagnostic = report.zerosDiagnostic { detail(diagnostic) }
            if let rational = report.rational { rationalDetails(rational) }
            if !report.keyPoints.isEmpty {
                heading("关键点", english: "Key points")
                ForEach(Array(report.keyPoints.enumerated()), id: \.offset) { _, point in pointRow(point) }
            }
            if !report.comparisons.isEmpty {
                heading("与其他函数的交点", english: "Intersections")
                ForEach(Array(report.comparisons.enumerated()), id: \.offset) { _, comparison in
                    VStack(alignment: .leading, spacing: 4) {
                        formula(comparison.expression)
                        if let result = comparison.solution { solution(result) }
                        ForEach(Array(comparison.points.enumerated()), id: \.offset) { _, point in pointRow(point) }
                        if let diagnostic = comparison.diagnostic { detail(diagnostic) }
                    }
                    .padding(.vertical, 3)
                }
            }
            if !report.notes.isEmpty {
                DisclosureGroup("计算依据与范围") {
                    ForEach(Array(report.notes.enumerated()), id: \.offset) { _, note in detail(note) }
                }
                .font(.caption)
            }
        }
        .textSelection(.enabled)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("workspace.analysis.report")
    }

    @ViewBuilder private var domain: some View {
        heading("定义域", english: "Domain")
        if report.rational?.domainIsEmpty == true {
            Label("原式对所有实数输入均未定义", systemImage: "exclamationmark.circle")
                .font(.caption).foregroundStyle(.orange)
        } else if report.domainConditions.isEmpty {
            Text(report.domainConditionsComplete ? "全部实数" : "未得到额外的结构性条件；完整定义域仍未证明。")
                .font(.caption)
        } else {
            ForEach(Array(report.domainConditions.enumerated()), id: \.offset) { _, condition in formula(condition) }
        }
        if !report.domainConditionsComplete {
            Text("条件保留各自适用的分支。边界候选与有限数值搜索不代表完整证明。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func rationalDetails(_ analysis: RationalGraphAnalysis) -> some View {
        if let equation = analysis.poleEquation {
            heading("垂直渐近线", english: "Vertical asymptotes")
            formula(equation)
            if let result = analysis.poles { solution(result) }
        }
        if let asymptote = analysis.asymptote {
            let label = asymptote.kind == .horizontal ? "水平渐近线" : asymptote.kind == .oblique ? "斜渐近线" : "多项式渐近曲线"
            heading(label, english: "Asymptote")
            formula("y = " + asymptote.expression)
            Text("精确多项式除法证明两端无穷远处的差趋于零。")
                .font(.caption).foregroundStyle(.secondary)
        }
        if let equation = analysis.holeEquation {
            heading(analysis.holes.isEmpty ? "可去点判定" : "已定位空洞",
                    english: analysis.holes.isEmpty ? "Removable-point analysis" : "Located removable holes")
            formula(equation)
            if let locations = analysis.holeLocations {
                switch locations.status {
                case .none:
                    Text(locations.isComplete ? "分析范围内没有实数可去点，已完成该范围的判定。" : "尚未定位到实数可去点；不能据此排除空洞。")
                        .font(.caption)
                case .undetermined:
                    Text("可去点的位置尚未确定；不能据此判断不存在实数空洞。")
                        .font(.caption).foregroundStyle(.secondary)
                case .finite, .identity:
                    solution(locations)
                }
            } else {
                Text("尚无可去点的位置判定结果；该方程本身不代表已找到实数空洞。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(analysis.holes.enumerated()), id: \.offset) { _, hole in
                let x = hole.exactX ?? "≈ " + number(hole.x)
                let value = hole.exactLimit ?? hole.limit.map { "≈ " + number($0) } ?? "未得到有限极限坐标"
                Text("\(report.variable) = \(x)，极限 = \(value)").font(.caption)
            }
            Text("约分保留原式的排除点，空洞处不会成为函数上的点。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func solution(_ result: EquationSolution) -> some View {
        switch result.status {
        case .identity:
            Text("在原式共同定义域内恒等成立").font(.caption)
        case .none:
            Text(result.isComplete ? "分析范围内无解，已完成该范围的判定" : "未找到解；不构成无解证明")
                .font(.caption)
        case .undetermined:
            Text("尚未确定；不能据此判断无解").font(.caption).foregroundStyle(.secondary)
        case .finite:
            if !result.exactRoots.isEmpty {
                Text("精确表示：").font(.caption)
                formula(result.exactRoots.joined(separator: ", "))
            }
            if !result.roots.isEmpty {
                Text("数值坐标：" + result.roots.map(number).joined(separator: ", ")).font(.caption)
                if !result.exactRoots.isEmpty {
                    Text("数值坐标也可能包含精确解的浮点投影；对应的两种表示不计作两个解。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(result.isComplete ? "已穷尽分析范围内的实根" : "已验证的候选根，尚未证明已穷尽")
                .font(.caption).foregroundStyle(.secondary)
        }
        if let inputs = result.exactExcludedPoints, !inputs.isEmpty {
            heading("原式排除的输入", english: "Excluded inputs")
            formula(inputs.joined(separator: ", "))
        }
        if result.exclusionsAreComplete == false {
            Text("原式的全部排除点尚未确定。数值估计仅供核对。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func pointRow(_ point: FunctionFeaturePoint) -> some View {
        let x = point.exactX ?? "≈ " + number(point.x), y = point.exactY ?? "≈ " + number(point.y)
        let names: [FunctionFeaturePoint.Kind: String] = [
            .zero: "零点", .verticalIntercept: "纵轴截距", .localMinimum: "局部极小值", .localMaximum: "局部极大值",
            .stationaryInflection: "水平拐点", .stationary: "驻点候选", .boundaryCandidate: "边界候选", .intersection: "交点"
        ]
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(names[point.kind] ?? point.kind.rawValue)：(\(x), \(y))").font(.caption)
            Text(point.isProven ? "已证明此项结论" : "数值或结构性候选，未作证明")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .help(point.method)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("function.point.\(point.kind.rawValue)")
        .accessibilityLabel("\(names[point.kind] ?? point.kind.rawValue)，横坐标 \(x)，纵坐标 \(y)，\(point.isProven ? "已证明" : "候选")")
    }

    private func heading(_ chinese: String, english: String) -> some View {
        Text(bilingual ? chinese + " / " + english : chinese).font(.headline)
    }
    private func number(_ value: Double) -> String { AxiomFormatting.number(value, digits: 12) }
    private func formula(_ source: String) -> some View { Text(source).font(.system(.caption, design: .monospaced)).fixedSize(horizontal: false, vertical: true) }
    private func detail(_ text: String) -> some View { Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}
#endif
