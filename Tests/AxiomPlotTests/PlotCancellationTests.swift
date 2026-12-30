import XCTest
@testable import AxiomPlot

@MainActor final class PlotCancellationTests: XCTestCase {
    func testActualTaskCancellationDuringDenseSamplingStopsAtNextSample() async throws {
        let operation = Task.detached { () throws -> (Int, Bool) in
            var evaluations = 0
            do {
                _ = try MeshSampler3D.implicit(bounds: .init(), resolution: 96) { x, y, z in
                    evaluations += 1
                    if evaluations == 128 { withUnsafeCurrentTask { $0?.cancel() } }
                    return x*x + y*y + z*z - 1
                }
                return (evaluations, false)
            } catch is CancellationError { return (evaluations, true) }
        }
        let (evaluations, cancelled) = try await operation.value
        XCTAssertTrue(cancelled, "A real cancelled sampling Task must propagate CancellationError")
        XCTAssertEqual(evaluations, 128)
    }

    func testCallbackCancellationIsNotAUndefinedDomainHole() {
        XCTAssertThrowsError(try PlotSampler2D.implicit(bounds: .init(), resolution: 32) { _, _ in throw CancellationError() }) { error in
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertThrowsError(try PlotSampler2D.parametric(range: 0...1) { _ in throw CancellationError() }) { error in
            XCTAssertTrue(error is CancellationError)
        }
    }

    func testCancellationDuringSurfaceContinuityProbesIsPropagated() async throws {
        let operation = Task.detached { () throws -> (Int, Bool) in
            var evaluations = 0
            do {
                _ = try MeshSampler3D.explicit(xRange: -1...1, yRange: -1...1, resolution: 4) { x, y in
                    evaluations += 1
                    if evaluations == 40 { withUnsafeCurrentTask { $0?.cancel() } }
                    return x + y
                }
                return (evaluations, false)
            } catch is CancellationError { return (evaluations, true) }
        }
        let result = try await operation.value
        XCTAssertEqual(result.0, 40, "Cancellation occurs after the 25 grid vertices, during actual continuity probes.")
        XCTAssertTrue(result.1)
    }
}
