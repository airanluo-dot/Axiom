import XCTest
@testable import AxiomNumerics

final class PairedDescriptiveTests: XCTestCase {
    func testStructuredStatisticsDoNotNeedARepresentableSumToComputeCovariance() throws {
        XCTAssertEqual(try Statistics.covariance([1e308,1e308], [2,5]), 0)
        let x = [-1e308, 3, 1e308], y = [1.0, 3, 1]
        XCTAssertEqual(try Statistics.covariance(x,y), 2)
        XCTAssertEqual(try Statistics.covariance(y,x,sample: false), 4.0 / 3)
        XCTAssertEqual(try Statistics.correlation(x,y), Double("1.732050807568877e-308"))
        XCTAssertEqual(try Statistics.covariance([3],[9],sample: false), 0)
        XCTAssertThrowsError(try Statistics.covariance([3],[9]))
        XCTAssertThrowsError(try Statistics.spearmanCorrelation([1,1],[2,4]))
        XCTAssertThrowsError(try Statistics.correlation([1,.nan],[3,1]))
    }
}
