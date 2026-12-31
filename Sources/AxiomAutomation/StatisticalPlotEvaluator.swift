import Foundation
import AxiomMath
import AxiomDocument
import AxiomNumerics

/// Presentation choices independent of the expression's original data/width.
public struct StatisticalPlotOptions: Codable, Sendable, Equatable {
    public var alignment: StatisticalBinAlignment
    public var scale: HistogramScale
    public var position: DotPlotPosition
    public var excludeOutliers: Bool
    public var verticalOffset: Double
    public var boxHeight: Double

    public init(alignment: StatisticalBinAlignment = .center, scale: HistogramScale = .count,
                position: DotPlotPosition = .exact, excludeOutliers: Bool = true,
                verticalOffset: Double = 1, boxHeight: Double = 1) {
        self.alignment = alignment; self.scale = scale; self.position = position
        self.excludeOutliers = excludeOutliers; self.verticalOffset = verticalOffset; self.boxHeight = boxHeight
    }

    public init(configuration: StatisticalPlotConfiguration?) throws {
        let value = try (configuration ?? .init()).validated()
        guard let alignment = StatisticalBinAlignment(rawValue: value.alignment),
              let scale = HistogramScale(rawValue: value.scale),
              let position = DotPlotPosition(rawValue: value.position) else {
            throw AutomationError.invalidArgument("Statistical document options do not match the shared plot types")
        }
        self.init(alignment: alignment, scale: scale, position: position,
                  excludeOutliers: value.excludeOutliers,
                  verticalOffset: value.verticalOffset, boxHeight: value.boxHeight)
    }

    private enum CodingKeys: String, CodingKey { case alignment, scale, position, excludeOutliers, verticalOffset, boxHeight }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(alignment: try c.decodeIfPresent(StatisticalBinAlignment.self, forKey: .alignment) ?? .center,
                  scale: try c.decodeIfPresent(HistogramScale.self, forKey: .scale) ?? .count,
                  position: try c.decodeIfPresent(DotPlotPosition.self, forKey: .position) ?? .exact,
                  excludeOutliers: try c.decodeIfPresent(Bool.self, forKey: .excludeOutliers) ?? true,
                  verticalOffset: try c.decodeIfPresent(Double.self, forKey: .verticalOffset) ?? 1,
                  boxHeight: try c.decodeIfPresent(Double.self, forKey: .boxHeight) ?? 1)
    }
}

public enum StatisticalPlotEvaluator {
    /// Same result model and numerical algorithms as persisted table charts.
    /// The expression source does not pass through decimal text or a table cell.
    public static func evaluate(_ source: MathStatisticalPlot, options: StatisticalPlotOptions = .init()) throws -> TableChartResult {
        let data = try source.exactObservations(), width = try source.exactBinWidth()
        let projected = try source.data.map { try $0.requireReal() }
        let kind: StatisticalChartConfiguration.Kind
        switch source.kind { case .histogram: kind = .histogram; case .dotplot: kind = .dotplot; case .boxplot: kind = .boxplot }
        let configuration = try StatisticalChartConfiguration(kind: kind, binWidth: source.binWidth.requireReal(),
            alignment: options.alignment.rawValue, scale: options.scale.rawValue, position: options.position.rawValue,
            excludeOutliers: options.excludeOutliers, verticalOffset: options.verticalOffset, boxHeight: options.boxHeight).validated(columnCount: 1)
        let histogram: HistogramPlot?, dotplot: DotPlot?, boxplot: BoxPlot?
        switch source.kind {
        case .histogram:
            histogram = try StatisticalPlots.histogram(exactData: data, binWidth: width, alignment: options.alignment, scale: options.scale)
            dotplot = nil; boxplot = nil
        case .dotplot:
            dotplot = try StatisticalPlots.dotplot(exactData: data, projectedData: projected, binWidth: width,
                                                  alignment: options.alignment, position: options.position)
            histogram = nil; boxplot = nil
        case .boxplot:
            boxplot = try StatisticalPlots.boxplot(exactData: data, projectedData: projected,
                excludeOutliers: options.excludeOutliers, verticalOffset: options.verticalOffset, boxHeight: options.boxHeight)
            histogram = nil; dotplot = nil
        }
        return TableChartResult(configuration: configuration, columnName: "data", histogram: histogram, dotplot: dotplot, boxplot: boxplot)
    }
}
