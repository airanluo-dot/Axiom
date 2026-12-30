import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class NaturalContextTests: XCTestCase {
    func testDocumentFunctionsAndAnglesReachTheSharedEngine() throws {
        var document = WorkspaceDocument(blocks: [MathBlock(source: "a=2"), MathBlock(source: "f(t)=a*t")])
        document.settings.angleMode = "degrees"
        let input: [String: JSONValue] = ["text": .string("计算 f(3)+sin(30)"), "document": try .from(document)]
        let result = try AutomationService().execute(.init(operation: "natural", arguments: input))
        let direct = try AutomationService().execute(.init(operation: "evaluate", arguments: [
            "expression": .string("f(3)+sin(30)"), "document": try .from(document)]))
        XCTAssertEqual(result, direct)
        XCTAssertEqual(try result["value"].decode(MathValue.self).realValue, 6.5)
    }

    func testExplicitVariableOverrideSearchIntervalAndParsedExpressionAreKept() throws {
        let service = AutomationService()
        let values: [String: JSONValue] = ["text": .string("calculate a+1"), "expression": .string("1/0"),
            "variables": .object(["a": .number(4)])]
        XCTAssertEqual(try service.execute(.init(operation: "natural", arguments: values))["text"].stringValue, "5")
        let solved = try service.execute(.init(operation: "natural", arguments: [
            "text": .string("solve x^2-9=0"), "lower": .number(2), "upper": .number(4)]))
        XCTAssertEqual(solved["roots"].arrayValue?.compactMap(\.numberValue), [3])
    }

    func testHighPrecisionAndIntegralBoundsAreNotDropped() throws {
        let service = AutomationService()
        let high = try service.execute(.init(operation: "natural", arguments: ["text": .string("calculate 1/3"), "digits": .number(50)]))
        XCTAssertTrue(high["decimal"].stringValue?.hasPrefix("0." + String(repeating: "3", count: 40)) == true)
        let integral = try service.execute(.init(operation: "natural", arguments: [
            "text": .string("integrate x"), "lower": .number(0), "upper": .number(2)]))
        XCTAssertEqual(try XCTUnwrap(integral["value"].numberValue), 2, accuracy: 1e-10)
    }
}
