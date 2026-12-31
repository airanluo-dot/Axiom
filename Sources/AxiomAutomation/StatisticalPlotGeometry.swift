import Foundation
import AxiomMath
import AxiomPlot

/// Original typed input, shared statistical result and retained world geometry.
/// Coordinates are finite binary64 projections, not replacements for source data.
public struct StatisticalPlotGeometry: Codable, Sendable {
    public let source: MathStatisticalPlot
    public let chart: TableChartResult
    public let region: Region2D
}

/// Both statistical chart exports and ordinary graph workspaces consume these
/// world-coordinate marks. Neither adapter recomputes bins, quartiles or fences.
enum StatisticalDataMarks {
    enum Mark {
        case rectangle(lower: Point2D, upper: Point2D, description: String)
        case line([Point2D])
        case dot(Point2D, description: String)
    }

    static func make(_ result: TableChartResult) throws -> [Mark] {
        var marks: [Mark] = []
        switch result.configuration.kind {
        case .histogram:
            guard let plot = result.histogram else { throw AutomationError.invalidArgument("Missing histogram data") }
            for (index, bin) in plot.bins.enumerated() {
                if index & 1023 == 0 { try Task.checkCancellation() }
                let detail = "[\(bin.lower), \(bin.upper)): count=\(bin.count), relative=\(bin.relativeFrequency), density=\(bin.density), height=\(bin.height)"
                marks.append(.rectangle(lower: .init(x: bin.lower, y: 0),
                                        upper: .init(x: bin.upper, y: bin.height), description: detail))
            }
        case .dotplot:
            guard let plot = result.dotplot else { throw AutomationError.invalidArgument("Missing dot plot data") }
            for (index, dot) in plot.points.enumerated() {
                if index & 1023 == 0 { try Task.checkCancellation() }
                let detail = "observation \(dot.sourceIndex + 1): value=\(dot.value), plotted x=\(dot.x), stack=\(dot.stack), bin=\(dot.binIndex)"
                marks.append(.dot(.init(x: dot.x, y: Double(dot.stack)), description: detail))
            }
        case .boxplot:
            guard let plot = result.boxplot else { throw AutomationError.invalidArgument("Missing box plot data") }
            let half = plot.boxHeight / 2, cap = plot.boxHeight / 4, offset = plot.verticalOffset
            guard offset - half < offset + half else {
                throw AutomationError.notSupported("Box height cannot be resolved at this vertical offset in binary64")
            }
            marks.append(.rectangle(lower: .init(x: plot.firstQuartile, y: offset - half),
                                    upper: .init(x: plot.thirdQuartile, y: offset + half),
                                    description: "Q1=\(plot.firstQuartile), median=\(plot.median), Q3=\(plot.thirdQuartile)"))
            marks.append(.line([.init(x: plot.lowerWhisker, y: offset), .init(x: plot.firstQuartile, y: offset)]))
            marks.append(.line([.init(x: plot.thirdQuartile, y: offset), .init(x: plot.upperWhisker, y: offset)]))
            marks.append(.line([.init(x: plot.lowerWhisker, y: offset - cap), .init(x: plot.lowerWhisker, y: offset + cap)]))
            marks.append(.line([.init(x: plot.upperWhisker, y: offset - cap), .init(x: plot.upperWhisker, y: offset + cap)]))
            marks.append(.line([.init(x: plot.median, y: offset - half), .init(x: plot.median, y: offset + half)]))
            for (index, outlier) in plot.outliers.enumerated() {
                if index & 1023 == 0 { try Task.checkCancellation() }
                marks.append(.dot(.init(x: outlier, y: offset), description: "outlier=\(outlier)"))
            }
        }
        return marks
    }

    static func region(_ result: TableChartResult, maximumVertices: Int) throws -> Region2D {
        guard (1...10_000_000).contains(maximumVertices) else {
            throw MathError.resourceLimit("The statistical plot family exhausted its retained-vertex budget")
        }
        var polygons: [[Point2D]] = [], segments: [[Point2D]] = [], retained = 0
        func consume(_ count: Int) throws {
            try Task.checkCancellation()
            guard count <= maximumVertices - retained else {
                throw MathError.resourceLimit("The statistical plot family exceeds its retained-vertex budget")
            }
            retained += count
        }
        for mark in try make(result) {
            switch mark {
            case .rectangle(let lower, let upper, _):
                guard lower.isFinite, upper.isFinite else { throw AutomationError.invalidArgument("Statistical rectangle coordinates must be finite") }
                // Empty histogram bins stay in the mathematical result, without
                // inventing positive-area bars. A collapsed box remains a line.
                if lower.y == upper.y { continue }
                try consume(9)
                let corners = [lower, Point2D(x: upper.x, y: lower.y), upper, Point2D(x: lower.x, y: upper.y)]
                polygons.append(corners); segments.append(corners + [lower])
            case .line(let points):
                guard points.allSatisfy(\.isFinite) else { throw AutomationError.invalidArgument("Statistical line coordinates must be finite") }
                try consume(points.count); segments.append(points)
            case .dot(let point, _):
                guard point.isFinite else { throw AutomationError.invalidArgument("Statistical dot coordinates must be finite") }
                try consume(1); segments.append([point])
            }
        }
        return Region2D(polygons: polygons, boundary: Curve2D(segments: segments), evaluationCount: 0)
    }
}
