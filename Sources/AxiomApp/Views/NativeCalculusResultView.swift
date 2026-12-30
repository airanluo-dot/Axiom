#if os(macOS)
import SwiftUI
import AxiomMath
import AxiomAutomation

struct NativeCalculusResultView: View {
    let result: JSONValue
    let operation: String
    var precision = 15

    var body: some View {
        if operation == "limit.analyze", let analysis = try? result.decode(LimitAnalysis.self) {
            VStack(alignment: .leading, spacing: 12) {
                Text(classification(analysis.classification.rawValue, proven: analysis.isProven)).font(.headline)
                if let value = analysis.exactValue { Text(value).font(.system(.title2, design: .serif)).textSelection(.enabled) }
                else if let value = analysis.value { Text(number(value)).font(.system(.title2, design: .serif)).textSelection(.enabled) }
                Text(analysis.isProven ? "由代数分析得到的结论" : "数值采样证据；有限样本不能证明一般极限存在")
                    .font(.caption).foregroundStyle(.secondary)
                if let evidence = analysis.left { limitEvidence(evidence, title: "左侧证据") }
                if let evidence = analysis.right { limitEvidence(evidence, title: "右侧证据") }
                LabeledContent("实际求值次数", value: String(analysis.evaluations))
                Text(analysis.method).font(.caption).foregroundStyle(.secondary)
                ForEach(Array(analysis.diagnostics.enumerated()), id: \.offset) { _, note in
                    Text(note).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
        } else if operation == "integrate.improper", let integral = try? result.decode(ImproperIntegralResult.self) {
            VStack(alignment: .leading, spacing: 12) {
                Text(integral.converged ? "积分收敛的数值估计" : "未确认积分收敛").font(.headline)
                if integral.converged, let value = integral.value {
                    Text(number(value)).font(.system(.title2, design: .serif)).textSelection(.enabled)
                }
                if let error = integral.estimatedError { LabeledContent("估计绝对误差", value: number(error)) }
                LabeledContent("实际求值次数", value: String(integral.evaluations))
                Text("各单侧积分分别检查。当前结果不以正负无穷相抵代替普通反常积分的收敛。")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(Array(integral.components.enumerated()), id: \.offset) { index, component in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("分段 \(index + 1)").font(.subheadline.bold())
                        if let value = component.value { LabeledContent("分段估计", value: number(value)) }
                        if let error = component.estimatedError { LabeledContent("估计误差", value: number(error)) }
                        Text(component.method).font(.caption).foregroundStyle(.secondary)
                        ForEach(Array(component.diagnostics.enumerated()), id: \.offset) { _, note in Text(note).font(.caption) }
                    }.accessibilityElement(children: .combine)
                }
                Text(integral.method).font(.caption).foregroundStyle(.secondary)
                ForEach(Array(integral.diagnostics.enumerated()), id: \.offset) { _, note in Text(note).font(.caption).textSelection(.enabled) }
            }
        } else { StructuredResultView(value: result) }
    }

    private func limitEvidence(_ evidence: LimitEvidence, title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.bold())
            Text(classification(evidence.classification.rawValue, proven: evidence.isProven))
            if let value = evidence.value { LabeledContent("估计值", value: number(value)) }
            if let error = evidence.estimatedError { LabeledContent("估计误差", value: number(error)) }
            Text(evidence.method).font(.caption).foregroundStyle(.secondary)
            ForEach(Array(evidence.diagnostics.enumerated()), id: \.offset) { _, note in Text(note).font(.caption) }
        }.accessibilityElement(children: .combine)
    }
    private func classification(_ value: String, proven: Bool) -> String {
        if proven {
            return ["finite": "有限极限", "positiveInfinity": "趋于正无穷 +∞", "negativeInfinity": "趋于负无穷 −∞",
                    "doesNotExist": "极限不存在", "undetermined": "当前计算未能确定极限"][value] ?? value
        }
        return ["finite": "数值证据支持有限极限", "positiveInfinity": "数值证据支持趋于正无穷 +∞",
                "negativeInfinity": "数值证据支持趋于负无穷 −∞", "doesNotExist": "两侧数值证据不一致",
                "undetermined": "当前计算未能确定极限"][value] ?? value
    }
    private func number(_ value: Double) -> String { WorkspaceEvaluator.display(.real(value), precision: min(15, max(1, precision))) }
}
#endif
