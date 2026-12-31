import Foundation
import XCTest
import AxiomMath
import AxiomNumerics
@testable import AxiomAutomation

final class InferenceIntegrityTests: XCTestCase {
    private let service = AutomationService()

    func testBothTailsAndRawMomentsAgreeAcrossExpressionAndStructuredEntry() throws {
        let structured = try service.execute(.init(operation: "statistics", arguments: [
            "op": .string("ztest"), "data": .from([1e200,3,-1e200]), "sigma": .number(1)
        ])).decode(HypothesisTestResult.self)
        let formula = try service.execute(.init(operation: "evaluate", arguments: [
            "expression": .string("ztest([1e200,3,-1e200],1)")
        ]))
        let result = try XCTUnwrap(formula["value"].decode(MathValue.self).inferenceTestValue)
        XCTAssertEqual(result.estimate, 1)
        XCTAssertEqual(structured.statistic, result.statistic)
        XCTAssertEqual(try XCTUnwrap(structured.leftPValue), try XCTUnwrap(result.leftPValue))
        XCTAssertEqual(try XCTUnwrap(structured.rightPValue), try XCTUnwrap(result.rightPValue))
        XCTAssertEqual(structured.pValue, result.pValue)
        XCTAssertEqual(try XCTUnwrap(structured.rightPValue) * 2, structured.pValue)
    }

    func testUnresolvableTailPixelsDoNotEraseTheJointProbability() throws {
        for (name, input, null) in [("ztest", [1.0,38.49,1.0], 0.0), ("ttest", [3.0,0.0,sqrt(3.0)], -4.6e161)] {
            let payload = try service.execute(.init(operation: "statistics.diagram", arguments: [
                "op": .string(name), "format": .string("svg"), "null": .number(null),
                "summary": .object(["count": .number(input[0]), "mean": .number(input[1]), "sd": .number(input[2])])
            ]))
            let diagram = try payload["diagram"].decode(InferenceDiagram.self)
            XCTAssertEqual(diagram.pValue, Double.leastNonzeroMagnitude)
            XCTAssertEqual(diagram.recomputedPValue, diagram.pValue)
            XCTAssertEqual(diagram.tails.map(\.probability), [0,0])
            XCTAssertTrue(diagram.warnings.contains { $0.contains("before rounding") })
            XCTAssertTrue(try XCTUnwrap(payload["svg"].stringValue).contains("inference-offscreen"))
        }
    }

    func testRejectsContradictoryOptionsWithoutBlockingOtherCalls() throws {
        let invalid: [[String:JSONValue]] = [
            ["op":.string("ttest"),"data":try .from([1,2,3]),"sigma":.number(2)],
            ["op":.string("twoSampleT"),"x":try .from([1,2]),"y":try .from([3,4]),"equalVariances":.string("false")],
            ["op":.string("chiSquareGoodnessOfFit"),"data":try .from([5,3]),"alternative":.string("less")],
            ["op":.string("chiSquareIndependence"),"values":try .from([[2,1],[4,5]]),"null":.number(1)],
            ["op":.string("proportionInterval"),"successes":.number(3),"trials":.number(4),"alternative":.string("less")]
        ]
        for args in invalid {
            XCTAssertThrowsError(try service.execute(.init(operation: "statistics", arguments: args)))
        }
        let result = try service.execute(.init(operation: "statistics", arguments: [
            "op":.string("chiSquareGoodnessOfFit"), "data":.from([10,10]), "alternative":.string("greater")
        ]))
        XCTAssertEqual(result["pValue"].numberValue, 1)
        XCTAssertEqual(result["leftPValue"].numberValue, 0)
        XCTAssertEqual(result["rightPValue"].numberValue, 1)
    }
}
