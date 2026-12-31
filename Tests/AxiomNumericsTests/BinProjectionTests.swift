import AxiomMath
import AxiomNumerics
import XCTest

final class BinProjectionTests: XCTestCase {
    func testDirectMembershipMatchesAnExactDyadicFloorAtBothNeighboringDoubles() throws {
        for width in [0.1, 0.2, 0.3, 0.2.nextDown, 1.0, 0x1.8p-1022, 0x1p+1017] {
            let exactWidth = try Rational(exactBinary64: width)
            for alignment in StatisticalBinAlignment.allCases {
                let offset = alignment == .center ? 0.5 : 0.0
                let observations = (-8...8).flatMap { i -> [Double] in
                    let edge = (Double(i) - offset) * width
                    return [edge.nextDown, edge, edge.nextUp]
                }
                let values = try observations.map { try Rational(exactBinary64: $0) }
                let actual = try StatisticalPlots.histogram(observations, binWidth: width, alignment: alignment, scale: .density)
                let exact = try StatisticalPlots.histogram(exactData: values, binWidth: exactWidth, alignment: alignment, scale: .density)
                XCTAssertEqual(actual.bins, exact.bins)
                let dots = try StatisticalPlots.dotplot(observations, binWidth: width, alignment: alignment, position: .binned)
                let exactDots = try StatisticalPlots.dotplot(exactData: values, binWidth: exactWidth, alignment: alignment, position: .binned)
                XCTAssertEqual(dots.points, exactDots.points)
            }
        }
    }

    func testExactOneFifthAndItsBinaryProjectionHaveDifferentEdges() throws {
        let exact = try StatisticalPlots.histogram(exactData: [Rational(2,5), Rational(1,2)], binWidth: Rational(1,5))
        let real = try StatisticalPlots.histogram([0.4,0.5], binWidth: 0.2)
        XCTAssertEqual(exact.bins.map(\.count), [1,1])
        XCTAssertEqual(real.bins.map(\.count), [2])
        XCTAssertEqual(exact.bins[0].upper, real.bins[0].upper)
    }

    func testSparseBinDensityUsesOneProjectionOfTheFraction() throws {
        let observations = [0.0] + Array(repeating: 1.0, count: 35)
        let histogram = try StatisticalPlots.histogram(observations, binWidth: 0.1, alignment: .left, scale: .density)
        XCTAssertEqual(histogram.bins.first?.density, 0.2777777777777778)
        XCTAssertEqual(histogram.bins.first?.height, histogram.bins.first?.density)
        XCTAssertTrue(histogram.bins.dropFirst().dropLast().allSatisfy { $0.density == 0 && $0.height == 0 })
    }
}
