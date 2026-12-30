import XCTest
import AxiomNumerics
@testable import AxiomAutomation

final class ODEBridgeTests: XCTestCase {
    func testScalarEventUsesSharedFunctionsAndStopsAtActualRoot() throws {
        let result = try AutomationService().execute(.init(operation: "ode", arguments: [
            "expression": .string("f(y)"), "functions": .array([.object(["name": .string("f"), "parameters": .array([.string("v")]), "expression": .string("v")])]),
            "y0": .number(1), "upper": .number(2), "maximumStep": .number(0.1),
            "events": .array([.object(["id": .string("target"), "expression": .string("y-e"), "terminal": .bool(true), "direction": .string("increasing")])])
        ]))
        let solution = try result.decode(ODEResult.self)
        XCTAssertTrue(solution.success)
        XCTAssertEqual(solution.stopReason, .terminalEvent)
        XCTAssertEqual(solution.finalTime, 1, accuracy: 1e-7)
        XCTAssertEqual(solution.finalState[0], exp(1), accuracy: 1e-8)
        XCTAssertEqual(solution.events.first?.id, "target")
        XCTAssertEqual(result["stateNames"], .array([.string("y")]))
        XCTAssertGreaterThan(solution.functionEvaluations, 0)
    }

    func testCoupledSystemUsesNamedStatesAndIndependentVariable() throws {
        let result = try AutomationService().execute(.init(operation: "ode", arguments: [
            "expressions": .array([.string("v"), .string("-u")]), "stateNames": .array([.string("u"), .string("v")]),
            "initialState": .array([.number(1), .number(0)]), "variable": .string("t"), "upper": .number(.pi / 2),
            "componentAbsoluteTolerances": .array([.number(1e-11), .number(1e-11)])
        ])).decode(ODEResult.self)
        XCTAssertTrue(result.success)
        XCTAssertEqual(result.finalState[0], 0, accuracy: 1e-7)
        XCTAssertEqual(result.finalState[1], -1, accuracy: 1e-7)
        XCTAssertEqual(result.finalTime, .pi / 2)
    }

    func testBudgetFailureRemainsStructuredAndLegacyRK4RemainsExplicit() throws {
        let service = AutomationService()
        let failed = try service.execute(.init(operation: "ode", arguments: ["expression": .string("y"), "y0": .number(1), "upper": .number(100), "maximumSteps": .number(1), "maximumStep": .number(0.01)])).decode(ODEResult.self)
        XCTAssertFalse(failed.success)
        XCTAssertEqual(failed.stopReason, .maximumSteps)
        XCTAssertLessThan(failed.finalTime, failed.requestedEndTime)
        XCTAssertFalse(failed.diagnostics.isEmpty)
        let fixed = try service.execute(.init(operation: "ode", arguments: ["expression": .string("y"), "y0": .number(1), "upper": .number(1), "steps": .number(100)]))
        XCTAssertEqual(fixed.arrayValue?.count, 101)
        XCTAssertEqual(try XCTUnwrap(fixed.arrayValue?.last?["y"].numberValue), exp(1), accuracy: 1e-8)
        XCTAssertThrowsError(try service.execute(.init(operation: "ode", arguments: ["expression": .string("y"), "y0": .number(1), "upper": .number(1), "steps": .number(100), "events": .array([])])))
        XCTAssertThrowsError(try service.execute(.init(operation: "ode", arguments: ["expressions": .array([.string("x")]), "stateNames": .array([.string("x")]), "initialState": .array([.number(1)]), "upper": .number(1)])))
    }
}
