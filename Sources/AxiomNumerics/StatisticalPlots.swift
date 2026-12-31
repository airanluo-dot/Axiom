import Foundation
import AxiomMath

public enum StatisticalBinAlignment: String, Codable, Sendable, CaseIterable { case center, left }
public enum HistogramScale: String, Codable, Sendable, CaseIterable { case count, relative, density }
public enum DotPlotPosition: String, Codable, Sendable, CaseIterable { case exact, binned }

public struct HistogramBin: Codable, Sendable, Equatable {
    public let lower: Double
    public let upper: Double
    public let center: Double
    public let count: Int
    public let relativeFrequency: Double
    public let density: Double
    /// The ordinate selected by HistogramPlot.scale.
    public let height: Double
}

public struct HistogramPlot: Codable, Sendable, Equatable {
    public let bins: [HistogramBin]
    public let binWidth: Double
    public let alignment: StatisticalBinAlignment
    public let scale: HistogramScale
    public let sampleCount: Int
    public let boundaryRule: String
}

public struct DotCount: Codable, Sendable, Equatable {
    public let value: Double
    public let count: Int
}

public struct DotPlotPoint: Codable, Sendable, Equatable {
    /// Zero-based position in the input data, retained after display sorting.
    public let sourceIndex: Int
    public let value: Double
    public let x: Double
    /// One-based vertical stack within the selected bin.
    public let stack: Int
    public let binIndex: Int
}

public struct DotPlot: Codable, Sendable, Equatable {
    public let points: [DotPlotPoint]
    public let binWidth: Double
    public let alignment: StatisticalBinAlignment
    public let position: DotPlotPosition
    public let sampleCount: Int
    public let boundaryRule: String
    public let stackOrder: String
}

public struct BoxPlot: Codable, Sendable, Equatable {
    public let minimum: Double
    public let maximum: Double
    public let firstQuartile: Double
    public let median: Double
    public let thirdQuartile: Double
    public let lowerWhisker: Double
    public let upperWhisker: Double
    /// Observations to draw individually when excludeOutliers is enabled.
    /// Whiskers reach the sample extrema and this list is empty otherwise.
    public let outliers: [Double]
    public let identifiedOutlierCount: Int
    public let excludeOutliers: Bool
    public let verticalOffset: Double
    public let boxHeight: Double
    public let sampleCount: Int
    public let quartileMethod: String
}

/// Native, serializable plot data shared by the UI and automation adapters.
/// The public feature conventions follow the Desmos Data Visualizations guide:
/// https://help.desmos.com/hc/en-us/articles/360022405991-Data-Visualizations
/// Axiom specifies half-open bins and stable stack order explicitly because the
/// guide does not define edge ties or ordering of dots within a bin.
public enum StatisticalPlots {
    private static let maximumBins = 100_000
    private static let boundaryRule = "[lower, upper) on the unrounded source grid; a value on an exact shared edge belongs to the bin on the right; displayed coordinates are binary64 projections"

    public static func histogram(_ data: [Double], binWidth: Double = 1, alignment: StatisticalBinAlignment = .center, scale: HistogramScale = .count) throws -> HistogramPlot {
        try validateData(data)
        let grid = try BinGrid(width: binWidth, alignment: alignment)
        var indices: [Int] = []
        indices.reserveCapacity(data.count)
        for (offset, value) in data.enumerated() {
            if offset % 1024 == 0 { try Task.checkCancellation() }
            indices.append(try grid.index(for: value))
        }

        return try histogram(indices: indices, width: binWidth, alignment: alignment, scale: scale,
                             exactWidth: grid.exact.width, geometry: grid.geometry)
    }

    // Both source types share counting, empty-bin topology, limits and metadata.
    static func histogram(indices: [Int], width: Double, alignment: StatisticalBinAlignment, scale: HistogramScale,
                          exactWidth: Rational? = nil, geometry: (Int) throws -> (lower: Double, upper: Double, center: Double)) throws -> HistogramPlot {
        let first = indices.min()!, last = indices.max()!
        let count = last - first + 1
        guard count <= maximumBins else { throw NumericsError.invalidArgument("The histogram would require more than 100000 bins; increase binWidth.") }
        var counts = Array(repeating: 0, count: count)
        for index in indices { counts[index - first] += 1 }
        var bins: [HistogramBin] = []
        bins.reserveCapacity(count)
        // Each count has one relative frequency and one density at the
        // common width. Project these from the unrounded ratio once, even
        // for many empty bins or repeated counts in a sparse distribution.
        var frequencies: [Int: HistogramBin] = [:]
        for offset in 0..<count {
            if offset % 1024 == 0 { try Task.checkCancellation() }
            let geometry = try geometry(first + offset)
            let n = counts[offset]
            if let cached = frequencies[n] {
                bins.append(HistogramBin(lower: geometry.lower, upper: geometry.upper, center: geometry.center,
                                         count: n, relativeFrequency: cached.relativeFrequency,
                                         density: cached.density, height: cached.height))
            } else {
                let item = try bin(lower: geometry.lower, upper: geometry.upper, center: geometry.center,
                                   count: n, sampleCount: indices.count, width: width, scale: scale, exactWidth: exactWidth)
                frequencies[n] = item
                bins.append(item)
            }
        }
        return HistogramPlot(bins: bins, binWidth: width, alignment: alignment, scale: scale, sampleCount: indices.count, boundaryRule: boundaryRule)
    }

    /// Explicit compatibility mode: divide the observed extent into binCount
    /// bins and include the maximum in the final bin. Omitting binCount selects
    /// the width-based, origin-aligned API above, whose default binWidth is one.
    public static func histogram(_ data: [Double], binCount: Int) throws -> [HistogramBin] {
        try validateData(data)
        guard binCount > 0, binCount <= maximumBins else { throw NumericsError.invalidArgument("Histogram bin count must be 1...100000.") }
        let minimum = data.min()!, maximum = data.max()!
        let lower = minimum == maximum ? minimum - 0.5 : minimum
        let upper = minimum == maximum ? maximum + 0.5 : maximum
        let span = upper - lower, width = span / Double(binCount)
        guard span.isFinite, width.isFinite, width > 0 else { throw NumericsError.unsupported("The histogram extent cannot be represented at this bin count in binary64.") }
        var counts = Array(repeating: 0, count: binCount)
        for value in data {
            let position = (value - lower) / width
            guard position.isFinite else { throw NumericsError.nonFiniteResult }
            let index = position <= 0 ? 0 : position >= Double(binCount) ? binCount - 1 : Int(position)
            counts[index] += 1
        }
        var bins: [HistogramBin] = []
        for index in 0..<binCount {
            let a = lower + Double(index) * width
            let b = index + 1 == binCount ? upper : lower + Double(index + 1) * width
            guard a < b, a.isFinite, b.isFinite else { throw NumericsError.unsupported("Adjacent histogram edges cannot be distinguished in binary64.") }
            bins.append(try bin(lower: a, upper: b, center: midpoint(a, b), count: counts[index], sampleCount: data.count, width: b - a, scale: .count))
        }
        return bins
    }

    public static func dotplot(_ data: [Double], binWidth: Double = 1, alignment: StatisticalBinAlignment = .center, position: DotPlotPosition = .exact) throws -> DotPlot {
        try validateData(data)
        let grid = try BinGrid(width: binWidth, alignment: alignment)
        let indices = try data.enumerated().map { index, value in
            if index & 1023 == 0 { try Task.checkCancellation() }
            return try grid.index(for: value)
        }
        return try dotplot(data: data, indices: indices, width: binWidth, alignment: alignment, position: position, geometry: grid.geometry)
    }

    static func dotplot(data: [Double], indices: [Int], width: Double, alignment: StatisticalBinAlignment,
                        position: DotPlotPosition, exactData: [Rational]? = nil,
                        geometry: (Int) throws -> (lower: Double, upper: Double, center: Double)) throws -> DotPlot {
        var grouped: [Int: [Int]] = [:]
        for (sourceIndex, binIndex) in indices.enumerated() { grouped[binIndex, default: []].append(sourceIndex) }
        var points: [DotPlotPoint] = []
        points.reserveCapacity(data.count)
        for binIndex in grouped.keys.sorted() {
            try Task.checkCancellation()
            let center = try geometry(binIndex).center
            let members = try grouped[binIndex]!.sorted { a, b in
                try Task.checkCancellation()
                if let exactData { return exactData[a] == exactData[b] ? a < b : exactData[a] < exactData[b] }
                return data[a] == data[b] ? a < b : data[a] < data[b]
            }
            for (stack, sourceIndex) in members.enumerated() {
                let value = data[sourceIndex]
                points.append(DotPlotPoint(sourceIndex: sourceIndex, value: value, x: position == .exact ? value : center,
                                           stack: stack + 1, binIndex: binIndex))
            }
        }
        return DotPlot(points: points, binWidth: width, alignment: alignment, position: position, sampleCount: data.count,
                       boundaryRule: boundaryRule, stackOrder: "ascending value within each bin; equal values retain input order")
    }

    /// Exact-value frequencies without geometric binning, for callers that only
    /// need counts. Use dotplot for the complete plotted coordinates and stacks.
    public static func dotCounts(_ data: [Double]) throws -> [DotCount] {
        try validateData(data)
        var counts: [Double: Int] = [:]
        for value in data { counts[value, default: 0] += 1 }
        return counts.keys.sorted().map { DotCount(value: $0, count: counts[$0]!) }
    }

    /// Moore–McCabe quartiles: split an even sample into halves; remove the
    /// middle observation first for an odd sample. A singleton uses its sole
    /// value for every entry. The R7 quantile API in Statistics is unchanged.
    public static func boxplot(_ data: [Double], excludeOutliers: Bool = true, verticalOffset: Double = 1, boxHeight: Double = 1) throws -> BoxPlot {
        try validateData(data)
        guard verticalOffset.isFinite, boxHeight.isFinite, boxHeight > 0,
              (verticalOffset - boxHeight / 2).isFinite, (verticalOffset + boxHeight / 2).isFinite else {
            throw NumericsError.invalidArgument("Box-plot offset and positive height must produce finite display coordinates.")
        }
        let sorted = data.sorted(), n = sorted.count
        let medianValue = median(sorted, from: 0, through: n)
        let q1: Double, q3: Double
        if n == 1 { q1 = sorted[0]; q3 = sorted[0] }
        else {
            q1 = median(sorted, from: 0, through: n / 2)
            q3 = median(sorted, from: (n + 1) / 2, through: n)
        }
        // Classification uses the exact values of the binary64 observations,
        // including the unrounded medians of even halves. Display quartiles
        // retain their existing floating-point projection and signed zero.
        // Rounding either quartiles or fences first can absorb a real outlier.
        let q1Source: Rational, q3Source: Rational
        if n == 1 {
            q1Source = try Rational(exactBinary64: sorted[0]); q3Source = q1Source
        } else {
            q1Source = try exactMedian(sorted, from: 0, through: n / 2)
            q3Source = try exactMedian(sorted, from: (n + 1) / 2, through: n)
        }
        return try boxplot(sorted: sorted, firstQuartile: q1, median: medianValue, thirdQuartile: q3,
            q1Source: q1Source, q3Source: q3Source, excludeOutliers: excludeOutliers,
            verticalOffset: verticalOffset, boxHeight: boxHeight) { try Rational(exactBinary64: sorted[$0]) }
    }

    // Classification and whisker selection stay common to binary64 and typed
    // exact sources. The caller supplies unprojected quartiles and observations.
    static func boxplot(sorted: [Double], firstQuartile q1: Double, median medianValue: Double, thirdQuartile q3: Double,
                        q1Source: Rational, q3Source: Rational, excludeOutliers: Bool,
                        verticalOffset: Double, boxHeight: Double,
                        exactSource: (Int) throws -> Rational) throws -> BoxPlot {
        let n = sorted.count
        let distance = try ((q3Source - q1Source) * 3).divided(by: 2)
        let lowerFence = q1Source - distance, upperFence = q3Source + distance
        for source in [lowerFence, upperFence] {
            guard source.numerator.decimalDigitCount <= 100_000, source.denominator.decimalDigitCount <= 100_000 else {
                throw MathError.resourceLimit("Exact box-plot fences exceed 100000 digits")
            }
        }
        // The two strict comparisons form contiguous tails in sorted order.
        // Search the original binary64 samples, never a rounded fence. This
        // also avoids materializing either tail for the inclusive display.
        func firstIndex(where predicate: (Rational) -> Bool) throws -> Int {
            var low = 0, high = n
            while low < high {
                try Task.checkCancellation()
                let middle = low + (high - low) / 2
                if predicate(try exactSource(middle)) { high = middle }
                else { low = middle + 1 }
            }
            return low
        }
        let first = try firstIndex { $0 >= lowerFence }
        let end = try firstIndex { $0 > upperFence }
        guard first < end else { throw NumericsError.notConverged("Box-plot whiskers could not be determined.") }
        let lower = sorted[excludeOutliers ? first : 0]
        let upper = sorted[excludeOutliers ? end - 1 : n - 1]
        let identifiedCount = first + (n - end)
        var outliers: [Double] = []
        if excludeOutliers, identifiedCount > 0 {
            outliers.reserveCapacity(identifiedCount)
            outliers.append(contentsOf: sorted[..<first])
            outliers.append(contentsOf: sorted[end...])
        }
        try Task.checkCancellation()
        return BoxPlot(minimum: sorted[0], maximum: sorted[n - 1], firstQuartile: q1, median: medianValue, thirdQuartile: q3,
                       lowerWhisker: lower, upperWhisker: upper, outliers: outliers, identifiedOutlierCount: identifiedCount,
                       excludeOutliers: excludeOutliers, verticalOffset: verticalOffset, boxHeight: boxHeight, sampleCount: n,
                       quartileMethod: "Moore–McCabe; medians of halves, excluding an odd-length sample's median")
    }

    private static func validateData(_ data: [Double]) throws {
        guard !data.isEmpty else { throw NumericsError.invalidArgument("Statistical plots require at least one observation.") }
        for (index, value) in data.enumerated() {
            if index % 1024 == 0 { try Task.checkCancellation() }
            guard value.isFinite else { throw NumericsError.invalidArgument("Statistical plot observations must be finite.") }
        }
    }

    private static func midpoint(_ a: Double, _ b: Double) -> Double {
        let sum = a + b
        return sum.isFinite ? sum / 2 : a / 2 + b / 2
    }

    private static func exactMedian(_ sorted: [Double], from start: Int, through end: Int) throws -> Rational {
        let count = end - start, middle = start + count / 2
        let upper = try Rational(exactBinary64: sorted[middle])
        if count % 2 == 1 { return upper }
        return try (Rational(exactBinary64: sorted[middle - 1]) + upper).divided(by: 2)
    }

    private static func median(_ sorted: [Double], from start: Int, through end: Int) -> Double {
        let count = end - start, middle = start + count / 2
        return count % 2 == 1 ? sorted[middle] : midpoint(sorted[middle - 1], sorted[middle])
    }

    private static func bin(lower: Double, upper: Double, center: Double, count: Int, sampleCount: Int, width: Double, scale: HistogramScale, exactWidth: Rational? = nil) throws -> HistogramBin {
        let relative: Double, density: Double
        if let exactWidth {
            let ratio = try Rational(Int64(count)).divided(by: Rational(Int64(sampleCount)))
            relative = try MathValue.exact(ratio).requireReal()
            density = try MathValue.exact(ratio.divided(by: exactWidth)).requireReal()
        } else {
            relative = Double(count) / Double(sampleCount)
            density = relative / width
        }
        guard density.isFinite, count == 0 || density > 0 else {
            throw NumericsError.unsupported("Histogram density is outside binary64 range at this bin width.")
        }
        let height: Double
        switch scale { case .count: height = Double(count); case .relative: height = relative; case .density: height = density }
        return HistogramBin(lower: lower, upper: upper, center: center, count: count, relativeFrequency: relative, density: density, height: height)
    }

    private struct BinGrid {
        let width: Double
        let alignment: StatisticalBinAlignment
        let exact: ExactStatisticalBinGrid

        init(width: Double, alignment: StatisticalBinAlignment) throws {
            guard width.isFinite, width > 0 else { throw NumericsError.invalidArgument("Bin width must be finite and positive.") }
            self.width = width
            self.alignment = alignment
            self.exact = try ExactStatisticalBinGrid(width: Rational(exactBinary64: width), alignment: alignment)
        }

        private func hasExactFactors(_ index: Double) -> Bool {
            // Below 2^52 the neighboring integer and half-integer grid
            // factors are exact. The width bound also ensures products by
            // these factors are integer multiples of the smallest subnormal.
            abs(index) < 0x1p52 && width >= Double.leastNormalMagnitude * 2
        }

        func index(for value: Double) throws -> Int {
            let offset = alignment == .center ? 0.5 : 0.0
            let candidate = floor(value / width + offset)
            if hasExactFactors(candidate) {
                let factor = candidate - offset
                // Fused multiply-add rounds the residual only once. Its sign
                // compares with the original edge, including when the displayed
                // edge rounds onto this sample. Both comparisons must agree.
                if value.addingProduct(-factor, width) >= 0,
                   value.addingProduct(-(factor + 1), width) < 0 {
                    return Int(candidate)
                }
            }
            // Rounded quotient crossed an edge, or the fast comparisons
            // cannot certify the interval. Reuse the typed GMP floor.
            return try exact.index(for: Rational(exactBinary64: value))
        }

        func geometry(at index: Int) throws -> (lower: Double, upper: Double, center: Double) {
            guard hasExactFactors(Double(index)) else { return try exact.geometry(at: index) }
            let factor = Double(index) - (alignment == .center ? 0.5 : 0.0)
            let lower = factor * width
            let upper = (factor + 1) * width
            let center = (factor + 0.5) * width
            guard lower.isFinite, upper.isFinite, center.isFinite, lower < center, center < upper else {
                throw NumericsError.unsupported("Adjacent bin boundaries and their center cannot be represented distinctly at this width and coordinate.")
            }
            return (lower, upper, center)
        }
    }
}
