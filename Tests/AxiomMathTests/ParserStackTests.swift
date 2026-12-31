import Foundation
import XCTest
@testable import AxiomMath

final class ParserStackTests: XCTestCase, @unchecked Sendable {
    private func onSmallStack<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            let worker = Thread {
                do { continuation.resume(returning: try body()) }
                catch { continuation.resume(throwing: error) }
            }
            worker.stackSize = 512 * 1024
            worker.start()
        }
    }

    func testReparseAndEvaluateReturnedDerivativeOnSmallStack() async throws {
        // Use the actual outputs in the same order as the two helpers.
        let engine = MathEngine()
        let primitive = try engine.integrateSymbolically("(2*x+3)/(x^2+1)^2")
        let derivative = try engine.derivative(primitive.description)
        let input = "with((\(derivative.description)),x,(-2))"
        let result = try await onSmallStack {
            try MathEngine().evaluate(input).requireReal()
        }
        XCTAssertEqual(result, -1.0 / 25, accuracy: 2e-11)
    }

    func testMaximumNestingIsLogicalAndNotAThreadStackLimit() async throws {
        let accepted = String(repeating: "(", count: 255) + "1" + String(repeating: ")", count: 255)
        let result = try await onSmallStack { try MathParser().parse(accepted) }
        XCTAssertEqual(result, .number(1))
        do {
            _ = try await onSmallStack { try MathParser().parse("(" + accepted + ")") }
            XCTFail("The original 256-level limit should still apply")
        } catch MathError.resourceLimit(let reason) {
            XCTAssertTrue(reason.contains("256"))
        }
    }

    func testShallowSiblingsAndNestedArgumentRulesRemainDistinct() async throws {
        let count = 4096
        let list = "[" + Array(repeating: "x", count: count).joined(separator: ",") + "]"
        let result = try await onSmallStack { try MathParser().parse(list) }
        guard case .list(let entries) = result else { return XCTFail("Expected a list") }
        XCTAssertEqual(entries.count, count)
        XCTAssertTrue(entries.allSatisfy { $0 == .symbol("x") })
        let nested = String(repeating: "sin(", count: 145) + "x" + String(repeating: ")", count: 145)
        var node = try await onSmallStack { try MathParser().parse(nested) }
        for _ in 0..<145 {
            guard case .call("sin", let args) = node, args.count == 1 else { return XCTFail("Lost an argument frame") }
            node = args[0]
        }
        XCTAssertEqual(node, .symbol("x"))
    }

    func testOriginalMultibyteErrorOffsetsAndPowerAssociativity() throws {
        let parser = MathParser()
        XCTAssertThrowsError(try parser.parse("β+(1,2,3,4)")) { error in
            XCTAssertEqual((error as? MathError)?.sourceSpan, SourceSpan(start: 3, end: 4))
        }
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("-2^3^2"), .integer(-512))
        XCTAssertEqual(try engine.evaluate("2^(-2)"), .exact(try Rational(1, 4)))
    }
}
