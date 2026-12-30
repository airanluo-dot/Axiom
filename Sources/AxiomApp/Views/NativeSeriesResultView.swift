#if os(macOS)
import SwiftUI
import AxiomMath
import AxiomAutomation

struct NativeSeriesResultView: View {
    let value: JSONValue
    var customFunctions: Set<String> = []
    var precision = 15

    var body: some View {
        if let result = try? value.decode(SeriesAnalysisResult.self) {
            VStack(alignment: .leading, spacing: 12) {
                Text(title(result.convergence.rawValue)).font(.headline)
                if let sum = result.exactSum {
                    Text("精确的级数和").font(.subheadline.bold())
                    ScrollView(.horizontal) { MathFormulaDisplay(expression: sum, size: 23, customFunctions: customFunctions).padding(.vertical, 4) }
                    Text(sum.description).font(.caption.monospaced()).textSelection(.enabled)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("实际计算的有限部分和").font(.subheadline.bold())
                    Text(WorkspaceEvaluator.display(result.partialSum, precision: min(15, max(1, precision))))
                        .font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    LabeledContent("已相加项数", value: String(result.termsSummed))
                    LabeledContent("实际求值次数", value: String(result.evaluations))
                    if let last = result.lastIndex { LabeledContent("最后相加的下标", value: String(last)) }
                }
                if let bound = result.remainderBound {
                    Text("尚未相加部分的误差上界").font(.subheadline.bold())
                    ScrollView(.horizontal) { MathFormulaDisplay(expression: bound.upperBound, size: 20, customFunctions: customFunctions).padding(.vertical, 4) }
                    Text("这个界约束级数尾部，不包含浮点运算的舍入误差。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let arithmetic = result.numericalErrorEstimate {
                    LabeledContent("有限项浮点累计误差估计", value: number(arithmetic))
                    Text("这是舍入误差的数值估计，不是严格误差界。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(result.toleranceCertified ? "精确部分和与已证余项界满足误差目标。" : "当前结果尚未证明总误差满足所设目标。")
                    .font(.callout)
                ForEach(Array(result.evidence.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.kind.rawValue == "proof" ? "数学依据" : "有限采样观察").font(.subheadline.bold())
                        Text(item.message).textSelection(.enabled)
                        ForEach(Array(item.assumptions.enumerated()), id: \.offset) { _, condition in
                            Text(condition).font(.caption).foregroundStyle(.secondary)
                        }
                    }.accessibilityElement(children: .combine)
                }
                if let index = result.failedIndex { LabeledContent("停止求值的下标", value: String(index)) }
                if let message = result.errorMessage {
                    Label(message, systemImage: "exclamationmark.circle").textSelection(.enabled)
                }
                ForEach(Array(result.notes.enumerated()), id: \.offset) { _, note in
                    Text(note).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
        } else { StructuredResultView(value: value) }
    }

    private func title(_ classification: String) -> String {
        ["absolute": "绝对收敛", "conditional": "条件收敛", "divergent": "级数发散",
         "undetermined": "当前分析未能判定收敛性"][classification] ?? classification
    }
    private func number(_ number: Double) -> String {
        WorkspaceEvaluator.display(.real(number), precision: min(15, max(1, precision)))
    }
}
#endif
