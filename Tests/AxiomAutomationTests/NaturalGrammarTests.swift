import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class NaturalGrammarTests: XCTestCase {
    func testExplicitVariablePhrasesAgreeInBothLanguages() throws {
        let english = try NaturalLanguageInterpreter.interpret("Please differentiate t^3 with respect to t")
        let chinese = try NaturalLanguageInterpreter.interpret("请对 t^3 关于 t 求导")
        XCTAssertEqual(english.operation, "differentiate")
        XCTAssertEqual(english.arguments, chinese.arguments)
        let result = try AutomationService().execute(english)
        XCTAssertEqual(try MathEngine().evaluateReal(XCTUnwrap(result["expression"].stringValue), variables: ["t": 2]), 12)
        XCTAssertEqual(try NaturalLanguageInterpreter.interpret("计算1+2").arguments["expression"], .string("1+2"))
    }

    func testBoundsResolveDocumentExpressionsAndPreviewDoesNotIntegrate() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=2")])
        let arguments: [String: JSONValue] = ["text": .string("integrate x^2 from 0 to a with respect to x"), "document": try .from(document)]
        let preview = try AutomationService().execute(.init(operation: "natural.interpret", arguments: arguments)).decode(AutomationRequest.self)
        XCTAssertEqual(preview.operation, "integrate.improper")
        XCTAssertEqual(preview.arguments["upper"], .number(2))
        XCTAssertEqual(preview.arguments["variable"], .string("x"))
        let result = try AutomationService().execute(.init(operation: "natural", arguments: arguments))
        XCTAssertEqual(try XCTUnwrap(result["value"].numberValue), 8.0/3, accuracy: 1e-8)
        XCTAssertEqual(result["converged"], .bool(true))
    }

    func testLimitsAndSolveIntervalsRetainExplicitOperands() throws {
        let request = try NaturalLanguageInterpreter.interpret("limit of 1/x as x approaches 0 from right")
        XCTAssertEqual(request.operation, "limit.analyze")
        XCTAssertEqual(request.arguments["side"], .string("right"))
        let result = try AutomationService().execute(request)
        XCTAssertEqual(result["classification"].stringValue, "positiveInfinity")
        let chinese = try NaturalLanguageInterpreter.interpret("求 1/x 在 x 趋于 0 时的右极限")
        XCTAssertEqual(chinese.arguments, request.arguments)
        let solve = try NaturalLanguageInterpreter.interpret("solve t^2-9=0 for t in [0, 4]")
        XCTAssertEqual(try AutomationService().execute(solve)["roots"].arrayValue?.compactMap(\.numberValue), [3])
    }

    func testStatisticsUseActualListsAndUnambiguousPopulationConvention() throws {
        let service = AutomationService(), document = WorkspaceDocument(blocks: [MathBlock(source: "L=[1,2,3]")])
        func value(_ text: String) throws -> Double {
            let result = try service.execute(.init(operation: "natural", arguments: ["text": .string(text), "document": .from(document)]))
            return try XCTUnwrap(result["value"].decode(MathValue.self).realValue)
        }
        XCTAssertEqual(try value("mean of L"), 2)
        XCTAssertEqual(try value("求 L 的平均值"), 2)
        XCTAssertEqual(try value("sample variance of L"), 1)
        XCTAssertEqual(try value("population variance of L"), 2.0/3, accuracy: 1e-12)
        XCTAssertThrowsError(try NaturalLanguageInterpreter.interpret("variance of L"))
    }

    func testUnitsAndMatrixRequestsRunSharedVerifiedOperations() throws {
        let service = AutomationService()
        let converted = try service.execute(.init(operation: "natural", arguments: ["text": .string("convert a from cm to m"), "variables": .object(["a": .number(250)])]))
        XCTAssertEqual(converted["value"], .number(2.5))
        let matrix = try NaturalLanguageInterpreter.interpret("determinant of matrix([[1,2],[3,4]])")
        XCTAssertEqual(matrix.operation, "matrix"); XCTAssertEqual(matrix.arguments["op"], .string("determinant"))
        XCTAssertEqual(try service.execute(matrix), try service.execute(.init(operation: "matrix", arguments: matrix.arguments)))
        XCTAssertThrowsError(try service.execute(.init(operation: "natural", arguments: ["text": .string("convert 1 from m to kg")])))
    }

    func testMalformedOrUnrecognizedLanguageCannotBecomeAGuessedCalculation() throws {
        XCTAssertThrowsError(try NaturalLanguageInterpreter.interpret("make this look correct"))
        XCTAssertThrowsError(try NaturalLanguageInterpreter.interpret("integrate x from nope to 1"))
        XCTAssertThrowsError(try NaturalLanguageInterpreter.interpret("differentiate x with respect to x+y"))
        XCTAssertThrowsError(try NaturalLanguageInterpreter.interpret(String(repeating: "a", count: 20_001)))
        let preview = try AutomationService().execute(.init(operation: "natural.interpret", arguments: ["text": .string("calculate 1/0")]))
        XCTAssertEqual(preview["operation"], .string("evaluate"))
        XCTAssertEqual(preview["arguments"]["expression"], .string("1/0"))
        XCTAssertThrowsError(try AutomationService().execute(.init(operation: "natural", arguments: ["text": .string("calculate 1/0")])))
    }
}
