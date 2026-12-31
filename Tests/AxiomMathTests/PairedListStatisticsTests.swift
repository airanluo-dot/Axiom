import XCTest
@testable import AxiomMath

final class PairedListStatisticsTests: XCTestCase {
    func testOriginalRationalTiesAndAlmostConstantSamples() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("cov([1e400,2e400],[1e-400,2e-400])"), .exact(try Rational(1, 2)))
        XCTAssertEqual(try engine.evaluate("covp([1e400,2e400],[1e-400,2e-400])"), .exact(try Rational(1, 4)))
        XCTAssertEqual(try engine.evaluate("covp([1e600],[1e600])"), .integer(0))
        XCTAssertEqual(try engine.evaluate("corr([1e180+3,1e180+2,1e180+1],[1,2,3])"), .real(-1))
        XCTAssertThrowsError(try engine.evaluate("corr([1e180+3,1e180+3],[1,2])"))
        let ranks = try ListStatistics.correlation([1,1,2,3], [4,4,3,1], ranks: true)
        XCTAssertEqual(ranks, -1)
        XCTAssertThrowsError(try ListStatistics.correlation([1, 2], [1], ranks: true))
    }

    func testCenteredProductsKeepRepresentableSubnormalCorrelation() throws {
        let engine = MathEngine()
        let xs = "[-1e308,3,1e308]", ys = "[1,3,1]"
        XCTAssertEqual(try engine.evaluate("cov(\(xs),\(ys))"), .integer(2))
        let value = try engine.evaluateReal("corr(\(xs),\(ys))")
        // With centered x = [-M-1,2,M-1] and y = [-2,4,-2]/3,
        // cross = 4, Sxx = 2M²+6, Syy = 8/3. The squared correlation
        // underflows as a Double even though its square root is representable.
        XCTAssertEqual(value.bitPattern, Double("1.732050807568877e-308")!.bitPattern)
        XCTAssertEqual(try engine.evaluateReal("corr(\(ys),\(xs))"), value)
        XCTAssertEqual(try engine.evaluateReal("corr(\(ys),-\(xs))"), -value)
    }

    func testInexactTotalsDoNotForgetSmallTermsOrPresumeExactMeasurements() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("total([1e100,cos(0),-1e100])"), .real(1))
        XCTAssertEqual(try engine.evaluate("sum([1e100,1,-1e100])"), .integer(1))
        XCTAssertEqual(try engine.evaluate("total([a,a,-a])", variables: ["a": 1e308]), .real(1e308))
        XCTAssertEqual(try engine.evaluate("total([1e400,cos(0),-1e400])"), .real(1))
        XCTAssertThrowsError(try engine.evaluate("cov([1],[])"))
        XCTAssertEqual(try engine.evaluate("total([])"), .integer(0))
        XCTAssertEqual(try engine.evaluate("total([complex(1,2),complex(3,4)])").complexValue,
                       ComplexNumber(real: 4, imaginary: 6))
    }

    func testCancellationBeforeRankingIsPreserved() async throws {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try ListStatistics.correlation([1,2,3], [1,3,2], ranks: true)
        }
        do {
            _ = try await task.value
            XCTFail("Cancellation did not reach rank preparation")
        } catch is CancellationError {}
    }
}
