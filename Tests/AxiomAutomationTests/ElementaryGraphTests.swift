import Foundation
import XCTest
import AxiomMath
@testable import AxiomAutomation

final class ElementaryGraphTests: XCTestCase {
    private func analyze(_ source: String, engine: MathEngine = MathEngine(),
                         interval: ClosedRange<Double> = -3...3) throws -> FunctionFeatureAnalysis {
        try FunctionFeatureAnalyzer.analyze(source, engine: engine, interval: interval)
    }

    func testTangentPolesAreExcludedBeforeDisplayProjection() throws {
        let result = try analyze("tan(x)")
        let behavior = try XCTUnwrap(result.elementary)
        XCTAssertTrue(result.domainConditionsComplete)
        XCTAssertEqual(result.zeros?.exactRoots, ["0"])
        XCTAssertEqual(result.excludedCandidates, [-Double.pi/2,Double.pi/2])
        XCTAssertEqual(behavior.verticalAsymptotes.map(\.leftLimit), [.positiveInfinity,.positiveInfinity])
        XCTAssertEqual(behavior.verticalAsymptotes.map(\.rightLimit), [.negativeInfinity,.negativeInfinity])
        XCTAssertTrue(result.keyPoints.allSatisfy { $0.kind == .verticalIntercept || $0.kind == .zero })
        let x = Double.pi/2
        // The exact positive half-turn lies strictly between the supplied
        // binary64 x and its successor. The projection alone cannot decide.
        XCTAssertEqual(try analyze("tan(x)", interval: -x...x).excludedCandidates, [])
        XCTAssertEqual(try analyze("tan(x)", interval: x...x.nextUp).excludedCandidates, [x])
        XCTAssertEqual(try analyze("tan(x)", interval: x.nextDown...x).excludedCandidates, [])
    }

    func testNegativeSlopesReverseSidesAndInfiniteEndDirections() throws {
        let result = try analyze("ln(3-2*x)")
        let v = try XCTUnwrap(result.elementary?.verticalAsymptotes.first)
        XCTAssertEqual(v.exactX, "3/2")
        XCTAssertEqual(v.leftLimit, .negativeInfinity)
        XCTAssertNil(v.rightLimit)
        XCTAssertEqual(result.zeros?.roots, [1])
        let shift = try analyze("tanh(3-2*x)")
        XCTAssertEqual(shift.elementary?.horizontalAsymptotes.map(\.y), [1, -1])
        let test = try analyze("root(1-3*x,-4)")
        XCTAssertEqual(test.elementary?.verticalAsymptotes.first?.leftLimit, .positiveInfinity)
        XCTAssertNil(test.elementary?.verticalAsymptotes.first?.rightLimit)
        XCTAssertEqual(test.elementary?.horizontalAsymptotes.map(\.direction), [.negativeInfinity])
        XCTAssertTrue(test.keyPoints.allSatisfy { $0.kind == .verticalIntercept })
        let reversed = try analyze("log(3-2*x,1/2)")
        XCTAssertEqual(reversed.elementary?.verticalAsymptotes.first?.leftLimit, .positiveInfinity)
    }

    func testClosedEndpointsDoNotClaimStationarity() throws {
        let result = try analyze("sqrt(3*x-1)")
        let endpoint = try XCTUnwrap(result.keyPoints.first { $0.kind == .localMinimum })
        XCTAssertEqual(endpoint.exactX, "1/3")
        XCTAssertEqual(endpoint.exactY, "0")
        XCTAssertTrue(endpoint.isProven)
        XCTAssertNil(endpoint.contactOrder)
        XCTAssertEqual(result.stationaryCandidates?.status, EquationSolution.Status.none)
        let degrees = try analyze("asin(x)", engine: MathEngine(angleMode: .degrees))
        XCTAssertEqual(degrees.keyPoints.first { $0.kind == .localMinimum }?.exactY, "-90")
        XCTAssertEqual(degrees.keyPoints.first { $0.kind == .localMaximum }?.exactY, "90")
        let encoded = try JSONEncoder().encode(result)
        XCTAssertEqual(try JSONDecoder().decode(FunctionFeatureAnalysis.self, from: encoded), result)
    }

    func testShadowingOriginalDomainAndCaseBudgetRemainEffective() throws {
        var engine = MathEngine()
        try engine.define(name: "tan", parameters: ["x"], expression: "x^2")
        XCTAssertNil(try analyze("tan(x)", engine: engine).elementary)
        XCTAssertEqual(try analyze("builtin(tan,x)", engine: engine).elementary?.verticalAsymptotes.count, 2)
        XCTAssertNil(try engine.elementaryGraph(engine.parse("cos(x*x/x)"), variable: "x", interval: -1...1, maximumPoints: 64))
        XCTAssertNil(try engine.elementaryGraph(engine.parse("sin(x+0*x^0)"), variable: "x", interval: -1...1, maximumPoints: 64))
        XCTAssertNil(try engine.elementaryGraph(engine.parse("log(x,1)"), variable: "x", interval: -1...1, maximumPoints: 64))
        XCTAssertThrowsError(try FunctionFeatureAnalyzer.analyze("sin(100000*x)", engine: MathEngine(), maximumPoints: 10)) {
            XCTAssertEqual(($0 as? MathError)?.code, "resource_limit")
        }
    }

    func testQuarterTurnBoundsRetainHugeIntegerPartsOfArguments() throws {
        let d = MathEngine(angleMode: .degrees)
        let result = try analyze("sin(x+360*10^80)", engine: d, interval: -95...100)
        XCTAssertEqual(result.keyPoints.first { $0.kind == .localMaximum }?.exactX, "90")
        XCTAssertEqual(result.keyPoints.first { $0.kind == .localMinimum }?.exactX, "-90")
        XCTAssertEqual(result.zeros?.exactRoots, ["0"])
        let radian = try analyze("sin(x+10^100)", interval: -3...3)
        XCTAssertTrue(radian.elementary?.points.allSatisfy { (-3...3).contains($0.x) && !$0.exactX.isEmpty } == true)
        // Independent 155-digit arithmetic for k*pi/2 - 10^100.
        XCTAssertEqual(radian.elementary?.points.map(\.x), [
            -1.952364288730677, -0.3815679619357802, 1.1892283648591164, 2.760024691654013
        ])
        XCTAssertNil(try MathEngine().analyzeRationalGraph("x^100"))
        XCTAssertNil(try MathEngine().analyzeRationalGraph("(x/x)^100"))
        XCTAssertTrue(try XCTUnwrap(MathEngine().analyzeRationalGraph("0^(-100)")).domainIsEmpty)
        XCTAssertThrowsError(try MathEngine().analyzeRationalGraph("10^100000"))

    }
}
