import AxiomMath
import AxiomNumerics
import AxiomDocument
import XCTest
@testable import AxiomAutomation

final class ExactDiscreteTests: XCTestCase {
    private func engine() -> MathEngine {
        var engine = MathEngine(randomSeed: 13)
        NumericalFunctionBridge.install(into: &engine)
        return engine
    }

    func testDocumentExpressionsAndSerializedLawRetainUnprojectableAtoms() throws {
        let dist = MathBlock(source: "D=discretedist([1,1+1e-70],[1,3])")
        let query = MathBlock(source: "D.pmf(1)")
        let sample = MathBlock(source: "D.random(32)")
        let doc = WorkspaceDocument(blocks:[dist,query,sample])
        let reopened = try DocumentCodec.decode(DocumentCodec.encode(doc))
        let current = WorkspaceEvaluator.evaluate(reopened)
        let old = WorkspaceEvaluator.evaluate(doc)
        XCTAssertEqual(current.results[query.id]?.value, .exact(try Rational(1,4)))
        XCTAssertEqual(current.results[sample.id]?.value,old.results[sample.id]?.value)
        let list = try XCTUnwrap(current.results[sample.id]?.value?.listValue)
        XCTAssertEqual(list.count,32)
        let hi = MathValue.exact(try 1+Rational(decimal:"1e-70"))
        XCTAssertTrue(list.allSatisfy { $0 == .integer(1) || $0 == hi })
        let definition = try XCTUnwrap(current.results[dist.id]?.value?.distributionValue)
        let raw = try JSONValue.from(definition).decode(MathDistribution.self)
        XCTAssertEqual(try engine().distributionOperation(.pmf, distribution: raw, arguments: [.integer(1)]),
                       .exact(try Rational(1,4)))
    }

    func testSamplePrefixMatchesEveryOriginalExactInverseIncludingLeastMassAtoms() throws {
        let e = engine()
        let law = try XCTUnwrap(e.evaluate("discretedist([-1,0,2,5,5],[1/7,1e-90,1/3,2/9,1e-20])").distributionValue)
        let measure = try XCTUnwrap(law.discreteMeasure)
        for seed: UInt64 in [0,42,.max] {
            var stream = SimulationRandom(seed:seed)
            let direct = try (0..<2048).map { _ in try measure.quantile(Rational(exactBinary64:stream.uniform())) }
            let sampled = try measure.sample(count:direct.count,seed:seed) { $0 }
            XCTAssertEqual(sampled,direct)
            XCTAssertEqual(try measure.sample(count:15,seed:seed) { $0 },Array(sampled.prefix(15)))
            XCTAssertEqual(try measure.sample(count:16,seed:seed) { $0 },Array(sampled.prefix(16)))
        }
    }

    func testApproximateInputsDoNotAcquireExactMomentOrProbabilityClaims() throws {
        let e = engine()
        let variable: [String:Double] = ["u":1]
        let result = try e.evaluate("discretedist([0,u],[1,3]).mean",variables:variable)
        XCTAssertEqual(result,.real(0.75))
        XCTAssertEqual(try e.evaluate("discretedist([0,1],[1,3]).cdf(u)",variables:variable),.real(1))
        XCTAssertEqual(try e.evaluate("discretedist([1e16,1e16+2]).var"),.integer(1))
        XCTAssertEqual(try e.evaluate("discretedist([0,1],[1e-300,1e300]).pmf(0)"),
                       .exact(try Rational(1,BigInteger(10).power(600) + .one)))
    }
}
