import XCTest
import AxiomNumerics
@testable import AxiomAutomation

final class InferenceDiagramOperationTests: XCTestCase {
    func testActualSummaryTestAndTwoTailsHaveTheSameProbability() throws {
        let service = AutomationService()
        let arguments: [String: JSONValue] = ["op": .string("ztest"),
            "summary": .object(["count": .number(100), "mean": .number(0.4), "sd": .number(2)]),
            "null": .number(0), "format": .string("svg")]
        let actual = try service.execute(.init(operation: "statistics", arguments: arguments)).decode(HypothesisTestResult.self)
        let response = try service.execute(.init(operation: "statistics.diagram", arguments: arguments))
        let payload = try XCTUnwrap(response.objectValue)
        let test = try XCTUnwrap(payload["test"]).decode(HypothesisTestResult.self)
        let diagram = try XCTUnwrap(payload["diagram"]).decode(InferenceDiagram.self)
        XCTAssertEqual(test.statistic, actual.statistic)
        XCTAssertEqual(test.pValue, actual.pValue)
        XCTAssertEqual(diagram.statistic, 2, accuracy: 1e-14)
        XCTAssertEqual(diagram.pValue, 0.04550026389635842, accuracy: 2e-14)
        XCTAssertEqual(diagram.tails.count, 2)
        XCTAssertEqual(diagram.tails.reduce(0) { $0 + $1.probability }, actual.pValue, accuracy: 2e-14)
        XCTAssertEqual(diagram.recomputedPValue, actual.pValue, accuracy: 2e-14)
        XCTAssertTrue(try XCTUnwrap(payload["svg"]?.stringValue).contains("<svg"))
    }

    func testDiagramRequiresOriginalInputsAndAnActualInferenceOperation() throws {
        let service = AutomationService()
        let invalidArguments: [[String: JSONValue]] = [
            ["op": .string("summary"), "data": .array([.number(1), .number(2)])],
            ["op": .string("ttest"), "test": .object(["pValue": .number(0)])],
            ["op": .string("ztest"), "summary": .object(["count": .number(10), "mean": .number(1), "sd": .number(2)]), "format": .string("png")],
            ["op": .string("ztest"), "summary": .object(["count": .number(10), "mean": .number(1), "sd": .number(2)]), "width": .number(800)]
        ]
        for arguments in invalidArguments {
            XCTAssertThrowsError(try service.execute(.init(operation: "statistics.diagram", arguments: arguments)))
        }
        let schema = try XCTUnwrap(ToolRegistry.tools.first { $0.name == "statistics.diagram" }).inputSchema
        XCTAssertEqual(schema.objectValue?["additionalProperties"]?.boolValue, false)
        XCTAssertNotNil(schema.objectValue?["properties"]?.objectValue?["summaryX"])
    }
}
