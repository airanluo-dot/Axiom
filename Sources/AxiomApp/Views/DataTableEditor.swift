#if os(macOS)
import SwiftUI
import AppKit
import Charts
import AxiomDocument
import AxiomNumerics
import AxiomAutomation

struct DataTableEditor: View {
    @Binding var table: TableData
    @State private var statisticsColumn = 0
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var statistics = TableStatisticsSnapshot()
    @State private var calculating = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("添加行", systemImage: "plus") { table = NativeTableEdits.addingRow(to: table) }
                Button("添加列", systemImage: "rectangle.split.3x1") { table = NativeTableEdits.addingColumn(to: table) }
                Button("粘贴表格", systemImage: "doc.on.clipboard") { paste() }
                Spacer()
                Text("\(table.rows.count) 行 × \(table.columns.count) 列").foregroundStyle(.secondary)
            }.controlSize(.small)
            if let errorMessage { Text(errorMessage).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
            if let statusMessage { Text(statusMessage).font(.caption).foregroundStyle(.secondary) }
            cells
            if !table.columns.isEmpty {
                chartSelection
                if let configuration = table.chart { chartControls(configuration) }
                if calculating { ProgressView("更新统计…").controlSize(.small) }
                statisticsView
            }
        }
        .onAppear { statisticsColumn = table.chart?.column ?? 0 }
        .onChange(of: table.chart?.column) { _, column in if let column { statisticsColumn = column } }
        .onChange(of: table.columns.count) { _, count in statisticsColumn = min(statisticsColumn, max(0, count - 1)) }
        .task(id: TableStatisticsInput(table: table, column: statisticsColumn)) { await updateStatistics() }
    }

    private var cells: some View {
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 1) {
                    Text("#").frame(width: 42)
                    ForEach(table.columns.indices, id: \.self) { column in
                        TextField("列名", text: columnBinding(column))
                            .font(.headline).textFieldStyle(.plain).padding(7).frame(width: 125)
                            .accessibilityLabel("第 \(column + 1) 列名称")
                            .contextMenu { Button("删除此列", role: .destructive) { removeColumn(column) } }
                    }
                }.background(.quaternary)
                ForEach(table.rows.indices, id: \.self) { row in
                    HStack(spacing: 1) {
                        Text("\(row + 1)").font(.caption).foregroundStyle(.secondary).frame(width: 42)
                            .contextMenu { Button("删除此行", role: .destructive) { table.rows.remove(at: row) } }
                        ForEach(table.columns.indices, id: \.self) { column in
                            TextField("", text: cellBinding(row, column))
                                .font(.system(.body, design: .monospaced)).textFieldStyle(.plain).padding(7).frame(width: 125)
                                .accessibilityLabel("第 \(row + 1) 行，\(table.columns[column])")
                        }
                    }
                    Divider()
                }
            }
        }
        .frame(minHeight: 130, maxHeight: 360)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
    }

    private var chartSelection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("统计列", selection: Binding(get: { statisticsColumn }, set: { value in
                statisticsColumn = value
                if var configuration = table.chart { configuration.column = value; table.chart = configuration }
            })) {
                ForEach(table.columns.indices, id: \.self) { index in Text(table.columns[index]).tag(index) }
            }.frame(maxWidth: 300)
            Picker("统计图", selection: Binding(get: { table.chart?.kind.rawValue ?? "none" }, set: selectChart)) {
                Text("不显示图表").tag("none")
                Text("直方图 / Histogram").tag("histogram")
                Text("点图 / Dot plot").tag("dotplot")
                Text("箱线图 / Box plot").tag("boxplot")
            }.frame(maxWidth: 300)
        }
    }

    @ViewBuilder private func chartControls(_ configuration: StatisticalChartConfiguration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if configuration.kind != .boxplot {
                ChartNumericField(label: "分箱宽度", value: configuration.binWidth) { try updateChart(\.binWidth, to: $0) }
                Picker("分箱对齐", selection: chartBinding(\.alignment, fallback: "center")) {
                    Text("以 0 为中心").tag("center")
                    Text("以 0 为左边界").tag("left")
                }.frame(maxWidth: 300)
            }
            if configuration.kind == .histogram {
                Picker("纵轴", selection: chartBinding(\.scale, fallback: "count")) {
                    Text("频数").tag("count")
                    Text("相对频率").tag("relative")
                    Text("概率密度").tag("density")
                }.frame(maxWidth: 300)
            } else if configuration.kind == .dotplot {
                Picker("点的横坐标", selection: chartBinding(\.position, fallback: "exact")) {
                    Text("原始数值").tag("exact")
                    Text("分箱中心").tag("binned")
                }.frame(maxWidth: 300)
            } else {
                Toggle("离群值单独绘制", isOn: chartBinding(\.excludeOutliers, fallback: true))
                ChartNumericField(label: "纵向位置", value: configuration.verticalOffset) { try updateChart(\.verticalOffset, to: $0) }
                ChartNumericField(label: "箱体高度", value: configuration.boxHeight) { try updateChart(\.boxHeight, to: $0) }
            }
        }.font(.callout)
    }

    @ViewBuilder private var statisticsView: some View {
        if let summary = statistics.summary {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 12) {
                statistic("均值 / Mean", summary.mean)
                statistic("中位数 / Median", summary.median)
                statistic("最小值", summary.minimum)
                statistic("最大值", summary.maximum)
                if let value = summary.sampleStandardDeviation { statistic("样本标准差", value) }
            }
        }
        if let error = statistics.summaryError { Text("统计：\(error)").font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
        if let result = statistics.chart { TableStatisticalChart(result: result) }
        if let error = statistics.chartError { Label(error, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.red).textSelection(.enabled) }
    }

    private func statistic(_ label: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(AxiomFormatting.number(value)).monospacedDigit().textSelection(.enabled)
        }
    }

    private func selectChart(_ kind: String) {
        guard let kind = StatisticalChartConfiguration.Kind(rawValue: kind) else { table.chart = nil; return }
        var configuration = table.chart ?? StatisticalChartConfiguration(column: statisticsColumn)
        configuration.kind = kind
        do { table.chart = try configuration.validated(columnCount: table.columns.count); errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }

    private func updateChart<T>(_ keyPath: WritableKeyPath<StatisticalChartConfiguration, T>, to value: T) throws {
        guard var configuration = table.chart else { return }
        configuration[keyPath: keyPath] = value
        table.chart = try configuration.validated(columnCount: table.columns.count)
        errorMessage = nil
    }

    private func chartBinding<T>(_ keyPath: WritableKeyPath<StatisticalChartConfiguration, T>, fallback: T) -> Binding<T> {
        Binding(get: { table.chart?[keyPath: keyPath] ?? fallback }, set: { value in
            do { try updateChart(keyPath, to: value) } catch { errorMessage = error.localizedDescription }
        })
    }

    private func updateStatistics() async {
        let snapshot = table, selected = statisticsColumn
        calculating = true
        statistics = TableStatisticsSnapshot()
        do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
        let worker = Task.detached(priority: .userInitiated) {
            var result = TableStatisticsSnapshot()
            do { result.summary = try Statistics.summary(snapshot.numericColumn(selected)) }
            catch { result.summaryError = error.localizedDescription }
            if snapshot.chart != nil {
                do { result.chart = try TableChartEvaluator.evaluate(snapshot) }
                catch { result.chartError = error.localizedDescription }
            }
            return result
        }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled, snapshot == table, selected == statisticsColumn else { return }
        statistics = result
        calculating = false
    }

    private func removeColumn(_ index: Int) {
        do {
            let removedChart = table.chart?.column == index
            table = try NativeTableEdits.removingColumn(index, from: table)
            if statisticsColumn > index { statisticsColumn -= 1 }
            statisticsColumn = min(statisticsColumn, max(0, table.columns.count - 1))
            statusMessage = removedChart ? "图表引用的列已删除。重新选择统计列后可启用图表。" : nil
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }

    private func columnBinding(_ index: Int) -> Binding<String> {
        Binding(get: { table.columns.indices.contains(index) ? table.columns[index] : "" },
                set: { if table.columns.indices.contains(index) { table.columns[index] = $0 } })
    }
    private func cellBinding(_ row: Int, _ column: Int) -> Binding<String> {
        Binding(get: { table.rows.indices.contains(row) && table.rows[row].indices.contains(column) ? table.rows[row][column] : "" },
                set: { if table.rows.indices.contains(row), table.rows[row].indices.contains(column) { table.rows[row][column] = $0 } })
    }
    private func paste() {
        guard let text = NSPasteboard.general.string(forType: .string) else { errorMessage = "剪贴板中没有可读取的文本。"; return }
        do {
            let previousChart = table.chart
            let replacement = try DelimitedText.decode(text, delimiter: text.contains("\t") ? "\t" : ",", hasHeader: true)
            table = NativeTableEdits.replacing(replacement, preservingChartFrom: table)
            statisticsColumn = table.chart?.column ?? 0
            statusMessage = previousChart != nil && table.chart == nil ? "原图表引用的列名在新表格中不唯一或不存在，图表已关闭。" : nil
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct TableStatisticsInput: Equatable { var table: TableData; var column: Int }
private struct TableStatisticsSnapshot: Sendable {
    var summary: StatisticalSummary?
    var chart: TableChartResult?
    var summaryError: String?
    var chartError: String?
}

private struct ChartNumericField: View {
    var label: String
    var value: Double
    var update: (Double) throws -> Void
    @State private var draft = ""
    @State private var error: String?
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                TextField(label, text: $draft).textFieldStyle(.roundedBorder).frame(width: 140)
                    .focused($focused).onSubmit(commit)
                    .accessibilityLabel(label).help("输入数值，按 Return 或移开焦点以应用。")
            }
            if let error { Text("尚未应用：" + error).font(.caption).foregroundStyle(.red) }
        }
        .onAppear { draft = String(value) }
        .onChange(of: value) { _, newValue in draft = String(newValue); error = nil }
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
    }
    private func commit() {
        guard let number = Double(draft.trimmingCharacters(in: .whitespacesAndNewlines)), number.isFinite else { error = "请输入有限数值。"; return }
        do { if number != value { try update(number) }; error = nil }
        catch { self.error = error.localizedDescription }
    }
}

private struct TableStatisticalChart: View {
    var result: TableChartResult
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let histogram = result.histogram { histogramChart(histogram) }
            if let dotplot = result.dotplot { dotChart(dotplot) }
            if let boxplot = result.boxplot { boxChart(boxplot) }
        }
    }

    private func histogramChart(_ plot: HistogramPlot) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Chart(Array(plot.bins.enumerated()), id: \.offset) { item in
                BarMark(xStart: .value("下界", item.element.lower), xEnd: .value("上界", item.element.upper), y: .value(scaleName(plot.scale), item.element.height))
                    .accessibilityLabel(Text("区间 \(AxiomFormatting.number(item.element.lower)) 到 \(AxiomFormatting.number(item.element.upper))，左闭右开"))
                    .accessibilityValue(Text("\(scaleName(plot.scale)) \(AxiomFormatting.number(item.element.height))，频数 \(item.element.count)"))
            }
            .chartXAxisLabel(result.columnName).chartYAxisLabel(scaleName(plot.scale)).frame(height: 220)
            Text("共 \(plot.sampleCount) 项。分箱为左闭右开区间，边界值归入右侧分箱。").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func dotChart(_ plot: DotPlot) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Chart(plot.points, id: \.sourceIndex) { point in
                PointMark(x: .value(result.columnName, point.x), y: .value("堆叠位置", point.stack)).symbolSize(35)
                    .accessibilityLabel(Text("原表第 \(point.sourceIndex + 1) 行"))
                    .accessibilityValue(Text("原始数值 \(AxiomFormatting.number(point.value))，显示横坐标 \(AxiomFormatting.number(point.x))，堆叠位置 \(point.stack)"))
            }
            .chartXAxisLabel(result.columnName).chartYAxisLabel("分箱内堆叠位置")
            .chartYScale(domain: 0...(max(1, plot.points.map(\.stack).max() ?? 1) + 1)).frame(height: 220)
            Text(plot.position == .exact ? "横坐标保留每项原始数值，点在各分箱内依数值排序堆叠。" : "横坐标置于分箱中心，原始数值和行号保留在每个点的辅助功能描述中。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func boxChart(_ box: BoxPlot) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Chart {
                RectangleMark(xStart: .value("Q1", box.firstQuartile), xEnd: .value("Q3", box.thirdQuartile),
                              yStart: .value("下边界", box.verticalOffset - box.boxHeight / 2), yEnd: .value("上边界", box.verticalOffset + box.boxHeight / 2))
                    .opacity(0.25).accessibilityLabel("四分位箱体")
                    .accessibilityValue(Text("Q1 \(AxiomFormatting.number(box.firstQuartile))，Q3 \(AxiomFormatting.number(box.thirdQuartile))"))
                RuleMark(xStart: .value("下须", box.lowerWhisker), xEnd: .value("Q1", box.firstQuartile), y: .value("位置", box.verticalOffset))
                    .accessibilityLabel("下须").accessibilityValue(Text(AxiomFormatting.number(box.lowerWhisker)))
                RuleMark(xStart: .value("Q3", box.thirdQuartile), xEnd: .value("上须", box.upperWhisker), y: .value("位置", box.verticalOffset))
                    .accessibilityLabel("上须").accessibilityValue(Text(AxiomFormatting.number(box.upperWhisker)))
                RuleMark(x: .value("下须端", box.lowerWhisker), yStart: .value("下端", box.verticalOffset - box.boxHeight / 4), yEnd: .value("上端", box.verticalOffset + box.boxHeight / 4)).accessibilityHidden(true)
                RuleMark(x: .value("上须端", box.upperWhisker), yStart: .value("下端", box.verticalOffset - box.boxHeight / 4), yEnd: .value("上端", box.verticalOffset + box.boxHeight / 4)).accessibilityHidden(true)
                RuleMark(x: .value("中位数", box.median), yStart: .value("下端", box.verticalOffset - box.boxHeight / 2), yEnd: .value("上端", box.verticalOffset + box.boxHeight / 2))
                    .lineStyle(StrokeStyle(lineWidth: 2)).accessibilityLabel("中位数").accessibilityValue(Text(AxiomFormatting.number(box.median)))
                ForEach(Array(box.outliers.enumerated()), id: \.offset) { item in
                    PointMark(x: .value("离群值", item.element), y: .value("位置", box.verticalOffset))
                        .foregroundStyle(.orange).accessibilityLabel("离群值").accessibilityValue(Text(AxiomFormatting.number(item.element)))
                }
            }
            .chartXAxisLabel(result.columnName).chartYAxisLabel("纵向位置").frame(height: 220)
            Text("四分位数采用 Moore–McCabe：奇数样本排除中位数后分半。检测到 \(box.identifiedOutlierCount) 个超出 1.5 IQR 的值。")
                .font(.caption).foregroundStyle(.secondary)
            if !box.excludeOutliers { Text("须线包含全部样本的最小值与最大值。").font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func scaleName(_ scale: HistogramScale) -> String {
        switch scale { case .count: "频数"; case .relative: "相对频率"; case .density: "概率密度" }
    }
}
#endif
