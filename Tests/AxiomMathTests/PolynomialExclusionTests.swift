import Foundation
import XCTest
@testable import AxiomMath

final class PolynomialExclusionTests: XCTestCase {
    private let engine = MathEngine()

    func testNearbyRationalExclusionsFollowAlgebraicIdentityAndNotTolerance() throws {
        let original = "((x-1)*(x-1.000000001))^0=1"
        for tolerance in [1e-3, 1e-9, 1e-14] {
            for equation in [original, "(x-1)/(x-1)=(x-1.000000001)/(x-1.000000001)",
                             "((x-1)^2*(x-1.000000001)^4)^0*(2*x-2)^0=1"] {
                let result = try engine.solve(equation, interval: 0...2, tolerance: tolerance)
                XCTAssertEqual(result.status, .identity)
                XCTAssertTrue(result.isComplete)
                XCTAssertEqual(result.exclusionsAreComplete, true)
                XCTAssertEqual(result.excludedPoints, [1, 1.000000001])
                XCTAssertEqual(result.exactExcludedPoints, ["1", "1000000001/1000000000"])
            }
        }
        let derivation = try engine.explainSolve(original, interval: 0...2)
        XCTAssertEqual(derivation.solution, try engine.solve(original, interval: 0...2))
    }

    func testFactoredDenominatorUsesOriginalBinary64Endpoints() throws {
        let form = "(x-0.1)*(x^2+1)"
        let decimal = try Rational(1, 10)
        XCTAssertLessThan(decimal, try Rational(exactBinary64: 0.1))
        for source in ["(\(form))^0=1", "1/(\(form))=0", "(\(form))^(-1)=0"] {
            let outside = try engine.solve(source, interval: 0.1...1)
            XCTAssertTrue(outside.isComplete)
            XCTAssertTrue(outside.excludedPoints.isEmpty)
            XCTAssertEqual(outside.exactExcludedPoints, [])
            let inside = try engine.solve(source, interval: 0.1.nextDown...0.1)
            XCTAssertTrue(inside.isComplete)
            XCTAssertEqual(inside.excludedPoints, [0.1])
            XCTAssertEqual(inside.exactExcludedPoints, ["1/10"])
        }
        let bound = 1.414213562373095
        let equation = "((x^2-2)*(x^2+1))^0=1"
        XCTAssertTrue(try engine.solve(equation, interval: 0...bound).excludedPoints.isEmpty)
        XCTAssertEqual(try engine.solve(equation, interval: bound...bound.nextUp).excludedPoints, [sqrt(2)])
        XCTAssertTrue(try engine.solve(equation, interval: bound.nextUp...2).excludedPoints.isEmpty)
    }

    func testRationalAndIrrationalExclusionsCanShareAProjectedCoordinate() throws {
        let source = "((x-1)*(x-1.00000000000000000001)*((x-1)^2-2e-40))^0=1"
        let result = try engine.solve(source, interval: 0.5...1.5)
        XCTAssertEqual(result.excludedPoints, [1, 1, 1, 1])
        let exact = try XCTUnwrap(result.exactExcludedPoints)
        XCTAssertEqual(Set(exact).count, 4)
        XCTAssertEqual(exact.filter { $0.contains("builtin(sqrt,") }.count, 2)
        XCTAssertTrue(exact.contains("1"))
        XCTAssertTrue(exact.contains("100000000000000000001/100000000000000000000"))
        let left = try engine.solve(source, interval: 0.5...1)
        let right = try engine.solve(source, interval: 1...1.5)
        XCTAssertEqual(left.excludedPoints, [1, 1])
        XCTAssertEqual(right.excludedPoints, [1, 1, 1])
        XCTAssertEqual(Set(try XCTUnwrap(left.exactExcludedPoints)).intersection(try XCTUnwrap(right.exactExcludedPoints)), ["1"])
        let allowed = try engine.solve("(x-1)/(x-1.00000000000000000001)=0", interval: 0...2)
        XCTAssertEqual(allowed.exactRoots, ["1"])
        XCTAssertEqual(allowed.excludedPoints, [1])
        XCTAssertEqual(allowed.exactExcludedPoints, ["100000000000000000001/100000000000000000000"])
    }

    func testRepeatedAndProportionalQuadraticsShareOnlyTheSameExactExclusions() throws {
        let result = try engine.solve("((x^2-2)*(x^2-2.000000001))^0*(4-2*x^2)^0=1", interval: -2...2)
        // 200-digit Decimal sqrt of the exact input. Pre-rounding 2.000000001
        // to binary64 before sqrt would put the answer one ULP too high.
        let a = sqrt(2.0), b = 1.4142135627266483
        XCTAssertEqual(result.excludedPoints, [-b, -a, a, b])
        XCTAssertEqual(Set(try XCTUnwrap(result.exactExcludedPoints)).count, 4)
        XCTAssertEqual(result.exclusionsAreComplete, true)
        let aliases = try engine.solve("(x^2-2)^0*(x^2-2-1e-50)^0=1", interval: -2...2)
        XCTAssertEqual(aliases.excludedPoints, [-a, -a, a, a])
        XCTAssertEqual(Set(try XCTUnwrap(aliases.exactExcludedPoints)).count, 4)
    }

    func testUnresolvedExclusionsStaySeparateFromAcceptedSolutionCompleteness() throws {
        let source = "((x^3-x-1)*(x-1))^0=1"
        let identity = try engine.solve(source, interval: -2...2)
        XCTAssertEqual(identity.status, .identity)
        XCTAssertFalse(identity.isComplete)
        XCTAssertEqual(identity.exclusionsAreComplete, false)
        XCTAssertEqual(identity.exactExcludedPoints, ["1"])
        XCTAssertEqual(identity.excludedPoints.count, 2)
        XCTAssertEqual(try XCTUnwrap(identity.excludedPoints.last), 1.324717957244746, accuracy: 1e-12)
        XCTAssertTrue(identity.notes.contains { $0.contains("Higher-degree") })
        let outside = try engine.solve(source, interval: 2...3)
        XCTAssertTrue(outside.excludedPoints.isEmpty)
        XCTAssertFalse(outside.isComplete)
        let none = try engine.solve("1/(x^3-x-1)=0", interval: -2...2)
        XCTAssertEqual(none.status, .none)
        XCTAssertTrue(none.isComplete)
        XCTAssertEqual(none.exclusionsAreComplete, false)
        let empty = try engine.solve("(x^4+x+1)^0=1", interval: -2...2)
        XCTAssertTrue(empty.isComplete)
        XCTAssertEqual(empty.exclusionsAreComplete, true)
        XCTAssertTrue(empty.excludedPoints.isEmpty)
    }

    func testOnlyUnconditionalRestrictionsAreAppliedToTheOuterVariable() throws {
        for source in ["if(true,x,1/(x-1))=1", "if(false,1/(x-1),x)=1",
                       "if(x=1,1,1/(x-1))=1", "with(1/(x-1),x,2)+x=2",
                       "sum(1/(x-1),x,2,3)+x=5/2"] {
            let result = try engine.solve(source, interval: 0...2)
            XCTAssertTrue(result.excludedPoints.isEmpty, source)
            XCTAssertEqual(result.exclusionsAreComplete, false, source)
        }
        let selected = try engine.solve("if(true,1/(x-1),0)=1", interval: 0...3)
        XCTAssertEqual(selected.excludedPoints, [1])
        var custom = engine
        try custom.define(name: "f", parameters: ["u"], expression: "2")
        let eager = try custom.solve("f(1/(x-1))+x=3", interval: 0...2)
        XCTAssertEqual(eager.excludedPoints, [1])
    }

    func testExactProjectionAndDuplicateHoleCoordinatesRoundTrip() throws {
        let result = try engine.solve("x=0.9999999999999999", interval: 0...1)
        XCTAssertEqual(result.roots, [Double(1).nextDown])
        let hole = try XCTUnwrap(engine.analyzeRationalGraph("(x-0.9999999999999999)^0"))
        XCTAssertEqual(hole.holes.map(\.x), [Double(1).nextDown])
        XCTAssertEqual(hole.holes.first?.exactX, "9999999999999999/10000000000000000")
        let many = try XCTUnwrap(engine.analyzeRationalGraph("((x-1)*((x-1)^2-2e-40))^0", interval: 0.5...1.5))
        XCTAssertEqual(many.holes.map(\.x), [1, 1, 1])
        XCTAssertEqual(many.holes.compactMap(\.exactX), ["1"])
        let encoded = try JSONEncoder().encode(result)
        XCTAssertEqual(try JSONDecoder().decode(EquationSolution.self, from: encoded), result)
        let old = Data(#"{"status":"identity","roots":[],"exactRoots":[],"excludedPoints":[1],"method":"original","notes":[],"isComplete":true}"#.utf8)
        let decoded = try JSONDecoder().decode(EquationSolution.self, from: old)
        XCTAssertEqual(decoded.excludedPoints, [1])
        XCTAssertNil(decoded.exactExcludedPoints)
        XCTAssertNil(decoded.exclusionsAreComplete)
    }

    func testUnderflowRemainsAnErrorForInRangeExclusionsOnly() throws {
        XCTAssertThrowsError(try engine.solve("(x-1e-400)^0=1", interval: 0...1)) { error in
            guard case MathError.resourceLimit = error else { return XCTFail("Expected binary64 range error, received \(error)") }
        }
        let outside = try engine.solve("(x-1e-400)^0=1", interval: 1...2)
        XCTAssertTrue(outside.isComplete)
        XCTAssertTrue(outside.excludedPoints.isEmpty)
    }
}
