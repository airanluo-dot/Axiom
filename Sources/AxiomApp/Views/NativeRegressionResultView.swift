#if os(macOS)
import SwiftUI
import AxiomMath
import AxiomAutomation

struct NativeRegressionResultView: View {
    let fit: MathRegressionFit
    var precision = 15
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(fit.isPublishable ? (fit.specification.design == nil ? "局部非线性拟合" : "线性最小二乘拟合") : "尚不能采用的拟合候选",
                  systemImage: fit.isPublishable ? "chart.xyaxis.line" : "exclamationmark.circle")
                .font(.headline)
            Text(fit.specification.source).font(.system(.body, design: .serif)).textSelection(.enabled)
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                GridRow { Text("参数").bold(); Text("估计值").bold(); Text("标准误").bold() }
                ForEach(fit.estimates.indices, id: \.self) { index in
                    GridRow {
                        Text(fit.specification.parameterNames[index])
                        Text(number(fit.estimates[index])).monospacedDigit()
                        Text(fit.standardErrors[index].map(number) ?? "未确定").monospacedDigit()
                    }.accessibilityElement(children: .combine)
                }
            }.textSelection(.enabled)
            LabeledContent("观测数", value: String(fit.sampleCount))
            LabeledContent("残差自由度", value: String(fit.degreesOfFreedom))
            LabeledContent("残差平方和 SSE", value: number(fit.sumSquaredErrors))
            if let rSquared = fit.rSquared { LabeledContent("决定系数 R²", value: number(rSquared)) }
            LabeledContent("拟合收敛", value: fit.converged ? "是" : "否")
            LabeledContent("参数秩", value: fit.rank.map(String.init) ?? "未确认")
            Text(fit.method).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            ForEach(Array(fit.notes.enumerated()), id: \.offset) { _, note in
                Text(note).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Text("拟合使用双精度数值运算。插入原回归表达式后，参数随文档中的数据重新计算；直接修改参数数值不会保留回归推断来源。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private func number(_ value: Double) -> String {
        WorkspaceEvaluator.display(.real(value), precision: min(15, max(1, precision)))
    }
}
#endif
