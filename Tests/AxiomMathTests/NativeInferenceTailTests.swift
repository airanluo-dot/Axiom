import XCTest
@testable import AxiomMath

final class NativeInferenceTailTests: XCTestCase {
    func testProjectionUsesTheRequestedSideAndRejectsWrongDegrees() throws {
        XCTAssertEqual(try NativeInferenceTails.probability(.studentT, score: 1, degrees: 1, side: .right), 0.25)
        XCTAssertEqual(try NativeInferenceTails.probability(.studentT, score: 1, degrees: 1, side: .twoSided), 0.5)
        XCTAssertEqual(try NativeInferenceTails.probability(.chiSquare, score: 0, degrees: 2, side: .right), 1)
        XCTAssertThrowsError(try NativeInferenceTails.probability(.chiSquare, score: 1, degrees: 2, side: .twoSided))
        XCTAssertThrowsError(try NativeInferenceTails.probability(.studentT, score: 1, degrees: 0, side: .right))
        XCTAssertThrowsError(try NativeInferenceTails.probability(.chiSquare, score: 1, degrees: 1025, side: .right))
    }
}

@MainActor
final class NativeInferenceCancellationTests: XCTestCase {
    func testCancellationPropagatesBeforeEnteringTheNativeKernel() async {
        let cancelled = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try NativeInferenceTails.probability(.studentT, score: 38.49, degrees: 1e6, side: .twoSided)
                return false
            } catch is CancellationError { return true }
            catch { return false }
        }.value
        XCTAssertTrue(cancelled)
    }
}
