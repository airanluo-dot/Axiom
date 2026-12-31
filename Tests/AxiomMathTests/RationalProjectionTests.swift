import Foundation
import XCTest
@testable import AxiomMath

final class RationalProjectionTests: XCTestCase {
    private struct Reference: Decodable {
        let id: String
        let operation: String
        let numerator: String
        let denominator: String
        let degrees: Bool
        let expectedHex: String
    }
    private struct Fixture: Decodable { let nativeCases: [Reference] }

    func testFixedExactSourceReferencesMatchAllBinary64Bits() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf:
            root.appendingPathComponent("Tests/Fixtures/rational-projection-reference.json")))
        XCTAssertEqual(fixture.nativeCases.count, 36)
        for item in fixture.nativeCases {
            let source = try Rational(BigInteger(item.numerator), BigInteger(item.denominator))
            let expected = try XCTUnwrap(Double(item.expectedHex), item.id)
            let actual = try source.elementaryBinary64(item.operation, degrees: item.degrees)
            XCTAssertEqual(actual.bitPattern, expected.bitPattern, item.id)
        }
    }

    func testGeneralEntryPreservesExistingLargeRatiosAndLocalABIBudget() throws {
        let n = try BigInteger(10).power(5000)
        let source = try Rational(n + .one, n + BigInteger(3))
        XCTAssertEqual(try source.binary64(), 1)
        XCTAssertEqual(try MathValue.exact(source).requireReal(), 1)
        XCTAssertThrowsError(try source.roundedBinary64()) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
        let q = try Rational(decimal: "0.9999999999999999")
        XCTAssertEqual(try q.binary64(), Double(1).nextDown)
        XCTAssertEqual(try MathValue.exact(q).projectedReal(), Double(1).nextDown)
        XCTAssertEqual(try MathValue.exact(q).projectedComplex(), ComplexNumber(real: Double(1).nextDown))
    }

    func testRangePolicyKeepsRepresentableSubnormalsAndRejectsGenuineLoss() throws {
        let engine = MathEngine()
        let large = try engine.evaluate("complex(1e1000/(9e691+1),0)")
        let small = try engine.evaluate("complex((9e691+1)/1e1015,0)")
        XCTAssertEqual(large.complexValue?.real, Double("0x1.3c747785b50b2p+1023"))
        XCTAssertEqual(small.complexValue?.real, 2 * Double.leastNonzeroMagnitude)
        for (source, code) in [("complex(1e-400,0)","resource_limit"),
                               ("complex(1e400,0)","non_real_result"),
                               ("ln(1+1e-400)","resource_limit")] {
            XCTAssertThrowsError(try engine.evaluate(source)) { error in
                XCTAssertEqual((error as? MathError)?.code, code, source)
            }
        }
        let negativeTiny = try Rational(decimal: "-1e-400").binary64()
        XCTAssertEqual(negativeTiny, 0)
        XCTAssertEqual(negativeTiny.sign, .minus)
    }

    func testMixedArithmeticUsesOneProjectionAndRetainsExplicitComplexZeros() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("0.9999999999999999-cos(0)"), .real(Double(1).nextDown - 1))
        let value = try engine.evaluate("0.9999999999999999+complex(0,-sin(0))")
        guard case .complex(let z) = value else { return XCTFail("Explicit complex type must survive") }
        XCTAssertEqual(z.real, Double(1).nextDown)
        XCTAssertEqual(z.imaginary, 0)
        XCTAssertEqual(z.imaginary.sign, .minus)
        let cut = try engine.evaluate("ln(complex(-1,-sin(0)))")
        XCTAssertEqual(cut.complexValue?.imaginary, -Double.pi)
        XCTAssertEqual(try engine.evaluate("0.9999999999999999+1e-16"), .integer(1))
        XCTAssertEqual(try engine.evaluate("0.9999999999999999=cos(0)"), .boolean(false))
        XCTAssertEqual(try engine.evaluate("0.9999999999999999<cos(0)"), .boolean(true))
    }

    func testExactDomainAndIndexDecisionsPrecedeProjection() throws {
        let engine = MathEngine()
        for source in ["acos(1+1e-30)","asin(-1-1e-30)","acosh(1-1e-30)","atanh(1)",
                       "at([10,20],1+1e-30)","at([10,20],0.9999999999999999)","ncr(2+1e-30,1)"] {
            XCTAssertThrowsError(try engine.evaluate(source)) { error in
                XCTAssertEqual((error as? MathError)?.code, "domain_error", source)
            }
        }
        XCTAssertEqual(try engine.evaluate("at([10,20],1)"), .integer(10))
        XCTAssertEqual(try engine.evaluate("floor(0.9999999999999999)"), .integer(0))
        guard case .real = try engine.evaluate("factorial(0.9999999999999999)") else {
            return XCTFail("A noninteger factorial must not become an exact integer computation")
        }
    }

    func testWholeFunctionsPreserveNearOneInformationAndSquareRootRounding() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("sqrt(9007199254740993/9007199254740994)"), .real(1))
        XCTAssertEqual(try engine.evaluate("sqrt(4/9)"), .exact(try Rational(2,3)))
        XCTAssertEqual(try engine.evaluate("sqrt(-4)"), .complex(ComplexNumber(real: 0, imaginary: 2)))
        let below = try Rational(decimal: "0.9999999999999999")
        for operation in ["ln","log2","log10","acos","atanh"] {
            let value = try engine.evaluate("\(operation)(0.9999999999999999)").requireReal()
            XCTAssertNotEqual(value, 0, operation)
        }
        XCTAssertEqual(try engine.evaluate("arccos(0.9999999999999999)"), try engine.evaluate("acos(0.9999999999999999)"))
        XCTAssertEqual(try MathEngine(angleMode: .degrees).evaluate("acos(-1)"), .real(180))
        let negativeLog = try engine.evaluate("ln(-0.9999999999999999)")
        XCTAssertEqual(negativeLog.complexValue?.real, try below.elementaryBinary64("log"))
        XCTAssertEqual(negativeLog.complexValue?.imaginary, Double.pi)
    }

    func testRootDegreeSourceAndUnrepresentablePrincipalBranchStayExplicit() throws {
        let engine = MathEngine()
        let principal = try engine.evaluate("nthroot(-8,3+1e-30)")
        guard case .complex(let z) = principal else { return XCTFail("A noninteger degree needs the principal complex root") }
        XCTAssertEqual(z.real, 1, accuracy: 2 * Double.ulpOfOne)
        XCTAssertEqual(z.imaginary, sqrt(3), accuracy: 2 * Double.ulpOfOne)
        XCTAssertEqual(try engine.evaluate("nthroot(-8,3)"), .real(-2))
        for source in ["(-1)^(1+1e-30)","nthroot(-1,1+1e-30)"] {
            XCTAssertThrowsError(try engine.evaluate(source)) { error in
                XCTAssertEqual((error as? MathError)?.code, "resource_limit")
            }
        }
        var overridden = MathEngine()
        try overridden.define(name: "acos", parameters: ["x"], expression: "x+1")
        try overridden.define(name: "nthroot", parameters: ["x","n"], expression: "x+n")
        XCTAssertEqual(try overridden.evaluate("acos(2)"), .integer(3))
        XCTAssertEqual(try overridden.evaluate("nthroot(-8,3)"), .integer(-5))
        XCTAssertEqual(try overridden.evaluate("builtin(nthroot,-8,3)"), .real(-2))
    }

    func testSolverCoordinatesUseCorrectProjectionWithoutChangingExactEvidence() throws {
        let solution = try MathEngine().solve("x=0.9999999999999999", interval: 0...2)
        XCTAssertEqual(solution.status, .finite)
        XCTAssertTrue(solution.isComplete)
        XCTAssertEqual(solution.exactRoots, ["9999999999999999/10000000000000000"])
        XCTAssertEqual(solution.roots, [Double(1).nextDown])
    }

    func testPrecisionBudgetExhaustionRemainsAnError() throws {
        let source = Rational(1) + (try Rational(decimal: "1e-300"))
        XCTAssertThrowsError(try source.elementaryBinary64("log", maximumPrecision: 128)) { error in
            XCTAssertEqual((error as? MathError)?.code, "non_convergence")
        }
        XCTAssertThrowsError(try Rational(-1).binary64(squareRoot: true)) { error in
            XCTAssertEqual((error as? MathError)?.code, "domain_error")
        }
    }
}

@MainActor
final class RationalProjectionCancellationTests: XCTestCase {
    func testCancelledGeneralConversionsDoNotFallbackToApproximateValues() async {
        let outcomes = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            var outcomes: [Bool] = []
            for operation in ["identity","sqrt","log","acos"] {
                do { _ = try Rational(1).elementaryBinary64(operation); outcomes.append(false) }
                catch is CancellationError { outcomes.append(true) }
                catch { outcomes.append(false) }
            }
            return outcomes
        }.value
        XCTAssertEqual(outcomes, [true,true,true,true])
    }
}
