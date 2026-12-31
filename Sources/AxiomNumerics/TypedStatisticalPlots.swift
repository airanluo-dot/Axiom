import Foundation
import AxiomMath

extension StatisticalPlots {
    /// All source types share exact bin classification and final display projection.
    /// Typed inputs additionally retain values beyond binary64 precision.
    public static func histogram(exactData data: [Rational], binWidth: Rational = 1,
                                 alignment: StatisticalBinAlignment = .center, scale: HistogramScale = .count) throws -> HistogramPlot {
        try validateExactData(data)
        let grid = try ExactStatisticalBinGrid(width: binWidth, alignment: alignment)
        let indices = try data.map { try grid.index(for: $0) }
        return try histogram(indices: indices, width: grid.projectedWidth, alignment: alignment, scale: scale,
                             exactWidth: binWidth, geometry: grid.geometry)
    }

    public static func dotplot(exactData data: [Rational], projectedData: [Double]? = nil, binWidth: Rational = 1,
                               alignment: StatisticalBinAlignment = .center, position: DotPlotPosition = .exact) throws -> DotPlot {
        try validateExactData(data)
        let values = try projectedObservations(data, preferred: projectedData)
        let grid = try ExactStatisticalBinGrid(width: binWidth, alignment: alignment)
        let indices = try data.map { try grid.index(for: $0) }
        return try dotplot(data: values, indices: indices, width: grid.projectedWidth, alignment: alignment,
                           position: position, exactData: data, geometry: grid.geometry)
    }

    public static func boxplot(exactData data: [Rational], projectedData: [Double]? = nil,
                               excludeOutliers: Bool = true, verticalOffset: Double = 1, boxHeight: Double = 1) throws -> BoxPlot {
        try validateExactData(data)
        guard verticalOffset.isFinite, boxHeight.isFinite, boxHeight > 0,
              (verticalOffset - boxHeight / 2).isFinite, (verticalOffset + boxHeight / 2).isFinite else {
            throw NumericsError.invalidArgument("Box-plot offset and positive height must produce finite display coordinates.")
        }
        let values = try projectedObservations(data, preferred: projectedData)
        let order = try data.indices.sorted { a, b in
            try Task.checkCancellation()
            return data[a] == data[b] ? a < b : data[a] < data[b]
        }
        let n = data.count, sorted = order.map { values[$0] }
        func source(_ index: Int) -> Rational { data[order[index]] }
        func median(_ start: Int, _ end: Int) throws -> Rational {
            let count = end - start, middle = start + count / 2
            if count % 2 == 1 { return source(middle) }
            return try bounded((source(middle - 1) + source(middle)).divided(by: 2))
        }
        let q1 = try n == 1 ? source(0) : median(0, n / 2)
        let q3 = try n == 1 ? source(0) : median((n + 1) / 2, n)
        let middle = try median(0, n)
        // A lone represented -0 is still the same stored display value.
        func project(_ exact: Rational, range: Range<Int>) throws -> Double {
            let middle = range.lowerBound + range.count / 2
            if range.count % 2 == 1 { return sorted[middle] }
            if sorted[middle - 1] == 0, sorted[middle] == 0 {
                return (sorted[middle - 1] + sorted[middle]) / 2
            }
            return try MathValue.exact(exact).requireReal()
        }
        return try boxplot(sorted: sorted,
            firstQuartile: project(q1, range: n == 1 ? 0..<1 : 0..<(n / 2)),
            median: project(middle, range: 0..<n),
            thirdQuartile: project(q3, range: n == 1 ? 0..<1 : ((n + 1) / 2)..<n),
            q1Source: q1, q3Source: q3, excludeOutliers: excludeOutliers,
            verticalOffset: verticalOffset, boxHeight: boxHeight, exactSource: source)
    }

    private static func validateExactData(_ data: [Rational]) throws {
        guard !data.isEmpty, data.count <= 100_000 else {
            throw NumericsError.invalidArgument("Statistical plot data must contain 1...100000 observations.")
        }
        for value in data {
            try Task.checkCancellation()
            _ = try bounded(value)
            _ = try MathValue.exact(value).requireReal()
        }
    }

    private static func projectedObservations(_ sources: [Rational], preferred: [Double]?) throws -> [Double] {
        let values = try sources.map { try MathValue.exact($0).requireReal() }
        guard let preferred else { return values }
        guard preferred.count == values.count else { throw NumericsError.invalidArgument("Projected observation count differs from the exact source.") }
        for (actual, expected) in zip(preferred, values) {
            guard actual.isFinite, actual == expected else {
                throw NumericsError.invalidArgument("A projected observation differs from its validated exact source.")
            }
        }
        // Only an original zero sign may differ from exact rational projection.
        return preferred
    }

    private static func bounded(_ value: Rational) throws -> Rational {
        try Task.checkCancellation()
        guard value.numerator.decimalDigitCount <= 100_000, value.denominator.decimalDigitCount <= 100_000 else {
            throw MathError.resourceLimit("Exact statistical plot arithmetic exceeds 100000 digits")
        }
        return value
    }
}

struct ExactStatisticalBinGrid {
    let width: Rational
    let projectedWidth: Double
    let alignment: StatisticalBinAlignment

    init(width: Rational, alignment: StatisticalBinAlignment) throws {
        guard width > 0 else { throw NumericsError.invalidArgument("Bin width must be positive.") }
        self.width = width
        self.projectedWidth = try MathValue.exact(width).requireReal()
        self.alignment = alignment
    }

    func index(for value: Rational) throws -> Int {
        try Task.checkCancellation()
        let offset = try alignment == .center ? Rational(1).divided(by: 2) : Rational(0)
        let unit = try value.divided(by: width) + offset
        guard unit.numerator.decimalDigitCount <= 100_000, unit.denominator.decimalDigitCount <= 100_000 else {
            throw MathError.resourceLimit("Exact statistical bin classification exceeds 100000 digits")
        }
        let division = try unit.numerator.quotientAndRemainder(dividingBy: unit.denominator)
        let floor = division.quotient - (unit < 0 && !division.remainder.isZero ? BigInteger.one : BigInteger.zero)
        guard let index = floor.int64Value, (-9_007_199_254_740_990...9_007_199_254_740_990).contains(index) else {
            throw NumericsError.unsupported("The origin-aligned bin index exceeds binary64's exact-integer range; increase binWidth.")
        }
        return Int(index)
    }

    func geometry(at index: Int) throws -> (lower: Double, upper: Double, center: Double) {
        try Task.checkCancellation()
        let origin = Rational(Int64(index)), half = try Rational(1).divided(by: 2)
        let offset: Rational = alignment == .center ? half : 0
        let left = (origin - offset) * width, right = (origin + 1 - offset) * width
        let middle = (origin + half - offset) * width
        let lower = try MathValue.exact(left).requireReal()
        let upper = try MathValue.exact(right).requireReal()
        let center = try MathValue.exact(middle).requireReal()
        guard lower < center, center < upper else {
            throw NumericsError.unsupported("Adjacent bin boundaries and their center cannot be represented distinctly at this width and coordinate.")
        }
        return (lower, upper, center)
    }
}
