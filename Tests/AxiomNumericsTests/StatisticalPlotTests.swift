import XCTest
@testable import AxiomNumerics

final class StatisticalPlotTests: XCTestCase {
    func testMooreMcCabeQuartilesForOddEvenAndSmallSamples() throws {
        let odd = try StatisticalPlots.boxplot([5, 1, 4, 2, 3])
        XCTAssertEqual(odd.firstQuartile, 1.5)
        XCTAssertEqual(odd.median, 3)
        XCTAssertEqual(odd.thirdQuartile, 4.5)
        XCTAssertEqual(odd.lowerWhisker, 1)
        XCTAssertEqual(odd.upperWhisker, 5)
        XCTAssertTrue(odd.quartileMethod.contains("Moore–McCabe"))
        // The separately documented interpolated quantile remains type 7.
        XCTAssertEqual(try Statistics.quantile([1, 2, 3, 4, 5], probability: 0.25), 2)
        let even = try StatisticalPlots.boxplot([1, 2, 3, 4, 5, 6])
        XCTAssertEqual(even.firstQuartile, 2)
        XCTAssertEqual(even.median, 3.5)
        XCTAssertEqual(even.thirdQuartile, 5)
        let singleton = try StatisticalPlots.boxplot([7])
        XCTAssertEqual([singleton.minimum, singleton.firstQuartile, singleton.median, singleton.thirdQuartile, singleton.maximum], [7, 7, 7, 7, 7])
        let pair = try StatisticalPlots.boxplot([2, 4])
        XCTAssertEqual([pair.firstQuartile, pair.median, pair.thirdQuartile], [2, 3, 4])
        let triple = try StatisticalPlots.boxplot([1, 100, 1000])
        XCTAssertEqual([triple.firstQuartile, triple.median, triple.thirdQuartile], [1, 100, 1000])
    }

    func testBoxplotOutliersUseOriginalQuartilesAndInclusiveFences() throws {
        let sparse = try StatisticalPlots.boxplot([1, 2, 3, 4, 100])
        XCTAssertEqual(sparse.thirdQuartile, 52)
        XCTAssertTrue(sparse.outliers.isEmpty)
        let data: [Double] = [1, 2, 3, 4, 5, 6, 100]
        let excluded = try StatisticalPlots.boxplot(data, verticalOffset: 3, boxHeight: 1.5)
        XCTAssertEqual(excluded.firstQuartile, 2)
        XCTAssertEqual(excluded.thirdQuartile, 6)
        XCTAssertEqual(excluded.upperWhisker, 6)
        XCTAssertEqual(excluded.outliers, [100])
        XCTAssertEqual(excluded.verticalOffset, 3)
        XCTAssertEqual(excluded.boxHeight, 1.5)
        let included = try StatisticalPlots.boxplot(data, excludeOutliers: false)
        XCTAssertEqual(included.thirdQuartile, 6)
        XCTAssertEqual(included.upperWhisker, 100)
        XCTAssertTrue(included.outliers.isEmpty)
        XCTAssertEqual(included.identifiedOutlierCount, 1)
        let atFences = try StatisticalPlots.boxplot([-4.5, 0, 0, 1, 1.5, 2, 3, 3, 7.5])
        XCTAssertEqual(atFences.firstQuartile, 0)
        XCTAssertEqual(atFences.thirdQuartile, 3)
        XCTAssertTrue(atFences.outliers.isEmpty)
    }

    func testHistogramOriginAlignmentAndWidthDefault() throws {
        let single = try StatisticalPlots.histogram([0])
        XCTAssertEqual(single.binWidth, 1)
        XCTAssertEqual(single.alignment, .center)
        XCTAssertEqual(single.scale, .count)
        XCTAssertEqual(single.bins.first?.lower, -0.5)
        XCTAssertEqual(single.bins.first?.upper, 0.5)
        let data: [Double] = [-1, 0, 1, 2, 3]
        let centered = try StatisticalPlots.histogram(data, binWidth: 2)
        XCTAssertEqual(centered.bins.map(\.lower), [-1, 1, 3])
        XCTAssertEqual(centered.bins.map(\.upper), [1, 3, 5])
        XCTAssertEqual(centered.bins.map(\.center), [0, 2, 4])
        XCTAssertEqual(centered.bins.map(\.count), [2, 2, 1])
        let left = try StatisticalPlots.histogram(data, binWidth: 2, alignment: .left)
        XCTAssertEqual(left.bins.map(\.lower), [-2, 0, 2])
        XCTAssertEqual(left.bins.map(\.upper), [0, 2, 4])
        XCTAssertEqual(left.bins.map(\.center), [-1, 1, 3])
        XCTAssertEqual(left.bins.map(\.count), [1, 2, 2])
    }

    func testHistogramEdgeTiesAndAdjacentFloatingValuesAreDistinct() throws {
        let edge = 0.5
        let centered = try StatisticalPlots.histogram([edge.nextDown, edge, edge.nextUp])
        XCTAssertEqual(centered.bins.map(\.count), [1, 2])
        XCTAssertEqual(centered.bins.map(\.lower), [-0.5, 0.5])
        let negative = try StatisticalPlots.histogram([-Double.leastNonzeroMagnitude, -0.0, 0], alignment: .left)
        XCTAssertEqual(negative.bins.map(\.lower), [-1, 0])
        XCTAssertEqual(negative.bins.map(\.count), [1, 2])
        let rightmost = try StatisticalPlots.histogram([0, 1], alignment: .left)
        XCTAssertEqual(rightmost.bins.map(\.count), [1, 1])
        XCTAssertEqual(rightmost.bins.last?.upper, 2)
    }

    func testHistogramCountRelativeAndDensityConserveObservationsAndMass() throws {
        let data: [Double] = [-1, 0, 1, 2, 3]
        let count = try StatisticalPlots.histogram(data, binWidth: 2, scale: .count)
        XCTAssertEqual(count.bins.map(\.height), [2, 2, 1])
        XCTAssertEqual(count.bins.reduce(0) { $0 + $1.count }, data.count)
        let relative = try StatisticalPlots.histogram(data, binWidth: 2, scale: .relative)
        XCTAssertEqual(relative.bins.map(\.height), [0.4, 0.4, 0.2])
        XCTAssertEqual(relative.bins.reduce(0) { $0 + $1.height }, 1, accuracy: 1e-15)
        let density = try StatisticalPlots.histogram(data, binWidth: 2, scale: .density)
        XCTAssertEqual(density.bins.map(\.height), [0.2, 0.2, 0.1])
        let area = density.bins.reduce(0.0) { $0 + $1.height * ($1.upper - $1.lower) }
        XCTAssertEqual(area, 1, accuracy: 1e-15)
        let gaps = try StatisticalPlots.histogram([0, 3], alignment: .left)
        XCTAssertEqual(gaps.bins.map(\.count), [1, 0, 0, 1])
    }

    func testDotplotKeepsSourceValuesWhileBinningCoordinatesAndStacks() throws {
        let data: [Double] = [0.2, 0.1, 0.2, 0.9]
        let exact = try StatisticalPlots.dotplot(data)
        let binned = try StatisticalPlots.dotplot(data, position: .binned)
        XCTAssertEqual(exact.points.map(\.sourceIndex), [1, 0, 2, 3])
        XCTAssertEqual(exact.points.map(\.x), [0.1, 0.2, 0.2, 0.9])
        XCTAssertEqual(binned.points.map(\.x), [0, 0, 0, 1])
        XCTAssertEqual(exact.points.map(\.stack), [1, 2, 3, 1])
        XCTAssertEqual(binned.points.map(\.stack), [1, 2, 3, 1])
        XCTAssertEqual(exact.points.map(\.binIndex), [0, 0, 0, 1])
        XCTAssertEqual(binned.points.count, data.count)
        for point in binned.points { XCTAssertEqual(point.value, data[point.sourceIndex]) }
        let left = try StatisticalPlots.dotplot([0.5], alignment: .left, position: .binned)
        XCTAssertEqual(left.points.first?.x, 0.5)
        let sparse = try StatisticalPlots.dotplot([0, 10_000_000], position: .binned)
        XCTAssertEqual(sparse.points.count, 2)
    }

    func testPlotsDoNotRequireFiniteUnusedVarianceOrSum() throws {
        let histogram = try StatisticalPlots.histogram([1e308, 1e308], binWidth: 1e307)
        XCTAssertEqual(histogram.bins.count, 1)
        XCTAssertEqual(histogram.bins[0].count, 2)
        XCTAssertEqual(histogram.bins[0].density, 1e-307, accuracy: 1e-320)
        let box = try StatisticalPlots.boxplot([-1e308, 0, 1e308])
        XCTAssertEqual(box.firstQuartile, -1e308)
        XCTAssertEqual(box.thirdQuartile, 1e308)
        XCTAssertEqual(box.median, 0)
        XCTAssertTrue(box.outliers.isEmpty)
        let positive = try StatisticalPlots.boxplot([1e308, 1.5e308])
        XCTAssertEqual(positive.median, 1.25e308, accuracy: 1e293)
    }

    func testInvalidAndUnrepresentableGridFailsWithoutIntegerTraps() throws {
        for width in [0.0, -1.0, Double.nan, Double.infinity] {
            XCTAssertThrowsError(try StatisticalPlots.histogram([1], binWidth: width))
            XCTAssertThrowsError(try StatisticalPlots.dotplot([1], binWidth: width))
        }
        XCTAssertThrowsError(try StatisticalPlots.histogram([1e308], binWidth: 1e-308))
        XCTAssertThrowsError(try StatisticalPlots.histogram([0, 100_001], alignment: .left))
        XCTAssertThrowsError(try StatisticalPlots.dotplot([0], binWidth: Double.leastNonzeroMagnitude))
        XCTAssertThrowsError(try StatisticalPlots.boxplot([]))
        XCTAssertThrowsError(try StatisticalPlots.boxplot([.infinity]))
        XCTAssertThrowsError(try StatisticalPlots.boxplot([1], boxHeight: 0))
        XCTAssertThrowsError(try StatisticalPlots.boxplot([1], verticalOffset: .infinity))
    }
}
