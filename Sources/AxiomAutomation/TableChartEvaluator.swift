import Foundation
import AxiomDocument
import AxiomNumerics

public struct TableChartResult: Codable, Sendable, Equatable {
    public let configuration: StatisticalChartConfiguration
    public let columnName: String
    public let histogram: HistogramPlot?
    public let dotplot: DotPlot?
    public let boxplot: BoxPlot?
}

public enum TableChartEvaluator {
    public static func evaluate(_ table: TableData) throws -> TableChartResult {
        guard let chart = table.chart else { throw AutomationError.invalidArgument("This table has no saved statistical chart configuration") }
        guard table.rows.allSatisfy({ $0.count == table.columns.count }) else { throw AutomationError.invalidArgument("Table rows have inconsistent column counts") }
        _ = try chart.validated(columnCount: table.columns.count)
        let data = try table.numericColumn(chart.column)
        guard let alignment = StatisticalBinAlignment(rawValue: chart.alignment),
              let scale = HistogramScale(rawValue: chart.scale), let position = DotPlotPosition(rawValue: chart.position) else {
            throw AutomationError.invalidArgument("Unsupported statistical chart setting")
        }
        let histogram: HistogramPlot?, dotplot: DotPlot?, boxplot: BoxPlot?
        switch chart.kind {
        case .histogram:
            histogram = try StatisticalPlots.histogram(data, binWidth: chart.binWidth, alignment: alignment, scale: scale)
            dotplot = nil; boxplot = nil
        case .dotplot:
            dotplot = try StatisticalPlots.dotplot(data, binWidth: chart.binWidth, alignment: alignment, position: position)
            histogram = nil; boxplot = nil
        case .boxplot:
            boxplot = try StatisticalPlots.boxplot(data, excludeOutliers: chart.excludeOutliers, verticalOffset: chart.verticalOffset, boxHeight: chart.boxHeight)
            histogram = nil; dotplot = nil
        }
        return TableChartResult(configuration: chart, columnName: table.columns[chart.column], histogram: histogram, dotplot: dotplot, boxplot: boxplot)
    }
}

extension AutomationService {
    func tableChartOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        if let table = a["table"] {
            guard a["document"] == nil, a["path"] == nil, a["blockID"] == nil else { throw AutomationError.invalidArgument("Supply a table or a workspace block, not both") }
            return try .from(TableChartEvaluator.evaluate(table.decode(TableData.self)))
        }
        let document: WorkspaceDocument
        if let path = a["path"]?.stringValue { document = try DocumentStore().load(from: resolvedURL(path)) }
        else { document = try workspace(a) }
        let candidates = document.blocks.filter { block in
            block.kind == .table && (a["blockID"]?.stringValue.map { $0.caseInsensitiveCompare(block.id.uuidString) == .orderedSame } ?? (block.table?.chart != nil))
        }
        guard candidates.count == 1, let table = candidates.first?.table else { throw AutomationError.invalidArgument("Select exactly one table with a chart using blockID") }
        return try .from(TableChartEvaluator.evaluate(table))
    }
}
