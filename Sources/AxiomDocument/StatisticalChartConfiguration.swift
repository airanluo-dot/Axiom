import Foundation

/// Optional table presentation is editable document data, shared with Agents.
public struct StatisticalChartConfiguration: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case histogram, dotplot, boxplot }
    public var kind: Kind
    public var column: Int
    public var binWidth: Double
    public var alignment: String
    public var scale: String
    public var position: String
    public var excludeOutliers: Bool
    public var verticalOffset: Double
    public var boxHeight: Double
    public init(kind: Kind = .histogram, column: Int = 0, binWidth: Double = 1, alignment: String = "center", scale: String = "count", position: String = "exact", excludeOutliers: Bool = true, verticalOffset: Double = 1, boxHeight: Double = 1) {
        self.kind = kind; self.column = column; self.binWidth = binWidth
        self.alignment = alignment; self.scale = scale; self.position = position
        self.excludeOutliers = excludeOutliers; self.verticalOffset = verticalOffset; self.boxHeight = boxHeight
    }
    public func validated(columnCount: Int) throws -> Self {
        guard (0..<columnCount).contains(column) else { throw DocumentError.invalid("The statistical chart column does not exist in its table") }
        guard binWidth.isFinite, binWidth > 0, ["center", "left"].contains(alignment),
              ["count", "relative", "density"].contains(scale), ["exact", "binned"].contains(position),
              verticalOffset.isFinite, boxHeight.isFinite, boxHeight > 0,
              (verticalOffset - boxHeight / 2).isFinite, (verticalOffset + boxHeight / 2).isFinite else {
            throw DocumentError.invalid("Invalid statistical chart width, alignment, scale, position or box dimensions")
        }
        return self
    }
}
