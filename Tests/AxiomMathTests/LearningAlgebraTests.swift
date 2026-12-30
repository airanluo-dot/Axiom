import XCTest
@testable import AxiomMath

final class LearningAlgebraTests: XCTestCase {
    func testLinearAndQuadraticDerivationsAgreeWithTheSameSolver() throws {
        let engine = MathEngine()
        let linear = try engine.explainSolve("3*x+1=2")
        XCTAssertEqual(linear.solution.exactRoots, ["1/3"])
        XCTAssertTrue(linear.steps.contains { $0.rule == "divide-nonzero-coefficient" })
        let quadratic = try engine.explainSolve("x^2-2*x-35=0")
        XCTAssertEqual(quadratic.solution.roots.sorted(), [-5, 7])
        XCTAssertTrue(quadratic.steps.contains { $0.rule == "complete-square" })
        XCTAssertTrue(quadratic.steps.allSatisfy { !$0.explanationChinese.isEmpty && !$0.explanationEnglish.isEmpty })
        XCTAssertEqual(try engine.explainSolve("x^2+1=0").solution.status, .none)
        XCTAssertEqual(try engine.explainSolve("x=x").solution.status, .identity)
    }
    func testDerivedRootsRetainOriginalExcludedPointsAndInterval() throws {
        let engine = MathEngine()
        let result = try engine.explainSolve("(1/x)^0*(x-1)=0", interval: 2...10)
        XCTAssertEqual(result.solution.status, .none)
        XCTAssertTrue(result.domainNotes.contains { $0.contains("x") })
        XCTAssertThrowsError(try engine.explainSolve("sin(x)=0"))
    }
    func testExpansionAndFactorStepsAreRealAlgebraicIdentities() throws {
        let engine = MathEngine()
        let factor = try engine.explainAlgebra("x^2-2*x-35", operation: "factor")
        XCTAssertEqual(factor.steps.count, 2)
        for step in factor.steps {
            for x in [-8.0, -1, 0, 2, 10] {
                XCTAssertEqual(try engine.evaluateReal(step.expression, variables: ["x": x]), try engine.evaluateReal(step.result, variables: ["x": x]), accuracy: 1e-12)
            }
        }
        let expanded = try engine.explainAlgebra("(x+2)*(x-3)", operation: "expand")
        XCTAssertTrue(expanded.steps.contains { $0.rule == "distributive-law" })
        XCTAssertEqual(try engine.evaluateReal(expanded.result, variables: ["x": 5]), 14, accuracy: 1e-12)
    }
}
