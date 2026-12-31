#if os(macOS)
import SwiftUI
import AxiomDocument
import AxiomMath

/// Persisted display options for the selected expression block. Numeric source
/// data and the width expression remain editable in the formula editor.
struct StatisticalPlotSettingsView: View {
    let kinds: [MathStatisticalPlot.Kind]
    @Binding var configuration: StatisticalPlotConfiguration?
    @State private var offsetDraft = "1"
    @State private var heightDraft = "1"
    @State private var dimensionsError: String?

    private var current: StatisticalPlotConfiguration { configuration ?? .init() }

    var body: some View {
        Section("统计图") {
            if kinds.contains(.histogram) || kinds.contains(.dotplot) {
                Picker("分组对齐", selection: choice(\.alignment)) {
                    Text("中心对齐").tag("center")
                    Text("左边界对齐").tag("left")
                }
                .accessibilityIdentifier("workspace.statistics.alignment")
            }
            if kinds.contains(.histogram) {
                Picker("纵轴", selection: choice(\.scale)) {
                    Text("频数").tag("count")
                    Text("相对频率").tag("relative")
                    Text("概率密度").tag("density")
                }
                .accessibilityIdentifier("workspace.statistics.scale")
            }
            if kinds.contains(.dotplot) {
                Picker("点的位置", selection: choice(\.position)) {
                    Text("原始观测值").tag("exact")
                    Text("分组中心").tag("binned")
                }
                .accessibilityIdentifier("workspace.statistics.position")
            }
            if kinds.contains(.boxplot) {
                Toggle("单独显示离群值", isOn: choice(\.excludeOutliers))
                    .accessibilityIdentifier("workspace.statistics.outliers")
                TextField("箱线图位置", text: $offsetDraft)
                    .accessibilityIdentifier("workspace.statistics.offset")
                    .onSubmit(applyDimensions)
                TextField("箱体高度", text: $heightDraft)
                    .accessibilityIdentifier("workspace.statistics.height")
                    .onSubmit(applyDimensions)
                Button("应用位置与高度", action: applyDimensions)
                    .accessibilityIdentifier("workspace.statistics.apply")
                if let dimensionsError {
                    Text(dimensionsError).font(.caption).foregroundStyle(.red)
                }
            }
            Text("观测值和组距请在公式中修改。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear(perform: syncDimensions)
        .onChange(of: current.verticalOffset) { _, _ in syncDimensions() }
        .onChange(of: current.boxHeight) { _, _ in syncDimensions() }
    }

    private func choice<Value>(_ key: WritableKeyPath<StatisticalPlotConfiguration, Value>) -> Binding<Value> {
        Binding(get: { current[keyPath: key] }, set: { value in
            var changed = current
            changed[keyPath: key] = value
            // Picker values are the same finite enumeration as the document.
            // Existing dimensions have already passed the shared validation.
            if changed != current { configuration = changed }
        })
    }

    private func syncDimensions() {
        offsetDraft = String(current.verticalOffset)
        heightDraft = String(current.boxHeight)
        dimensionsError = nil
    }

    private func applyDimensions() {
        guard let offset = Double(offsetDraft.trimmingCharacters(in: .whitespacesAndNewlines)),
              let height = Double(heightDraft.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            dimensionsError = "请输入有限数值；箱体高度须大于零。"
            return
        }
        var changed = current
        changed.verticalOffset = offset; changed.boxHeight = height
        do {
            _ = try changed.validated()
            if changed != current { configuration = changed }
            syncDimensions()
        } catch {
            dimensionsError = "位置和高度无法绘制，请使用有限的位置与可分辨的正高度。"
        }
    }
}
#endif
