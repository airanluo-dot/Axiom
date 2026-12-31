import Foundation
import XCTest
@testable import AxiomMath

final class SturmZeroRootSolveTests: XCTestCase {
    private let positive = "(x^4+x+1)"

    func testPositiveIrreducibleFactorsHaveProvenEmptyRealZeroSets() throws {
        let engine = MathEngine()
        // x^4+x+1 = (x^2-1/2)^2+(x+1/2)^2+1/2.
        // Reflection, translation, nonzero rational content and multiplicity
        // preserve the empty zero set; these are not finite-sample proofs.
        for source in [
            "x^4+x+1=0", "-(x^4+x+1)=0", "(7/13)*(x^4+x+1)=0",
            "(x-3)^4+(x-3)+1=0", "x^4-x+1=0",
            "(x^4+x+1)*(x^4-x+1)=0", "(x^4+x+1)^3=0"
        ] {
            let result = try engine.solve(source, interval: -4...6)
            XCTAssertEqual(result.status, .none, source)
            XCTAssertTrue(result.isComplete, source)
            XCTAssertTrue(result.roots.isEmpty, source)
            XCTAssertTrue(result.exactRoots.isEmpty, source)
        }
    }

    func testOriginalRationalAndIrrationalDomainExclusionsRemainAttached() throws {
        let engine = MathEngine()
        for source in ["\(positive)/(x-1)=0", "((x-1)*\(positive))/(x-1)=0"] {
            let result = try engine.solve(source, interval: -2...2)
            XCTAssertEqual(result.status, .none, source)
            XCTAssertTrue(result.isComplete, source)
            XCTAssertEqual(result.excludedPoints, [1], source)
            XCTAssertEqual(result.exactExcludedPoints, ["1"], source)
            XCTAssertEqual(result.exclusionsAreComplete, true, source)
        }
        let irrational = try engine.solve("\(positive)/(x^2-2)=0", interval: -2...2)
        XCTAssertEqual(irrational.status, .none)
        XCTAssertTrue(irrational.isComplete)
        XCTAssertEqual(irrational.exclusionsAreComplete, true)
        XCTAssertEqual(irrational.excludedPoints.count, 2)
        XCTAssertEqual(irrational.exactExcludedPoints?.count, 2)
        if irrational.excludedPoints.count == 2 {
            XCTAssertEqual(irrational.excludedPoints[0], -Double(2).squareRoot(), accuracy: 1e-14)
            XCTAssertEqual(irrational.excludedPoints[1], Double(2).squareRoot(), accuracy: 1e-14)
        }
        let emptyDomain = try engine.solve("\(positive)/(x-x)=0")
        XCTAssertEqual(emptyDomain.status, .none)
        XCTAssertTrue(emptyDomain.isComplete)
        XCTAssertTrue(emptyDomain.roots.isEmpty)
        XCTAssertTrue(emptyDomain.method.contains("original"))
    }

    func testOtherFactorRootsAndClosedIntervalEndpointsStayComplete() throws {
        let engine = MathEngine()
        let rational = try engine.solve("\(positive)*(3*x-1)=0", interval: -2...2)
        XCTAssertEqual(rational.status, .finite)
        XCTAssertTrue(rational.isComplete)
        XCTAssertEqual(rational.exactRoots, ["1/3"])
        XCTAssertEqual(rational.roots.count, 1)
        if let coordinate = rational.roots.first { XCTAssertEqual(coordinate, 1.0 / 3, accuracy: 1e-15) }
        let quadratic = try engine.solve("\(positive)*(x^2-2)=0", interval: -2...2)
        XCTAssertTrue(quadratic.isComplete)
        XCTAssertEqual(quadratic.roots.count, 2)
        XCTAssertEqual(quadratic.exactRoots.count, 2)
        if quadratic.roots.count == 2 {
            XCTAssertEqual(quadratic.roots[0], -Double(2).squareRoot(), accuracy: 1e-14)
            XCTAssertEqual(quadratic.roots[1], Double(2).squareRoot(), accuracy: 1e-14)
        }
        let outside = try engine.solve("\(positive)*(x-1)=0", interval: 2...3)
        XCTAssertEqual(outside.status, .none)
        XCTAssertTrue(outside.isComplete)
        let endpoint = try engine.solve("\(positive)*(x+2)=0", interval: -2...2)
        XCTAssertTrue(endpoint.isComplete)
        XCTAssertEqual(endpoint.roots, [-2])
        XCTAssertEqual(endpoint.exactRoots, ["-2"])
    }

    func testPositiveRootCountsAndFactorsBeyondTheNarrowABIStayUnresolved() throws {
        let engine = MathEngine()
        for source in ["x^3-x-1=0", "x^4-2=0", "\(positive)*(x^3-x-1)=0"] {
            let result = try engine.solve(source, interval: -2...2)
            XCTAssertEqual(result.status, .finite, source)
            XCTAssertFalse(result.isComplete, source)
            XCTAssertTrue(result.exactRoots.isEmpty, source)
            XCTAssertEqual(result.roots.count, source == "x^4-2=0" ? 2 : 1, source)
        }
        // (x^3+1/2)^2+3/4 is positive, but degree six is outside
        // the existing degree<=4 root-count ABI. No unsupported proof is claimed.
        let higher = try engine.solve("x^6+x^3+1=0", interval: -2...2)
        XCTAssertEqual(higher.status, .undetermined)
        XCTAssertFalse(higher.isComplete)
        XCTAssertTrue(higher.roots.isEmpty)
    }

    func testLearningUsesTheActualEmptyFactorProofAndKeepsUnresolvedSiblings() throws {
        let engine = MathEngine()
        let empty = try engine.explainSolve("\(positive)=0", interval: -2...2)
        XCTAssertEqual(empty.solution.status, .none)
        XCTAssertTrue(empty.solution.isComplete)
        XCTAssertEqual(empty.steps.filter { $0.rule == "native-sturm-no-real-roots" }.count, 1)
        XCTAssertFalse(empty.steps.contains { $0.rule == "unresolved-polynomial-remainder" })
        let mixed = try engine.explainSolve("\(positive)*(x^3-x-1)=0", interval: -2...2)
        XCTAssertFalse(mixed.solution.isComplete)
        XCTAssertEqual(mixed.steps.filter { $0.rule == "native-sturm-no-real-roots" }.count, 1)
        XCTAssertEqual(mixed.steps.filter { $0.rule == "unresolved-polynomial-remainder" }.count, 1)
        XCTAssertTrue(try XCTUnwrap(mixed.steps.last).result.contains("completeness not established"))
    }

    func testNativeInputBudgetIsNotConvertedToAnEmptySolution() throws {
        let coefficient = try BigInteger(2).power(5000).description
        XCTAssertThrowsError(try MathEngine().solve("\(coefficient)*x^4+x+1=0", interval: -2...2)) { error in
            guard case MathError.resourceLimit = error else {
                return XCTFail("Expected the existing native coefficient budget, got \(error)")
            }
        }
    }

    func testCancellationPropagatesBeforeAnyEmptyFactorProof() async throws {
        let task = Task { () throws -> EquationSolution in
            withUnsafeCurrentTask { $0?.cancel() }
            return try MathEngine().solve("x^4+x+1=0", interval: -2...2)
        }
        do {
            _ = try await task.value
            XCTFail("A cancelled solve returned a mathematical classification")
        } catch is CancellationError {
            // The shared cancellation contract is unchanged.
        }
    }
}
