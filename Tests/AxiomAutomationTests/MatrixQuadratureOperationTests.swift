import Foundation
import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class MatrixQuadratureOperationTests: XCTestCase {
    private let service = AutomationService()

    func testDocumentFormulaAndStructuredIntegralShareExactSourceAndOneMatrixBudget() throws {
        let formula = MathBlock(source: "integral(θ*A,θ,0,1)")
        let definition = MathBlock(source: "A=matrix([[1/3,-2],[3,4]])")
        let document = WorkspaceDocument(blocks: [formula, definition])
        let before = try DocumentCodec.encode(document)
        let arguments: [String: JSONValue] = [
            "document": try .from(document), "variable": .string("θ"), "expression": .string("θ*A"),
            "lower": .number(0), "upper": .number(1), "maximumEvaluations": .number(165)
        ]
        let output = try service.execute(.init(operation: "integrate", arguments: arguments))
        let report = try output.decode(MatrixIntegralResult.self)
        XCTAssertEqual(report.kind, "matrix")
        XCTAssertEqual(report.expression, "θ*A")
        XCTAssertEqual(report.variable, "θ")
        XCTAssertEqual(report.evaluations, 165)
        XCTAssertEqual(report.entryEvaluations, 660)
        XCTAssertEqual(report.status, .converged)
        let typed = try XCTUnwrap(report.value)
        XCTAssertFalse(typed.isExact)
        let matrix = try typed.requireMatrix()
        XCTAssertEqual(try matrix[0, 0].requireReal(), 1.0/6, accuracy: 1e-13)
        XCTAssertEqual(try matrix[0, 1].requireReal(), -1, accuracy: 1e-13)
        XCTAssertEqual(try matrix[1, 0].requireReal(), 1.5, accuracy: 1e-13)
        XCTAssertEqual(try matrix[1, 1].requireReal(), 2, accuracy: 1e-13)
        let evaluated = WorkspaceEvaluator.evaluate(document)
        XCTAssertTrue(evaluated.diagnostics.isEmpty)
        XCTAssertEqual(evaluated.results[formula.id]?.value, typed)
        let direct = try service.execute(.init(operation: "evaluate", arguments: [
            "expression": .string(formula.source), "document": .from(document)
        ]))
        XCTAssertEqual(direct["value"], output["value"])
        XCTAssertEqual(try DocumentCodec.encode(document), before)
    }

    func testNumericalStopIsStructuredAndScalarWireContractIsUnchanged() throws {
        let descriptor = try XCTUnwrap(service.toolDescriptors.first { $0.name == "integrate" })
        XCTAssertEqual(descriptor.inputSchema["properties"]["maximumEvaluations"]["maximum"], .number(500_000))
        var args: [String: JSONValue] = ["expression": .string("matrix([[x,2*x]])"),
            "lower": .number(0), "upper": .number(1), "maximumEvaluations": .number(3)]
        let stopped = try service.execute(.init(operation: "integrate", arguments: args))
        let report = try stopped.decode(MatrixIntegralResult.self)
        XCTAssertFalse(report.converged)
        XCTAssertEqual(report.status, .evaluationBudgetExhausted)
        XCTAssertEqual(report.evaluations, 3)
        XCTAssertNil(stopped.objectValue?["value"])
        XCTAssertNil(stopped.objectValue?["estimatedError"])
        args["maximumEvaluations"] = .number(0)
        XCTAssertThrowsError(try service.execute(.init(operation: "integrate", arguments: args)))
        args.removeValue(forKey: "maximumEvaluations")
        args["expression"] = .string("x^2")
        let scalar = try service.execute(.init(operation: "integrate", arguments: args))
        let expected = try MathEngine().integrateNumerically("x^2", lower: 0, upper: 1)
        XCTAssertEqual(scalar, try .from(expected))
        let improper = try service.execute(.init(operation: "integrate.improper", arguments: args))
        XCTAssertTrue(try improper.decode(ImproperIntegralResult.self).converged)
    }

    func testAPlottedTraceUsesTheSameIntegralAcrossPositiveNegativeAndEmptyIntervals() throws {
        let output = try service.execute(.init(operation: "plot2d", arguments: [
            "expression": .string("y=trace(integral(matrix([[t,x],[x,2*t]]),t,0,x))"),
            "bounds": .object(["xMin": .number(-1), "xMax": .number(1), "yMin": .number(-1), "yMax": .number(2)]),
            "samples": .number(16)
        ]))
        let segments = try XCTUnwrap(output["curve"]["segments"].arrayValue)
        let points = try XCTUnwrap(segments.first?.arrayValue)
        XCTAssertEqual(segments.count, 1)
        XCTAssertGreaterThanOrEqual(points.count, 17)
        XCTAssertTrue(points.contains { $0["x"] == .number(0) })
        for point in points {
            let x = try XCTUnwrap(point["x"].numberValue), y = try XCTUnwrap(point["y"].numberValue)
            XCTAssertEqual(y, 1.5*x*x, accuracy: 1e-11)
        }
    }
}
