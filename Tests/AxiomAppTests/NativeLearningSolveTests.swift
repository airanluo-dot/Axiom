import Foundation
import XCTest
@testable import AxiomApp
import AxiomAutomation
import AxiomDocument
import AxiomMath

final class NativeLearningSolveTests: XCTestCase {
    func testUnavailableDerivationRetainsActualSolutionAndDocumentContext() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=0")])
        let arguments: [String: JSONValue] = ["expression": .string("sin(t)=a"), "variable": .string("t"),
            "lower": .number(2), "upper": .number(4), "document": try .from(document)]
        let request = AutomationRequest(operation: "explain.solve", arguments: arguments)
        let direct = try AutomationService().execute(AutomationRequest(operation: "solve", arguments: arguments))
        let response = try NativeMathToolRequests.execute(request)
        XCTAssertEqual(response.request.operation, "solve")
        XCTAssertEqual(response.request.arguments, arguments)
        XCTAssertEqual(response.value, direct)
        XCTAssertNotNil(response.derivationUnavailableReason)
        XCTAssertNil(response.value["steps"].arrayValue)
        let solution = try response.value.decode(EquationSolution.self)
        XCTAssertEqual(solution.status, .finite)
        XCTAssertEqual(solution.roots.count, 1)
        XCTAssertEqual(try XCTUnwrap(solution.roots.first), .pi, accuracy: 1e-8)
        XCTAssertFalse(solution.isComplete)
        XCTAssertFalse(solution.notes.isEmpty)
    }

    func testSupportedDerivationKeepsSharedStepsAndRequestedOperation() throws {
        let request = AutomationRequest(operation: "explain.solve", arguments: ["expression": .string("x^2=2")])
        let direct = try AutomationService().execute(request)
        let response = try NativeMathToolRequests.execute(request)
        XCTAssertEqual(response.value, direct)
        XCTAssertEqual(response.request.operation, request.operation)
        XCTAssertEqual(response.request.arguments, request.arguments)
        XCTAssertNil(response.derivationUnavailableReason)
        let derivation = try response.value.decode(EquationDerivation.self)
        XCTAssertFalse(derivation.steps.isEmpty)
        XCTAssertTrue(derivation.solution.isComplete)
    }

    // These injected errors test adapter dispatch boundaries only. The actual
    // equations and mathematical results above use AutomationService directly.
    func testDomainAndResourceErrorsDoNotInvokeFallback() {
        let request = AutomationRequest(operation: "explain.solve", arguments: ["expression": .string("x=1")])
        for failure in [MathError.domain("outside original domain"), .resourceLimit("calculation budget exhausted")] {
            var operations: [String] = []
            XCTAssertThrowsError(try NativeMathToolRequests.execute(request, using: { attempted in
                operations.append(attempted.operation)
                throw failure
            })) { error in
                XCTAssertEqual(error as? MathError, failure)
            }
            XCTAssertEqual(operations, ["explain.solve"])
        }
    }

    func testCancellationDoesNotInvokeFallback() {
        let request = AutomationRequest(operation: "explain.solve")
        var operations: [String] = []
        XCTAssertThrowsError(try NativeMathToolRequests.execute(request, using: { attempted in
            operations.append(attempted.operation)
            throw CancellationError()
        })) { error in
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(operations, ["explain.solve"])
    }

    func testUnsupportedOtherOperationsDoNotBecomeEquationSolves() {
        let failure = MathError.unsupported("no supported operation")
        for operation in ["solve", "explain.differentiate", "explain.algebra"] {
            var operations: [String] = []
            XCTAssertThrowsError(try NativeMathToolRequests.execute(AutomationRequest(operation: operation), using: { attempted in
                operations.append(attempted.operation)
                throw failure
            })) { error in
                XCTAssertEqual(error as? MathError, failure)
            }
            XCTAssertEqual(operations, [operation])
        }
    }

    func testFallbackSolverFailureRemainsAnError() {
        let request = AutomationRequest(operation: "explain.solve", arguments: ["expression": .string("sin(x)=0")])
        let failure = MathError.resourceLimit("solver budget exhausted")
        var operations: [String] = []
        XCTAssertThrowsError(try NativeMathToolRequests.execute(request, using: { attempted in
            operations.append(attempted.operation)
            if attempted.operation == "explain.solve" { throw MathError.unsupported("no verified derivation") }
            throw failure
        })) { error in
            XCTAssertEqual(error as? MathError, failure)
        }
        XCTAssertEqual(operations, ["explain.solve", "solve"])
    }
}
