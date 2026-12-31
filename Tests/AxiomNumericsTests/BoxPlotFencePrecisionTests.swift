import XCTest
@testable import AxiomNumerics

final class BoxPlotFencePrecisionTests: XCTestCase {
    func testOrdinaryFencesDoNotRoundOntoAnOutsideObservation() throws {
        let q = Double(1).nextUp, outside = Double(2.5).nextUp.nextUp
        for sign in [1.0, -1.0] {
            let plot = try StatisticalPlots.boxplot([0,0,0,0,q,q,outside].map { sign * $0 })
            XCTAssertEqual(plot.identifiedOutlierCount, 1)
            XCTAssertEqual(plot.outliers, [sign * outside])
            if sign > 0 { XCTAssertEqual(plot.upperWhisker, q) }
            else { XCTAssertEqual(plot.lowerWhisker, -q) }
        }
    }

    func testClassificationUsesUnroundedQuartilesOfEvenHalves() throws {
        let a = Double(1).nextUp, b = a.nextUp, outside = b.nextUp.nextUp
        let data = [1,1,1,1,a,a,b,outside]
        let plot = try StatisticalPlots.boxplot(data)
        // Q3 is exactly 1 + 3*2^-53. The displayed binary64 rounds to b,
        // but the fence is 1 + 15*2^-54, strictly below outside.
        XCTAssertEqual(plot.thirdQuartile, b)
        XCTAssertEqual(plot.outliers, [outside])
        XCTAssertEqual(plot.upperWhisker, b)
        let mirrored = try StatisticalPlots.boxplot(data.map { -$0 })
        XCTAssertEqual(mirrored.firstQuartile, -b)
        XCTAssertEqual(mirrored.outliers, [-outside])
        XCTAssertEqual(mirrored.lowerWhisker, -b)
    }

    func testSubnormalFencesAndHalfQuartilesRemainExactUntilComparison() throws {
        let t = Double.leastNonzeroMagnitude
        let odd = try StatisticalPlots.boxplot([0,0,0,0,t,t,3*t])
        XCTAssertEqual(odd.outliers, [3*t])
        XCTAssertEqual(odd.upperWhisker, t)
        let even = try StatisticalPlots.boxplot([0,0,0,0,0,t,2*t,4*t])
        XCTAssertEqual(even.thirdQuartile, 2*t)
        XCTAssertEqual(even.outliers, [4*t])
        XCTAssertEqual(even.upperWhisker, 2*t)
    }

    func testExactFenceAndImmediateNeighborsUseStrictComparisons() throws {
        for endpoint in [Double(2.5).nextDown, 2.5, Double(2.5).nextUp] {
            let plot = try StatisticalPlots.boxplot([0,0,0,0,1,1,endpoint])
            let outside = endpoint > 2.5
            XCTAssertEqual(plot.outliers, outside ? [endpoint] : [])
            XCTAssertEqual(plot.identifiedOutlierCount, outside ? 1 : 0)
            XCTAssertEqual(plot.upperWhisker, outside ? 1 : endpoint)
        }
    }

    func testIncludingOutliersChangesDrawingButNotClassification() throws {
        let q = Double(1).nextUp, outside = Double(2.5).nextUp.nextUp
        let plot = try StatisticalPlots.boxplot([0,0,0,0,q,q,outside], excludeOutliers: false)
        XCTAssertEqual(plot.identifiedOutlierCount, 1)
        XCTAssertTrue(plot.outliers.isEmpty)
        XCTAssertEqual(plot.upperWhisker, outside)
        XCTAssertEqual(plot.thirdQuartile, q)
    }

    func testRepeatedFencesAndBothStrictTailsOnLargeUnsortedSample() throws {
        let low = Double(-1.5), high = Double(2.5)
        let lower = low.nextDown, upper = high.nextUp
        // 100,000 values with Q1 = 0 and Q3 = 1. Each exact fence has
        // repeated inliers and repeated outliers one representable step away.
        let group: [Double] = [upper, 0, 1, low, high, lower] + Array(repeating: [1.0, 0.0], count: 7).flatMap { $0 }
        let input = Array(repeating: group, count: 5_000).flatMap { $0 }
        for exclude in [true, false] {
            let result = try StatisticalPlots.boxplot(input, excludeOutliers: exclude)
            XCTAssertEqual(result.sampleCount, 100_000)
            XCTAssertEqual(result.identifiedOutlierCount, 10_000)
            XCTAssertEqual(result.lowerWhisker.bitPattern, (exclude ? low : lower).bitPattern)
            XCTAssertEqual(result.upperWhisker.bitPattern, (exclude ? high : upper).bitPattern)
            XCTAssertEqual(result.outliers.count, exclude ? 10_000 : 0)
            if exclude {
                XCTAssertEqual(result.outliers, Array(repeating: lower, count: 5_000) + Array(repeating: upper, count: 5_000))
            }
        }
    }

    func testCollapsedFencesKeepEverySignedZeroAndDoNotAbsorbSubnormals() throws {
        let tiny = Double.leastNonzeroMagnitude
        let plot = try StatisticalPlots.boxplot([-tiny, -0.0, -0.0, 0, 0, 0, tiny])
        XCTAssertEqual(plot.lowerWhisker.sign, .minus)
        XCTAssertEqual(plot.upperWhisker.sign, .plus)
        XCTAssertEqual(plot.outliers, [-tiny, tiny])
    }

    func testZeroDisplayRetainsItsOriginalSign() throws {
        let plot = try StatisticalPlots.boxplot([-0.0])
        for value in [plot.minimum, plot.maximum, plot.firstQuartile, plot.median,
                      plot.thirdQuartile, plot.lowerWhisker, plot.upperWhisker] {
            XCTAssertEqual(value, 0)
            XCTAssertEqual(value.sign, .minus)
        }
        XCTAssertTrue(plot.outliers.isEmpty)
    }
}
