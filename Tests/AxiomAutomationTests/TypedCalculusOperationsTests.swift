import Foundation
import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class TypedCalculusOperationsTests: XCTestCase {
    private let service = AutomationService()

    func testLimitProtocolPreservesExactRemovalAndSignedInfinityEvidence() throws {
        let removable = try service.execute(.init(operation: "limit.analyze", arguments: [
            "expression": .string("(x^2-1)/(x-1)"), "point": .number(1)]))
        let result = try removable.decode(LimitAnalysis.self)
        XCTAssertEqual(result.classification, .finite)
        XCTAssertEqual(result.exactValue, "2")
        XCTAssertTrue(result.isProven)
        XCTAssertEqual(result.evaluations, 0)
        let pole = try service.execute(.init(operation: "limit.analyze", arguments: [
            "expression": .string("1/x"), "point": .object(["kind": .string("finite"), "value": .number(0)])]))
        let analysis = try pole.decode(LimitAnalysis.self)
        XCTAssertEqual(analysis.classification, .doesNotExist)
        XCTAssertEqual(analysis.left?.classification, .negativeInfinity)
        XCTAssertEqual(analysis.right?.classification, .positiveInfinity)
        XCTAssertTrue(analysis.isProven)
        XCTAssertNil(analysis.value)
        XCTAssertFalse(analysis.converged)
        // Infinite mathematical conclusions must remain valid portable JSON.
        XCTAssertEqual(try JSONDecoder().decode(LimitAnalysis.self, from: JSONEncoder().encode(analysis)), analysis)
    }

    func testInfiniteEndpointFormsAgreeWithoutNonfiniteJSONNumbers() throws {
        var arguments: [String: JSONValue] = ["expression": .string("(3*x^2+1)/(2*x^2-7)"), "point": .string("+∞")]
        let textEndpoint = try service.execute(.init(operation: "limit.analyze", arguments: arguments)).decode(LimitAnalysis.self)
        arguments["point"] = .object(["kind": .string("positiveInfinity")])
        let typedEndpoint = try service.execute(.init(operation: "limit.analyze", arguments: arguments)).decode(LimitAnalysis.self)
        XCTAssertEqual(textEndpoint, typedEndpoint)
        XCTAssertEqual(typedEndpoint.exactValue, "3/2")
        XCTAssertEqual(typedEndpoint.value, 1.5)
        XCTAssertTrue(typedEndpoint.isProven)
        arguments["point"] = .object(["kind": .string("positiveInfinity"), "value": .number(10)])
        XCTAssertThrowsError(try service.execute(.init(operation: "limit.analyze", arguments: arguments)))
    }

    func testNumericalLimitUsesDocumentFunctionsAndRetainsUnprovedStatus() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=a*sin(t)/t"), MathBlock(source: "a=3")])
        let result = try service.execute(.init(operation: "limit.analyze", arguments: [
            "expression": .string("f(x)"), "document": try .from(document), "point": .number(0)]))
            .decode(LimitAnalysis.self)
        XCTAssertEqual(result.classification, .finite)
        XCTAssertEqual(try XCTUnwrap(result.value), 3, accuracy: 1e-7)
        XCTAssertFalse(result.isProven)
        XCTAssertGreaterThan(result.evaluations, 0)
        XCTAssertFalse(try XCTUnwrap(result.left).samples.isEmpty)
        XCTAssertFalse(try XCTUnwrap(result.right).samples.isEmpty)
    }

    func testImproperProtocolDoesNotPublishAFalsePrincipalValue() throws {
        let result = try service.execute(.init(operation: "integrate.improper", arguments: [
            "expression": .string("1/x"), "lower": .number(-1), "upper": .number(1),
            "breakpoints": .array([.number(0)]), "maximumRefinements": .number(12)]))
            .decode(ImproperIntegralResult.self)
        XCTAssertFalse(result.converged)
        XCTAssertNil(result.value)
        XCTAssertTrue(result.components.contains { !$0.converged })
        XCTAssertEqual(result.evaluations, result.components.reduce(0) { $0 + $1.evaluations })
        XCTAssertEqual(try JSONDecoder().decode(ImproperIntegralResult.self, from: JSONEncoder().encode(result)), result)
    }

    func testIntegralProtocolUsesDocumentContextAndReportsBudgetExhaustion() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=3")])
        var arguments: [String: JSONValue] = ["expression": .string("a*x"), "document": try .from(document),
            "lower": .number(2), "upper": .number(0)]
        let ordinary = try service.execute(.init(operation: "integrate.improper", arguments: arguments)).decode(ImproperIntegralResult.self)
        XCTAssertTrue(ordinary.converged)
        XCTAssertEqual(try XCTUnwrap(ordinary.value), -6, accuracy: 1e-9)
        arguments["expression"] = .string("exp(-x)")
        arguments["lower"] = .number(0)
        arguments["upper"] = .object(["kind": .string("positiveInfinity")])
        arguments["maximumEvaluations"] = .number(1)
        let stopped = try service.execute(.init(operation: "integrate.improper", arguments: arguments)).decode(ImproperIntegralResult.self)
        XCTAssertFalse(stopped.converged)
        XCTAssertNil(stopped.value)
        XCTAssertEqual(stopped.status, .evaluationBudgetExhausted)
        XCTAssertEqual(stopped.evaluations, 1)
        arguments["useExtrapolation"] = .string("true")
        XCTAssertThrowsError(try service.execute(.init(operation: "integrate.improper", arguments: arguments)))
    }
}
