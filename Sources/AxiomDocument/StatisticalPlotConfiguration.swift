import Foundation

/// Display choices for expression-based statistical plots. Observations and bin
/// width remain in MathBlock.source; saving settings never rewrites that source.
public struct StatisticalPlotConfiguration: Codable, Equatable, Sendable {
    public var alignment: String
    public var scale: String
    public var position: String
    public var excludeOutliers: Bool
    public var verticalOffset: Double
    public var boxHeight: Double

    public init(alignment: String = "center", scale: String = "count", position: String = "exact",
                excludeOutliers: Bool = true, verticalOffset: Double = 1, boxHeight: Double = 1) {
        self.alignment = alignment; self.scale = scale; self.position = position
        self.excludeOutliers = excludeOutliers; self.verticalOffset = verticalOffset; self.boxHeight = boxHeight
    }

    public func validated() throws -> Self {
        guard ["center", "left"].contains(alignment) else {
            throw DocumentError.invalid("Statistical alignment must be center or left")
        }
        guard ["count", "relative", "density"].contains(scale) else {
            throw DocumentError.invalid("Statistical scale must be count, relative or density")
        }
        guard ["exact", "binned"].contains(position) else {
            throw DocumentError.invalid("Statistical position must be exact or binned")
        }
        let lower = verticalOffset - boxHeight / 2, upper = verticalOffset + boxHeight / 2
        guard verticalOffset.isFinite, boxHeight.isFinite, boxHeight > 0,
              lower.isFinite, upper.isFinite, lower < upper else {
            throw DocumentError.invalid("Statistical boxHeight must be positive and resolvable at a finite verticalOffset")
        }
        return self
    }

    private enum CodingKeys: String, CodingKey {
        case alignment, scale, position, excludeOutliers, verticalOffset, boxHeight
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ type: T.Type, _ key: CodingKeys, _ fallback: T) throws -> T {
            c.contains(key) ? try c.decode(type, forKey: key) : fallback
        }
        self.init(alignment: try read(String.self, .alignment, "center"),
                  scale: try read(String.self, .scale, "count"),
                  position: try read(String.self, .position, "exact"),
                  excludeOutliers: try read(Bool.self, .excludeOutliers, true),
                  verticalOffset: try read(Double.self, .verticalOffset, 1),
                  boxHeight: try read(Double.self, .boxHeight, 1))
        _ = try validated()
    }
}
