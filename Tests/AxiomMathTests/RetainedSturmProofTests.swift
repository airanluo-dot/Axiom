import XCTest
@testable import AxiomMath

final class RetainedSturmProofTests: XCTestCase {
    func testMultipleEmptyFactorsDoNotEraseEarlierOrPendingBranches() throws {
        let derivation = try MathEngine().explainSolve("(x-3)*(x^4+x+1)*(x^4-x+1)*(x^2-2)=0", interval: -4...4)
        XCTAssertEqual(derivation.solution.status, .finite)
        XCTAssertTrue(derivation.solution.isComplete)
        XCTAssertEqual(derivation.solution.exactRoots.count, 3)
        XCTAssertEqual(derivation.solution.roots, [-sqrt(2), sqrt(2), 3])
        let proofs = derivation.steps.filter { $0.rule == "native-sturm-no-real-roots" }
        XCTAssertEqual(proofs.count, 2)
        for step in proofs {
            XCTAssertTrue(step.result.contains("x = 3"))
            XCTAssertTrue(step.result.contains("2"))
            XCTAssertFalse(step.result.contains("No real candidates"))
        }
        XCTAssertTrue(derivation.solution.notes.contains { $0.contains("Sturm counts: 2.") })
    }

    func testDomainCancellationDoesNotCreateAFactorProofForTheNumerator() throws {
        let derivation = try MathEngine().explainSolve("((x^4+x+1)*(x-3))/(x^4+x+1)=0")
        XCTAssertTrue(derivation.solution.isComplete)
        XCTAssertEqual(derivation.solution.exactRoots, ["3"])
        XCTAssertFalse(derivation.steps.contains { $0.rule == "native-sturm-no-real-roots" })
        XCTAssertTrue(derivation.solution.excludedPoints.isEmpty)
        XCTAssertEqual(derivation.solution.exclusionsAreComplete, true)
    }
}
