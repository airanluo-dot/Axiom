import Foundation
import XCTest
import AxiomMath
import AxiomDocument
import AxiomNumerics
@testable import AxiomAutomation

final class InlineRegressionTests: XCTestCase {
    let source = "[0.8,1.1,3,3.2,5.4,7.1,5.9,8.6]~b+m*[-2,-1,0,1,2,3,4,5]+c*[1,0,2,-1,1,3,-2,2]"

    func testInlineAffineFitAndCoefficientInferenceUseOriginalData() throws {
        var engine = MathEngine(); NumericalFunctionBridge.install(into: &engine)
        let fit = try engine.regression(source, parameters: ["b", "m", "c"])
        XCTAssertTrue(fit.isPublishable)
        XCTAssertEqual(fit.estimates[0], 2.4218215158924212, accuracy: 3e-13)
        XCTAssertEqual(fit.estimates[1], 1.0982273838630812, accuracy: 3e-13)
        XCTAssertEqual(fit.estimates[2], 0.42444987775061094, accuracy: 3e-13)
        for (name, value) in try fit.parameterBindings() { engine.setVariable(name: name, value: value) }
        XCTAssertEqual(try engine.evaluateReal("ttest(c).p"), 0.0007438094303188424, accuracy: 3e-14)
        let alias = try engine.evaluate("m")
        engine.setVariable(name: "alias", value: alias)
        XCTAssertEqual(try engine.evaluateReal("ttest(alias).dof"), 5)
        XCTAssertNil(try engine.evaluate("m+1").regressionParameterValue)
        XCTAssertThrowsError(try engine.evaluate("ttest(m+1)"))
        engine.setVariable(name: "m", value: .real(1.0982273838630812))
        XCTAssertThrowsError(try engine.evaluate("ttest(m)"))
    }

    func testDocumentFitPublishesAtomicallyAcrossOutOfOrderDependencies() throws {
        let downstream = MathBlock(source: "forecast=m*10+b")
        let inference = MathBlock(source: "ttest(m).p")
        let fitBlock = MathBlock(source: "y1~m*x1+b")
        let document = WorkspaceDocument(blocks: [downstream, inference, fitBlock,
            MathBlock(source: "y1=[1,2.2,2.9,4.2,5.1]"), MathBlock(source: "x1=[0,1,2,3,4]")])
        let engine = try WorkspaceEvaluator.makeEngine(document).0
        let reference = try Statistics.linearRegressionAnalysis(x: [0,1,2,3,4], y: [1,2.2,2.9,4.2,5.1])
        XCTAssertEqual(try engine.evaluateReal("forecast"), reference.fit.coefficients[0] + 10 * reference.fit.coefficients[1], accuracy: 2e-13)
        XCTAssertNotNil(try engine.evaluate("m").regressionParameterValue)
        let shared = try Statistics.regressionSlopeTest(x: [0,1,2,3,4], y: [1,2.2,2.9,4.2,5.1])
        XCTAssertEqual(try engine.evaluateReal("ttest(m).p"), shared.pValue, accuracy: 1e-15)
        var duplicate = document
        duplicate.blocks.append(MathBlock(source: "y1~m*x1+b"))
        XCTAssertThrowsError(try WorkspaceEvaluator.makeEngine(duplicate))
    }

    func testMachineRouteReturnsTheSameStructuredFit() throws {
        let service = AutomationService()
        let value = try service.execute(.init(operation: "regression.fit", arguments: [
            "expression": .string(source), "parameters": .array(["b","m","c"].map(JSONValue.string))]))
        let fit = try value.decode(MathRegressionFit.self)
        XCTAssertEqual(fit.sampleCount, 8); XCTAssertEqual(fit.degreesOfFreedom, 5)
        XCTAssertEqual(fit.specification.observed, [0.8,1.1,3,3.2,5.4,7.1,5.9,8.6])
        XCTAssertEqual(fit.rank, 3)
        XCTAssertTrue(ToolRegistry.tools.contains { $0.name == "regression.fit" })
        XCTAssertEqual(try JSONDecoder().decode(MathRegressionFit.self, from: JSONEncoder().encode(fit)), fit)
    }

    func testNonlinearLocalFitDoesNotInventOrdinaryLeastSquaresUncertainty() throws {
        var engine = MathEngine(); NumericalFunctionBridge.install(into: &engine)
        let y = (0..<5).map { 2 * exp(0.6 * Double($0)) }
        let observations = y.map { String($0) }.joined(separator: ",")
        let fit = try engine.regression("[\(observations)]~a*exp(b*[0,1,2,3,4])", parameters: ["a","b"], initial: ["a": 1.5,"b": 0.4])
        XCTAssertTrue(fit.isPublishable)
        XCTAssertEqual(fit.estimates[0], 2, accuracy: 2e-6)
        XCTAssertEqual(fit.estimates[1], 0.6, accuracy: 2e-7)
        XCTAssertNil(fit.specification.design)
        XCTAssertTrue(fit.standardErrors.allSatisfy { $0 == nil })
        for (name, value) in try fit.parameterBindings() { engine.setVariable(name: name, value: value) }
        XCTAssertThrowsError(try engine.evaluate("ttest(a)"))
    }

    func testCoefficientInferenceRejectsAnEditedCachedEstimate() throws {
        var engine = MathEngine(); NumericalFunctionBridge.install(into: &engine)
        let fit = try engine.regression(source, parameters: ["b", "m", "c"])
        var estimates = fit.estimates; estimates[1] += 1
        let edited = try MathRegressionFit(specification: fit.specification, estimates: estimates,
            predicted: fit.predicted, residuals: fit.residuals, sumSquaredErrors: fit.sumSquaredErrors,
            rSquared: fit.rSquared, residualStandardError: fit.residualStandardError, standardErrors: fit.standardErrors,
            rank: fit.rank, iterations: fit.iterations, converged: true, method: fit.method)
        engine.setVariable(name: "edited", value: .regressionParameter(try MathRegressionParameter(fit: edited, index: 1)))
        XCTAssertThrowsError(try engine.evaluate("ttest(edited)"))
    }
}
