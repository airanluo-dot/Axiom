import XCTest
@testable import AxiomMath

final class FiniteMeasureTests: XCTestCase {
    func testLosslessSourceRoundTripsWithAnUnavailableDoubleView() throws {
        let x = try Rational(decimal: "1e-70")
        let law = try MathDistribution(discreteValues: [.integer(1), .exact(1+x)], weights: [.integer(1), .integer(3)])
        XCTAssertTrue(law.values.isEmpty && law.weights.isEmpty)
        let bytes = try JSONEncoder().encode(law)
        let decoded = try JSONDecoder().decode(MathDistribution.self, from: bytes)
        XCTAssertEqual(decoded, law)
        let measure = try XCTUnwrap(decoded.discreteMeasure)
        XCTAssertEqual(try measure.probability(through: 1), try Rational(1,4))
        XCTAssertEqual(try measure.quantile(try Rational(1,4)+x), .exact(1+x))
        XCTAssertEqual(try measure.probability(from: 1, excludingLower: true), try Rational(3,4))
        XCTAssertEqual(try MathEngine().evaluate(decoded.description), .distribution(law))
    }

    func testCodableValidatesTypedSourceAndItsOriginalFloatingProjections() throws {
        let law = try MathDistribution(discreteValues: [.real(-0.0), .exact(try Rational(1,3))])
        let bytes = try JSONEncoder().encode(law)
        let decoded = try JSONDecoder().decode(MathDistribution.self, from: bytes)
        let restored = try XCTUnwrap(decoded.discreteMeasure)
        XCTAssertEqual(try restored.quantile(0).requireReal().sign, .minus)
        XCTAssertEqual(try restored.quantile(1), .exact(try Rational(1,3)))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String:Any])
        object["weights"] = [2,1]
        XCTAssertThrowsError(try JSONDecoder().decode(MathDistribution.self, from: JSONSerialization.data(withJSONObject: object)))
        // JSONSerialization's NSNumber conversion can erase the sign of
        // -0 in both fields. Encode only a mismatched legacy projection and
        // retain the exact original source in the typed envelope.
        struct Mismatch: Encodable {
            let family = "discrete"
            let values = [0.0, 1.0/3.0]
            let weights = [1,1]
            let discreteSource: DiscreteSource
        }
        let mismatch = Mismatch(discreteSource: try XCTUnwrap(law.discreteSource))
        let changed = try JSONEncoder().encode(mismatch)
        XCTAssertNotEqual(mismatch.values[0].bitPattern, decoded.values[0].bitPattern)
        XCTAssertThrowsError(try JSONDecoder().decode(MathDistribution.self, from: changed))
        let legacy = Data(#"{"family":"discrete","values":[0,1],"weights":[1,2]}"#.utf8)
        let original = try JSONDecoder().decode(MathDistribution.self, from: legacy)
        XCTAssertNil(original.discreteSource)
        XCTAssertEqual(try original.discreteMeasure?.probability(through: 0), try Rational(1,3))
    }

    func testSimulationKeysRetainExistingLosslessStreamsAndDistinguishCollisions() throws {
        let old = try MathDistribution(family:.discrete,values:[1,2],weights:[3,4])
        let new = try MathDistribution(discreteValues:[.integer(1),.integer(2)], weights:[.integer(3),.integer(4)])
        XCTAssertEqual(try SimulationSeed.key(.distribution(old)),try SimulationSeed.key(.distribution(new)))
        let epsilon = try Rational(decimal:"1e-100")
        let changed = try MathDistribution(discreteValues:[.exact(1+epsilon),.integer(2)], weights:[.integer(3),.integer(4)])
        XCTAssertNotEqual(try SimulationSeed.key(.distribution(old)),try SimulationSeed.key(.distribution(changed)))
    }

    func testExactlyNormalizedSubsetsAndStableTies() throws {
        let tiny = try Rational(decimal: "1e-400")
        let measure = try XCTUnwrap(MathDistribution(discreteValues: [.integer(9),.integer(1),.integer(1),.integer(-5),.integer(12)],
            weights: [.exact(tiny),.integer(1),.integer(1),.integer(0),.integer(0)]).discreteMeasure)
        XCTAssertEqual(try measure.probability(from: 1, through: 1), try Rational(2).divided(by: 2+tiny))
        XCTAssertEqual(try measure.probability(from: 1, excludingLower: true), try tiny.divided(by: 2+tiny))
        XCTAssertEqual(try measure.quantile(0), .integer(1))
        XCTAssertEqual(try measure.quantile(1), .integer(9))
        XCTAssertThrowsError(try measure.probability(from: 1+tiny, through: 1))
        XCTAssertThrowsError(try measure.quantile(1+tiny))
        XCTAssertThrowsError(try MathDistribution(discreteValues: [.integer(1)], weights:[.exact(-tiny)]))
    }

    func testCancelledMeasureConstructionDoesNotProducePartialData() async throws {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try MathDistribution(discreteValues: [.integer(0), .integer(1)])
        }
        do { try await task.value; XCTFail("Expected cancellation") }
        catch is CancellationError {}
    }
}
