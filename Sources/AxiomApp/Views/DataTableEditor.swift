#if os(macOS)
import SwiftUI
import AppKit
import Charts
import AxiomDocument
import AxiomNumerics

struct DataTableEditor: View {
    @Binding var table: TableData
    @State private var statisticsColumn = 0
    @State private var errorMessage: String?
    @State private var showsHistogram = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("添加行", systemImage: "plus") {
                    if table.columns.isEmpty { table.columns = ["x", "y"] }
                    table.rows.append(Array(repeating: "", count: table.columns.count))
                }
                Button("添加列", systemImage: "rectangle.split.3x1") {
                    table.columns.append("c\(table.columns.count + 1)")
                    for row in table.rows.indices { table.rows[row].append("") }
                }
                Button("粘贴表格", systemImage: "doc.on.clipboard") { paste() }
                Spacer()
                Text("\(table.rows.count) 行 × \(table.columns.count) 列").foregroundStyle(.secondary)
            }.controlSize(.small)
            if let errorMessage { Text(errorMessage).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 1) {
                        Text("#").frame(width: 42)
                        ForEach(table.columns.indices, id: \.self) { column in
                            TextField("列名", text: columnBinding(column))
                                .font(.headline).textFieldStyle(.plain).padding(7).frame(width: 125)
                                .accessibilityLabel("第 \(column + 1) 列名称")
                                .contextMenu {
                                    Button("删除此列", role: .destructive) {
                                        table.columns.remove(at: column)
                                        for row in table.rows.indices { table.rows[row].remove(at: column) }
                                        statisticsColumn = min(statisticsColumn, max(0, table.columns.count - 1))
                                    }
                                }
                        }
                    }
                    .background(.quaternary)
                    ForEach(table.rows.indices, id: \.self) { row in
                        HStack(spacing: 1) {
                            Text("\(row + 1)").font(.caption).foregroundStyle(.secondary).frame(width: 42)
                                .contextMenu { Button("删除此行", role: .destructive) { table.rows.remove(at: row) } }
                            ForEach(table.columns.indices, id: \.self) { column in
                                TextField("", text: cellBinding(row, column))
                                    .font(.system(.body, design: .monospaced))
                                    .textFieldStyle(.plain).padding(7).frame(width: 125)
                                    .accessibilityLabel("第 \(row + 1) 行，\(table.columns[column])")
                            }
                        }
                        Divider()
                    }
                }
            }
            .frame(minHeight: 130, maxHeight: 360)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
            if !table.columns.isEmpty, !table.rows.isEmpty {
                HStack {
                    Picker("统计列", selection: $statisticsColumn) {
                        ForEach(table.columns.indices, id: \.self) { index in Text(table.columns[index]).tag(index) }
                    }.frame(width: 240)
                    Toggle("直方图", isOn: $showsHistogram).toggleStyle(.button)
                }
                statisticsView
            }
        }
    }

    @ViewBuilder private var statisticsView: some View {
        switch summary() {
        case .success(let summary):
            HStack(alignment: .top, spacing: 22) {
                statistic("均值 / Mean", summary.mean)
                statistic("中位数 / Median", summary.median)
                statistic("最小值", summary.minimum)
                statistic("最大值", summary.maximum)
                if let sd = summary.sampleStandardDeviation { statistic("样本标准差", sd) }
            }
            if showsHistogram, let data = try? table.numericColumn(statisticsColumn),
               let bins = try? StatisticalPlots.histogram(data, binCount: max(1, min(30, Int(sqrt(Double(data.count)))))) {
                Chart(Array(bins.enumerated()), id: \.offset) { item in
                    BarMark(xStart: .value("下界", item.element.lower),
                            xEnd: .value("上界", item.element.upper),
                            y: .value("数量", item.element.count))
                }
                .chartXAxisLabel(table.columns[statisticsColumn])
                .chartYAxisLabel("数量")
                .frame(height: 220)
            }
        case .failure(let error):
            Text("统计：\(error.localizedDescription)").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func summary() -> Result<StatisticalSummary, Error> {
        Result { try Statistics.summary(table.numericColumn(statisticsColumn)) }
    }

    private func statistic(_ label: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(AxiomFormatting.number(value)).monospacedDigit().textSelection(.enabled)
        }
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
            table = try DelimitedText.decode(text, delimiter: text.contains("\t") ? "\t" : ",", hasHeader: true)
            statisticsColumn = 0
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }
}
#endif
