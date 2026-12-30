import XCTest
@testable import AxiomMath

final class StatisticalValueTests: XCTestCase {
    func testDistributionConstructorsValidateAndPreserveDataArguments() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("normaldist()").distributionValue?.parameters, [0, 1])
        XCTAssertEqual(try engine.evaluate("tdist(10,6,2)").distributionValue?.parameters, [10, 6, 2])
        XCTAssertEqual(try engine.evaluate("uniformdist(-1)").distributionValue?.parameters, [-1, 1])
        XCTAssertEqual(try engine.evaluate("binomialdist(10)").distributionValue?.parameters, [10, 0.5])
        let discrete = try XCTUnwrap(engine.evaluate("discretedist([1/4,3/2],[1,3])").distributionValue)
        XCTAssertEqual(discrete.values, [0.25, 1.5])
        XCTAssertEqual(discrete.weights, [1, 3])
        let distributions = try engine.evaluate("normaldist([0,5],[1,2])").requireList()
        XCTAssertEqual(distributions.map { $0.distributionValue?.parameters }, [[0, 1], [5, 2]])
        for source in ["normaldist(0,0)", "tdist(0)", "uniformdist(2)", "betadist(0,2)", "binomialdist(2.5)", "discretedist([1,2],[1])", "discretedist([],[])", "normaldist([1,2],[1])"] {
            XCTAssertThrowsError(try engine.evaluate(source), source)
        }
        XCTAssertThrowsError(try engine.evaluate("normaldist().mean")) // A numerical backend must be installed.
    }

    func testStatisticalModelsRoundTripWithoutLosingOriginalInputs() throws {
        let specification = try MathInferenceSpecification(kind: .zTest, arguments: [.list([.integer(-1), .integer(0), .integer(1)]), .integer(1)], nullValue: 0)
        let error = 1 / sqrt(3.0), width = 1.959963984540054 * error
        let interval = try MathConfidenceInterval(lower: -width, upper: width, confidence: 0.95, method: "Normal interval")
        let test = try MathInferenceTest(specification: specification, statistic: 0, pValue: 1, leftPValue: 0.5, rightPValue: 0.5, standardError: error, estimate: 0, nullValue: 0, confidenceInterval: interval, method: "One-sample z test")
        let values: [MathValue] = [.distribution(try MathDistribution(family: .normal, parameters: [0, 1])), .inferenceTest(test), .confidenceInterval(interval)]
        for value in values { XCTAssertEqual(try JSONDecoder().decode(MathValue.self, from: JSONEncoder().encode(value)), value) }
        let invalid = Data("{\"family\":\"normal\",\"parameters\":[0,-1]}".utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(MathDistribution.self, from: invalid))
        XCTAssertThrowsError(try MathConfidenceInterval(lower: 2, upper: 1, confidence: 0.95, method: "Invalid"))
        XCTAssertThrowsError(try MathInferenceTest(specification: specification, statistic: 0, pValue: 1.2, method: "Invalid"))
        let mismatched = try MathConfidenceInterval(lower: -1, upper: 1, confidence: 0.9, method: "Mismatched level")
        XCTAssertThrowsError(try MathInferenceTest(specification: specification, statistic: 0, pValue: 1, confidenceInterval: mismatched, method: "Invalid"))
    }

    func testMemberSelectorsAreNotFreeVariablesAndSurviveSubstitution() throws {
        let engine = MathEngine(), source = "D.cdf(a,b)+T.conf(q).lower"
        let expression = try engine.parse(source)
        XCTAssertEqual(expression.symbols, Set(["D", "a", "b", "T", "q"]))
        XCTAssertEqual(try engine.parse(expression.description), expression)
        let replaced = engine.substitute(try engine.parse("D.mean+x"), bindings: ["mean": .number(99), "x": .number(2)])
        XCTAssertEqual(replaced, .binary("+", .call("member", [.symbol("D"), .symbol("mean")]), .number(2)))
        XCTAssertEqual(try engine.parse("normaldist().pdf(.25)").symbols, [])
        for source in ["D.", "D..mean", "D.cdf(1,"] {
            XCTAssertThrowsError(try engine.parse(source)) { XCTAssertNotNil(($0 as? MathError)?.sourceSpan) }
        }
        XCTAssertThrowsError(try engine.evaluate("2.mean"))
    }

    func testDistributionRandomBackendReceivesExactSeedAndValidatesShape() throws {
        var engine = MathEngine(randomSeed: UInt64.max)
        // This protocol probe returns the resolved seed as each sample; actual
        // distribution algorithms are verified by the Automation bridge tests.
        engine.registerDistributionBackend { operation, _, arguments in
            guard operation == .random, arguments.count == 2,
                  case .exact(let seed) = arguments[1], seed.isInteger,
                  UInt64(seed.numerator.description) != nil else { throw MathError.domain("Invalid backend contract") }
            let count = try BuiltinFunctions.integer(arguments[0])
            return .list(Array(repeating: arguments[1], count: count))
        }
        let values = try engine.evaluate("normaldist().random(2)").requireList()
        XCTAssertEqual(values.count, 2)
        XCTAssertEqual(values[0], values[1])
        XCTAssertTrue(values[0].isExact)
        XCTAssertNil(try engine.evaluate("normaldist().random()").listValue)
        XCTAssertEqual(try engine.evaluate("normaldist().random(0)"), .list([]))
        let distribution = try MathDistribution(family: .normal, parameters: [0, 1])
        XCTAssertThrowsError(try engine.distributionOperation(.random, distribution: distribution, arguments: [.integer(1), .real(1)]))
        engine.registerDistributionBackend { _, _, _ in .list([.integer(1)]) }
        XCTAssertThrowsError(try engine.evaluate("normaldist().random(2)"))
    }

    func testRandomSamplingIsReproducibleBoundedAndPreservesExactChoices() throws {
        var engine = MathEngine(randomSeed: 731)
        let first = try engine.evaluate("random(16,a)", bindings: ["a": .integer(2)])
        XCTAssertEqual(try engine.evaluate("random(16,a)", bindings: ["a": .integer(2)]), first)
        XCTAssertNotEqual(try engine.evaluate("random(16,a)", bindings: ["a": .integer(3)]), first)
        for value in try first.requireList() { XCTAssertTrue((0..<1).contains(try value.requireReal())) }
        engine.randomSeed = 732
        XCTAssertNotEqual(try engine.evaluate("random(16,a)", bindings: ["a": .integer(2)]), first)
        XCTAssertEqual(try engine.evaluate("[1/3].random()"), .exact(try Rational(1, 3)))
        XCTAssertEqual(try engine.evaluate("[].random(0)"), .list([]))
        XCTAssertEqual(try engine.evaluate("shuffle([])"), .list([]))
        let shuffled = try engine.evaluate("shuffle([1,2,3,4,5],17)").requireList().map { try $0.requireReal() }
        XCTAssertEqual(shuffled.sorted(), [1, 2, 3, 4, 5])
        let batches = try engine.evaluate("random([2,3],7)").requireList()
        XCTAssertEqual(try batches.map { try $0.requireList().count }, [2, 3])
        for source in ["random(-1)", "random(.5)", "[].random()", "random(2,true)", "random([60000,60000])"] {
            XCTAssertThrowsError(try engine.evaluate(source), source)
        }
    }

    func testFunctionRandomSeedsUseTheirOwnArgumentsAndRestoreCallerState() throws {
        var engine = MathEngine(randomSeed: 947)
        try engine.defineAll([
            .init(name: "f", parameters: ["x"], expression: "random(8)"),
            .init(name: "g", parameters: ["x"], expression: "f(1)")
        ])
        let values = try engine.evaluate("[f(1),f(1),f(2),g(99),random(8),random(8)]").requireList()
        XCTAssertEqual(values[0], values[1])
        XCTAssertNotEqual(values[0], values[2])
        XCTAssertEqual(values[0], values[3])
        XCTAssertNotEqual(values[4], values[5])
        XCTAssertEqual(try engine.evaluate("f(1)"), values[0])
        XCTAssertEqual(try engine.evaluate("f(a)", bindings: ["a": .real(1)]), values[0])
    }

    func testGeometryArgumentsRetainReproducibleFunctionSampling() throws {
        var engine = MathEngine(randomSeed: 947)
        try engine.defineAll([.init(name: "f", parameters: ["g"], expression: "random(8)")])
        let line = MathValue.geometry(try MathGeometryObject(kind: .line,
            parameters: [.integer(1), .integer(-1), .integer(0)]))
        let movedLine = MathValue.geometry(try MathGeometryObject(kind: .line,
            parameters: [.integer(1), .integer(-1), .integer(2)]))
        let restored = try JSONDecoder().decode(MathValue.self, from: JSONEncoder().encode(line))
        let samples = try engine.evaluate("f(g)", bindings: ["g": line])
        XCTAssertEqual(try engine.evaluate("f(g)", bindings: ["g": restored]), samples)
        XCTAssertNotEqual(try engine.evaluate("f(g)", bindings: ["g": movedLine]), samples)
        XCTAssertEqual(try engine.evaluate("[g].random()", bindings: ["g": line]), line)
        XCTAssertEqual(try engine.evaluate("shuffle([g])", bindings: ["g": line]), .list([line]))
    }
}
