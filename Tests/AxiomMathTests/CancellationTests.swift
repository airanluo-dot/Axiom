import XCTest
@testable import AxiomMath

@MainActor final class CancellationTests: XCTestCase {
    func testPreCancelledEvaluationStopsBeforeStartingALargeSequence() async throws {
        let task = Task.detached { () throws -> MathValue in
            withUnsafeCurrentTask { $0?.cancel() }
            return try MathEngine().evaluate("sum(k^2,k,1,1000000000)")
        }
        do {
            _ = try await task.value
            XCTFail("A cancelled calculation must not evaluate a large sequence")
        } catch is CancellationError {
            // The work budget would throw MathError if the calculation had run.
        } catch {
            XCTFail("Expected cooperative cancellation before computation, received \(error)")
        }
    }
}
