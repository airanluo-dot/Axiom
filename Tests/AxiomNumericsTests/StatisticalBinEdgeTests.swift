import XCTest
import AxiomNumerics

final class StatisticalBinEdgeTests: XCTestCase {
    func testCenteredUpperEdgeUsesOriginalWidthBeforeProjection() throws {
        // binary64 0.2 = 3602879701896397/2^54, so its 5/2 multiple
        // is 0.5+2^-55. The represented observation 0.5 is strictly below.
        let result = try StatisticalPlots.histogram([0.4,0.5], binWidth: 0.2)
        XCTAssertEqual(result.bins.map(\.count), [2])
        XCTAssertEqual(result.bins.map(\.center), [0.4])
        XCTAssertEqual(result.bins.map(\.upper), [0.5])
    }

    func testDotStacksUseTheSameUnroundedMembership() throws {
        let result = try StatisticalPlots.dotplot([0.4,0.5], binWidth: 0.2)
        XCTAssertEqual(result.points.map(\.binIndex), [2,2])
        XCTAssertEqual(result.points.map(\.stack), [1,2])
        XCTAssertEqual(result.points.map(\.sourceIndex), [0,1])
        XCTAssertEqual(result.points.map(\.x), [0.4,0.5])
    }

    func testLeftAlignedUpperEdgeDoesNotAbsorbTheLowerObservation() throws {
        let result = try StatisticalPlots.histogram([0.4,0.5], binWidth: 0.1, alignment: .left)
        XCTAssertEqual(result.bins.map(\.count), [2])
        XCTAssertEqual(result.bins.map(\.lower), [0.4])
        XCTAssertEqual(result.bins.map(\.upper), [0.5])
    }

    func testNegativeAndAdjacentRepresentableControlsKeepTheirSide() throws {
        let negative = try StatisticalPlots.histogram([-0.5,-0.4], binWidth: 0.2)
        XCTAssertEqual(negative.bins.map(\.count), [2])
        XCTAssertEqual(negative.bins.map(\.center), [-0.4])
        let adjacent = try StatisticalPlots.dotplot([0.4,Double(0.5).nextUp], binWidth: 0.2, position: .binned)
        XCTAssertEqual(adjacent.points.map(\.binIndex), [2,3])
        XCTAssertEqual(adjacent.points.map(\.stack), [1,1])
    }
}
