import Foundation
import XCTest
@testable import AxiomApp

final class NativeImportQueueTests: XCTestCase {
    func testBusyQueueRetainsEveryAcceptedBatchInOrder() throws {
        let a = URL(fileURLWithPath: "/tmp/first.csv")
        let b = URL(fileURLWithPath: "/tmp/second.tsv")
        let c = URL(fileURLWithPath: "/tmp/third.png")
        var queue = NativeImportQueue()
        XCTAssertTrue(queue.enqueue([a]))
        let first = try XCTUnwrap(queue.beginNext())
        XCTAssertTrue(queue.enqueue([b, c]))
        XCTAssertTrue(queue.enqueue([a]))
        XCTAssertNil(queue.beginNext(), "An active import must not be replaced by a new drop")
        XCTAssertEqual(queue.waitingFileCount, 3)
        XCTAssertTrue(queue.finish(first.id))
        let second = try XCTUnwrap(queue.beginNext())
        XCTAssertEqual(second.urls, [b, c])
        XCTAssertTrue(queue.finish(second.id))
        let third = try XCTUnwrap(queue.beginNext())
        XCTAssertEqual(third.urls, [a])
        XCTAssertTrue(queue.finish(third.id))
        XCTAssertNil(queue.beginNext())
    }

    func testDuplicateURLsRemainExplicitImportRequests() throws {
        let url = URL(fileURLWithPath: "/tmp/repeated.csv")
        var queue = NativeImportQueue()
        queue.enqueue([url, url])
        queue.enqueue([url])
        let first = try XCTUnwrap(queue.beginNext())
        XCTAssertEqual(first.urls, [url, url])
        queue.finish(first.id)
        let second = try XCTUnwrap(queue.beginNext())
        XCTAssertEqual(second.urls, [url])
        XCTAssertNotEqual(first.id, second.id)
    }

    func testDropAfterCancellationWaitsForOldTaskAndSurvivesItsCompletion() throws {
        let old = URL(fileURLWithPath: "/tmp/active.csv")
        let cancelled = URL(fileURLWithPath: "/tmp/waiting.csv")
        let fresh = URL(fileURLWithPath: "/tmp/after-cancel.csv")
        var queue = NativeImportQueue()
        queue.enqueue([old])
        let active = try XCTUnwrap(queue.beginNext())
        queue.enqueue([cancelled])
        XCTAssertEqual(queue.cancelWaiting(), 1)
        XCTAssertTrue(queue.enqueue([fresh]))
        XCTAssertNil(queue.beginNext())
        XCTAssertTrue(queue.finish(active.id))
        let restarted = try XCTUnwrap(queue.beginNext())
        XCTAssertEqual(restarted.urls, [fresh])
        XCTAssertFalse(queue.finish(active.id), "Old cleanup must not finish a newer request")
        XCTAssertEqual(queue.active?.id, restarted.id)
        queue.finish(restarted.id)
        XCTAssertNil(queue.beginNext())
    }

    func testEmptyDropIsRejectedWithoutStartingWork() {
        var queue = NativeImportQueue()
        XCTAssertFalse(queue.enqueue([]))
        XCTAssertFalse(queue.hasWaitingBatches)
        XCTAssertEqual(queue.waitingFileCount, 0)
        XCTAssertNil(queue.beginNext())
    }
}
