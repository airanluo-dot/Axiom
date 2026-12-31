import XCTest
@testable import AxiomMath

final class DiscreteDistributionModelTests: XCTestCase {
    func testFiniteOriginalWeightsSurviveConstructionAndRoundTrip() throws {
        let value = try MathDistribution(family: .discrete, values: [0, 1],
                                         weights: [1e308, 1e308])
        XCTAssertEqual(value.values, [0, 1])
        XCTAssertEqual(value.weights, [1e308, 1e308])
        let restored = try JSONDecoder().decode(MathDistribution.self, from: JSONEncoder().encode(value))
        XCTAssertEqual(restored, value)
    }

    func testExpressionConstructorKeepsDataListsAndOptionalEqualWeights() throws {
        let engine = MathEngine()
        let large = try XCTUnwrap(engine.evaluate("discretedist([0,1],[1e308,1e308])").distributionValue)
        XCTAssertEqual(large.weights, [1e308, 1e308])
        let equal = try XCTUnwrap(engine.evaluate("discretedist([2,2,5])").distributionValue)
        XCTAssertEqual(equal.values, [2, 2, 5])
        XCTAssertEqual(equal.weights, [1, 1, 1])
    }

    func testInvalidWeightedDataRemainRejected() throws {
        for source in [
            "discretedist([],[])",
            "discretedist([0,1],[1])",
            "discretedist([0,1],[0,0])",
            "discretedist([0,1],[-1,2])"
        ] {
            XCTAssertThrowsError(try MathEngine().evaluate(source), source)
        }
    }
}
