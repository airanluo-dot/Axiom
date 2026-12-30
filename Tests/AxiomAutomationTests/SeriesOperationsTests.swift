import Foundation
import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class SeriesOperationsTests: XCTestCase {
    private let service = AutomationService()

    func testDocumentSeriesRetainsExactSumAndIndependentlyCheckableTail() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=3/7")])
        let result = try service.execute(.init(operation: "series.analyze", arguments: [
            "expression": .string("a/2^n"), "document": try .from(document),
            "from": .number(0), "maximumTerms": .number(64), "absoluteTolerance": .number(1e-6)]))
            .decode(SeriesAnalysisResult.self)
        let engine = MathEngine()
        XCTAssertEqual(result.convergence, .absolute)
        XCTAssertEqual(try engine.evaluate(XCTUnwrap(result.exactSum)), try engine.evaluate("6/7"))
        XCTAssertTrue(result.toleranceCertified)
        XCTAssertEqual(result.stopReason, .tolerance)
        XCTAssertEqual(result.evaluations, result.termsSummed)
        XCTAssertEqual(result.lastIndex, result.termsSummed - 1)
        guard case .exact(let partial) = result.partialSum else { return XCTFail("The rational series prefix lost exact arithmetic") }
        let tail = try XCTUnwrap(result.remainderBound?.exactUpperBound)
        XCTAssertEqual(MathValue.exact(partial + tail), try engine.evaluate("6/7"))
        XCTAssertLessThanOrEqual(tail.doubleValue, 1e-6)
        XCTAssertEqual(try JSONDecoder().decode(SeriesAnalysisResult.self, from: JSONEncoder().encode(result)), result)
    }

    func testFiniteObservationsKeepDocumentFunctionMeaningWithoutInventingConvergence() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "f(k)=sin(k*k)")])
        let result = try service.execute(.init(operation: "series.analyze", arguments: [
            "expression": .string("f(j)"), "index": .string("j"), "from": .number(1),
            "maximumTerms": .number(4), "document": try .from(document)]))
            .decode(SeriesAnalysisResult.self)
        let engine = try WorkspaceEvaluator.makeEngine(document).0
        let expected = try (1...4).reduce(0.0) { try $0 + engine.evaluateReal("f(\($1))") }
        XCTAssertEqual(try result.partialSum.requireReal(), expected, accuracy: 2e-15)
        XCTAssertEqual(result.convergence, .undetermined)
        XCTAssertFalse(result.toleranceCertified)
        XCTAssertFalse(result.evidence.contains { $0.kind == .proof })
        XCTAssertNil(result.exactSum)
        XCTAssertEqual(result.termsSummed, 4)
        XCTAssertEqual(result.evaluations, 4)
        XCTAssertEqual(result.lastIndex, 4)
        XCTAssertEqual(result.stopReason, .termBudget)
    }

    func testTermBudgetReturnsTheActualPrefixAndAnUnmetTarget() throws {
        let result = try service.execute(.init(operation: "series.analyze", arguments: [
            "expression": .string("1/2^n"), "from": .number(0), "maximumTerms": .number(3)]))
            .decode(SeriesAnalysisResult.self)
        let engine = MathEngine()
        XCTAssertEqual(result.partialSum, try engine.evaluate("7/4"))
        XCTAssertEqual(try engine.evaluate(XCTUnwrap(result.exactSum)), .integer(2))
        XCTAssertEqual(result.convergence, .absolute)
        XCTAssertEqual(result.termsSummed, 3)
        XCTAssertEqual(result.evaluations, 3)
        XCTAssertEqual(result.lastIndex, 2)
        XCTAssertFalse(result.toleranceCertified)
        XCTAssertEqual(result.stopReason, .termBudget)
    }

    func testTransportDoesNotRoundIndexOrBudgetInputsIntoValidIntegers() throws {
        for (key, value) in [("from", 0.5), ("maximumTerms", 3.5), ("maximumTerms", 0),
                             ("maximumExactDigits", 15), ("observationWindow", 257)] {
            XCTAssertThrowsError(try service.execute(.init(operation: "series.analyze", arguments: [
                "expression": .string("1/2^n"), key: .number(value)])), "Invalid \(key) was accepted")
        }
    }
}
