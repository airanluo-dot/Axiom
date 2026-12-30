import Foundation
import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class WorkspaceRegressionTests: XCTestCase {
    func testAssignedFitAndCoefficientAliasesResolveWithoutRefitting() throws {
        let fit = MathBlock(source: "R=y1~m*x1+b")
        let alias = MathBlock(source: "slope=m")
        let residuals = MathBlock(source: "R.residuals")
        let document = WorkspaceDocument(blocks: [alias, residuals, fit,
            MathBlock(source: "y1=[1,2.2,2.9,4.2,5.1]"), MathBlock(source: "x1=[0,1,2,3,4]")])
        let result = WorkspaceEvaluator.evaluate(document)
        XCTAssertTrue(result.diagnostics.isEmpty, result.diagnostics.joined(separator: "\n"))
        XCTAssertNil(result.results[fit.id]?.error)
        let typedFit = try XCTUnwrap(result.results[fit.id]?.value?.regressionValue)
        XCTAssertTrue(typedFit.isPublishable)
        XCTAssertNotNil(result.results[alias.id]?.value?.regressionParameterValue)
        XCTAssertEqual(result.results[residuals.id]?.value?.listValue?.count, 5)
        let engine = try WorkspaceEvaluator.makeEngine(document).0
        XCTAssertEqual(try engine.evaluateReal("ttest(slope).p"), try engine.evaluateReal("ttest(m).p"))
    }

    func testDecimalModeLoadsOnlyFitDependenciesAndLabelsCoefficientPrecision() throws {
        let fit = MathBlock(source: "y1~m*x1+b")
        let document = WorkspaceDocument(mode: .professional, blocks: [MathBlock(source: "huge=exp(1000)"),
            MathBlock(source: "forecast=m*10+b"), fit, MathBlock(source: "y1=[1,3,5]"), MathBlock(source: "x1=[0,1,2]")],
            settings: .init(precision: 40))
        let engine = try WorkspaceEvaluator.makeEngine(document, deferScalarDefinitions: true).0
        XCTAssertNil(engine.constants["huge"])
        XCTAssertNil(engine.constants["forecast"])
        XCTAssertNotNil(engine.constants["m"]?.regressionParameterValue)
        let precise = try engine.highPrecision("forecast", digits: 40, definitions: WorkspaceEvaluator.sourceDefinitions(document))
        XCTAssertTrue(precise.notes.contains { $0.contains("fitted coefficient") })
        XCTAssertEqual(try XCTUnwrap(Double(precise.decimal)), 21, accuracy: 1e-12)
        let structured = try WorkspaceEvaluator.structuredValue("matrix([[m,b]])", engine: engine, definitions: WorkspaceEvaluator.sourceDefinitions(document))
        XCTAssertNotNil(structured?.matrixValue)
    }

    func testCircularFitDataAndConflictingProducersNeverPublish() throws {
        let fit = MathBlock(source: "y1~m*x1+b")
        let document = WorkspaceDocument(blocks: [fit, MathBlock(source: "y1=[1,2,3]"), MathBlock(source: "x1=[m,m+1,m+2]")])
        let result = WorkspaceEvaluator.evaluate(document)
        XCTAssertNotNil(result.results[fit.id]?.error)
        XCTAssertNil(result.results[fit.id]?.value?.regressionValue)
        XCTAssertNil(result.variables["m"])
        XCTAssertNil(result.variables["b"])
        XCTAssertThrowsError(try WorkspaceEvaluator.makeEngine(document))
    }

    func testSharedSchedulingRetainsLazyBranchesAndExplicitWithBindings() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=if(true,1,b)"), MathBlock(source: "b=a+1"),
            MathBlock(source: "d=f(1) with c=2"), MathBlock(source: "c=d+5"), MathBlock(source: "f(t)=c+t")])
        let engine = try WorkspaceEvaluator.makeEngine(document).0
        XCTAssertEqual(try engine.evaluateReal("a"), 1)
        XCTAssertEqual(try engine.evaluateReal("b"), 2)
        XCTAssertEqual(try engine.evaluateReal("d"), 3)
        XCTAssertEqual(try engine.evaluateReal("c"), 8)
    }
}

private struct CancelledRegressionModule: MathFunctionModule {
    let identifier = "test.cancelled-regression"
    func install(into engine: inout MathEngine) throws {
        engine.registerRegressionBackend { _, _ in
            withUnsafeCurrentTask { $0?.cancel() }
            throw CancellationError()
        }
    }
}

@MainActor final class WorkspaceRegressionCancellationTests: XCTestCase {
    func testCancellationDuringFitEscapesTheWorkspaceDependencyLoop() async throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "delayed=m+sum(k^2,k,1,1000000000)"),
            MathBlock(source: "[1,2]~m*[0,1]")])
        let task = Task.detached { () throws -> Bool in
            _ = try WorkspaceEvaluator.makeEngine(document, mathModules: [CancelledRegressionModule()])
            return true
        }
        do {
            _ = try await task.value
            XCTFail("A cancelled fitting context must not continue with pending calculations")
        } catch is CancellationError {
            // A swallowed cancellation would become an AutomationError or
            // continue into the deliberately oversized dependent sequence.
        } catch { XCTFail("Expected CancellationError, received \(error)") }
    }
}
