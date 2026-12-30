import XCTest
import AxiomMath
import AxiomNumerics
@testable import AxiomAutomation

final class RegressionSlopeTests: XCTestCase {
    func testFormulaAndAPIReturnTheSameDataDerivedTest() throws {
        let service = AutomationService()
        let x = [1.0, 2, 3, 4, 5, 7, 9], y = [2.1, 4.2, 5.8, 8.3, 9.7, 14.4, 17.9]
        let response = try service.execute(.init(operation: "statistics", arguments: [
            "op": .string("regressionT"), "x": .from(x), "y": .from(y), "null": .number(2)]))
        let direct = try response.decode(HypothesisTestResult.self)
        let source = "slopetest([1,2,3,4,5,7,9],[2.1,4.2,5.8,8.3,9.7,14.4,17.9]).null(2)"
        let typed = try service.execute(.init(operation: "evaluate", arguments: ["expression": .string(source)]))
        let value = try XCTUnwrap(typed.objectValue?["value"]).decode(MathValue.self)
        let formula = try XCTUnwrap(value.inferenceTestValue)
        XCTAssertEqual(formula.statistic, direct.statistic)
        XCTAssertEqual(formula.pValue, direct.pValue)
        XCTAssertEqual(formula.degreesOfFreedom, 5)
        let bounds = try service.execute(.init(operation: "evaluate", arguments: ["expression": .string(source + ".conf(0.9).lower"), "digits": .number(50)]))
        XCTAssertNotNil(bounds.objectValue?["value"])
        let data = try JSONEncoder().encode(formula)
        let decoded = try JSONDecoder().decode(MathInferenceTest.self, from: data)
        XCTAssertEqual(decoded, formula)
    }

    func testRegressionSummaryProvidesRealUncertaintyAndRejectsIndependentSampleSummaries() throws {
        let service = AutomationService()
        let x: JSONValue = .array([.number(1), .number(2), .number(3), .number(4)])
        let y: JSONValue = .array([.number(2), .number(4), .number(7), .number(8)])
        let result = try service.execute(.init(operation: "regression", arguments: ["op": .string("linearInference"), "x": x, "y": y])).decode(LinearRegressionAnalysis.self)
        XCTAssertEqual(result.degreesOfFreedom, 2)
        XCTAssertGreaterThan(try XCTUnwrap(result.slopeStandardError), 0)
        XCTAssertThrowsError(try service.execute(.init(operation: "statistics", arguments: ["op": .string("regressionT"), "x": x, "y": y, "summaryX": .object(["count": .number(4), "mean": .number(2.5), "sd": .number(1)])])))
        XCTAssertThrowsError(try service.execute(.init(operation: "evaluate", arguments: ["expression": .string("ttest(2)")])))
    }
}
