import XCTest
import AxiomMath
@testable import AxiomAutomation

final class RationalProjectionOperationTests: XCTestCase {
    func testMachineSolveAndFeatureCoordinatesRetainExactSources() throws {
        let source = "0.9999999999999999"
        let result = try AutomationService().execute(.init(operation: "solve", arguments: [
            "expression": .string("x=\(source)"), "lower": .number(0), "upper": .number(2)]))
        let solution = try result.decode(EquationSolution.self)
        XCTAssertEqual(solution.roots, [Double(1).nextDown])
        XCTAssertEqual(solution.exactRoots, ["9999999999999999/10000000000000000"])
        XCTAssertTrue(solution.isComplete)
        let analysis = try FunctionFeatureAnalyzer.analyze("x-\(source)", engine: MathEngine(), interval: 0...2)
        let point = try XCTUnwrap(analysis.keyPoints.first { $0.kind == .zero })
        XCTAssertEqual(point.x, Double(1).nextDown)
        XCTAssertEqual(point.exactX, solution.exactRoots.first)
        XCTAssertEqual(point.y, 0)
        XCTAssertTrue(point.isProven)
        XCTAssertTrue(point.locationIsApproximate)
    }

    func testDistributionParametersAndBernoulliMassRetainInteriorProbability() throws {
        let service = AutomationService()
        func evaluate(_ source: String) throws -> MathValue {
            let result = try service.execute(.init(operation: "evaluate", arguments: ["expression": .string(source)]))
            return try result["value"].decode(MathValue.self)
        }
        XCTAssertEqual(try evaluate("binomialdist(1,0.9999999999999999).pmf(0)"), .real(1 - Double(1).nextDown))
        XCTAssertEqual(try evaluate("binomialdist(0,0.25).pmf(0)"), .real(1))
        XCTAssertEqual(try evaluate("binomialdist(1,0.25).pmf(1)"), .real(0.25))
        XCTAssertEqual(try evaluate("binomialdist(1,0.25).pmf(0)"), .real(0.75))
        XCTAssertEqual(try evaluate("uniformdist(0.9999999999999999,1).cdf(0.9999999999999999)"), .real(0))
        XCTAssertEqual(try evaluate("geodist(0).pmf(0)"), .real(0))
        for (source, code) in [("binomialdist(1,1+1e-30)","domain_error"),
                               ("binomialdist(1,1-1e-30)","resource_limit"),
                               ("uniformdist(1-1e-30,1)","resource_limit")] {
            XCTAssertThrowsError(try evaluate(source)) { error in
                XCTAssertEqual((error as? MathError)?.code, code)
            }
        }
    }
}
