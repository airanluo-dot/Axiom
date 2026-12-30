import Foundation
import XCTest
@testable import AxiomMath

final class SeriesAnalysisTests: XCTestCase {
    func testGeometricProofAndRemainderAreExactAcrossNonunitStart() throws {
        let engine = MathEngine()
        let result = try engine.analyzeSeries("2*(1/3)^(n-1)", options: .init(maximumTerms: 128, absoluteTolerance: 1e-12))
        XCTAssertEqual(result.convergence, .absolute)
        XCTAssertTrue(result.toleranceCertified)
        XCTAssertEqual(result.stopReason, .tolerance)
        let total = try engine.evaluate(XCTUnwrap(result.exactSum))
        XCTAssertEqual(total, .integer(3))
        let partial = try seriesTestExact(result.partialSum)
        let bound = try XCTUnwrap(result.remainderBound?.exactUpperBound)
        XCTAssertEqual(3 - partial, bound)
        XCTAssertEqual(result.evaluations, result.termsSummed)
        XCTAssertTrue(result.evidence.allSatisfy { $0.kind == .proof })
        XCTAssertEqual(try JSONDecoder().decode(SeriesAnalysisResult.self, from: JSONEncoder().encode(result)), result)

        let shifted = try engine.analyzeSeries("(1/2)^n", from: -3, options: .init(maximumTerms: 1))
        XCTAssertEqual(shifted.partialSum, .integer(8))
        XCTAssertEqual(try engine.evaluate(XCTUnwrap(shifted.exactSum)), .integer(16))
        XCTAssertEqual(shifted.remainderBound?.exactUpperBound, 8)
        XCTAssertEqual(shifted.lastIndex, -3)
    }

    func testPSeriesDoNotConfuseZeroTermsWithConvergence() throws {
        let engine = MathEngine()
        let harmonic = try engine.analyzeSeries("1/n", options: .init(maximumTerms: 32))
        XCTAssertEqual(harmonic.convergence, .divergent)
        XCTAssertEqual(harmonic.stopReason, .provedDivergence)
        XCTAssertNil(harmonic.exactSum)
        XCTAssertNil(harmonic.remainderBound)
        XCTAssertEqual(try engine.analyzeSeries("(-1)^n", options: .init(maximumTerms: 8)).convergence, .divergent)

        let square = try engine.analyzeSeries("1/n^2", options: .init(maximumTerms: 64, absoluteTolerance: 1e-12))
        XCTAssertEqual(square.convergence, .absolute)
        XCTAssertEqual(square.remainderBound?.exactUpperBound, try Rational(1).divided(by: 64))
        XCTAssertFalse(square.toleranceCertified)
        let sum = Double.pi * Double.pi / 6
        let partial = try square.partialSum.requireReal()
        XCTAssertGreaterThan(sum, partial)
        XCTAssertLessThan(sum - partial, try XCTUnwrap(square.remainderBound?.approximateUpperBound))
        XCTAssertEqual(try engine.evaluateReal(XCTUnwrap(square.exactSum)), sum, accuracy: 3e-15)

        let fractional = try engine.analyzeSeries("1/n^(3/2)", options: .init(maximumTerms: 32))
        XCTAssertEqual(fractional.convergence, .absolute)
        XCTAssertFalse(fractional.partialSum.isExact)
        XCTAssertNotNil(fractional.numericalErrorEstimate)
        XCTAssertFalse(fractional.toleranceCertified)
    }

    func testAlternatingSeriesHaveConditionalOrAbsoluteClassificationAndSignedOrigin() throws {
        let engine = MathEngine()
        let harmonic = try engine.analyzeSeries("(-1)^(n+1)/n", options: .init(maximumTerms: 128, absoluteTolerance: 1e-4))
        XCTAssertEqual(harmonic.convergence, .conditional)
        XCTAssertEqual(harmonic.remainderBound?.exactUpperBound, try Rational(1).divided(by: 129))
        let ln2 = try Rational(decimal: "0.693147180559945309417232121458176568075500134360255254120680009493393621970")
        let difference = try seriesMagnitude(ln2 - seriesTestExact(harmonic.partialSum))
        XCTAssertLessThan(difference, try XCTUnwrap(harmonic.remainderBound?.exactUpperBound))
        XCTAssertEqual(try engine.evaluateReal(XCTUnwrap(harmonic.exactSum)), Foundation.log(2.0), accuracy: 2e-15)
        let square = try engine.analyzeSeries("(-1)^n/n^2", options: .init(maximumTerms: 32))
        XCTAssertEqual(square.convergence, .absolute)
        XCTAssertEqual(try engine.evaluateReal(XCTUnwrap(square.exactSum)), -Double.pi * Double.pi / 12, accuracy: 3e-15)
        let root = try engine.analyzeSeries("(-1)^(n+1)/sqrt(n)", options: .init(maximumTerms: 32))
        XCTAssertEqual(root.convergence, .conditional)
        XCTAssertEqual(root.remainderBound?.rule, .alternatingSeries)
        XCTAssertFalse(root.toleranceCertified)
    }

    func testFactorialRatioFamilyUsesAUniformFutureBound() throws {
        let engine = MathEngine()
        let result = try engine.analyzeSeries("2^n/n!", from: 0, options: .init(maximumTerms: 128, absoluteTolerance: 1e-15))
        XCTAssertEqual(result.convergence, .absolute)
        XCTAssertTrue(result.toleranceCertified)
        XCTAssertEqual(result.remainderBound?.rule, .ratioTest)
        // Independent Python decimal exp(2), 75 significant digits. The
        // uncertainty in this fixture is negligible beside a 1e-15 tail bound.
        let reference = try Rational(decimal: "7.38905609893065022723042746057500781318031557055184732408712782252257379608")
        let partial = try seriesTestExact(result.partialSum)
        XCTAssertGreaterThan(reference, partial)
        XCTAssertLessThan(reference - partial, try XCTUnwrap(result.remainderBound?.exactUpperBound))
        XCTAssertEqual(try engine.evaluateReal(XCTUnwrap(result.exactSum)), Foundation.exp(2.0), accuracy: 4e-15)
        let shifted = try engine.analyzeSeries("2^n/(n+1)!", from: 0, options: .init(maximumTerms: 64))
        XCTAssertEqual(try engine.evaluateReal(XCTUnwrap(shifted.exactSum)), (Foundation.exp(2.0) - 1) / 2, accuracy: 3e-15)
        XCTAssertEqual(try engine.analyzeSeries("n!/3^n", options: .init(maximumTerms: 16)).convergence, .divergent)
        XCTAssertEqual(try engine.analyzeSeries("(n+1)!/n!", from: 0, options: .init(maximumTerms: 16)).convergence, .divergent)
        let alternating = try engine.analyzeSeries("(-1)^n*n!/(n+1)!", from: 0, options: .init(maximumTerms: 16))
        XCTAssertEqual(alternating.convergence, .conditional)
        XCTAssertEqual(try engine.evaluateReal(XCTUnwrap(alternating.exactSum)), Foundation.log(2.0), accuracy: 2e-15)
    }

    func testPolynomialGeometricAndTelescopingFamiliesAgreeWithExactIdentities() throws {
        let engine = MathEngine()
        let polynomial = try engine.analyzeSeries("n^3*(2/3)^n", options: .init(maximumTerms: 256, absoluteTolerance: 1e-10))
        XCTAssertEqual(polynomial.convergence, .absolute)
        XCTAssertEqual(try engine.evaluate(XCTUnwrap(polynomial.exactSum)), .integer(222))
        let actualTail = 222 - (try seriesTestExact(polynomial.partialSum))
        XCTAssertGreaterThan(actualTail, 0)
        XCTAssertLessThanOrEqual(actualTail, try XCTUnwrap(polynomial.remainderBound?.exactUpperBound))
        let telescoping = try engine.analyzeSeries("3/(n*(n+1))", from: 2, options: .init(maximumTerms: 32))
        XCTAssertEqual(try engine.evaluate(XCTUnwrap(telescoping.exactSum)), .exact(try Rational(3).divided(by: 2)))
        let telescopingTotal = try Rational(3).divided(by: 2)
        let telescopingPartial = try seriesTestExact(telescoping.partialSum)
        let remaining = telescopingTotal - telescopingPartial
        XCTAssertEqual(remaining, telescoping.remainderBound?.exactUpperBound)
    }

    func testStandardFunctionOverridesAndAngleModeCannotManufactureProofs() throws {
        var engine = MathEngine(angleMode: .degrees)
        try engine.defineAll([
            .init(name: "factorial", parameters: ["x"], expression: "x^2+1"),
            .init(name: "exp", parameters: ["x"], expression: "99"),
            .init(name: "ln", parameters: ["x"], expression: "99")
        ])
        engine.setVariable(name: "pi", value: .integer(3))
        XCTAssertEqual(try engine.analyzeSeries("1/factorial(n)", options: .init(maximumTerms: 16)).convergence, .undetermined)
        let standard = try engine.analyzeSeries("1/n!", from: 0, options: .init(maximumTerms: 64))
        XCTAssertEqual(standard.convergence, .absolute)
        XCTAssertEqual(try engine.evaluateReal(XCTUnwrap(standard.exactSum)), Foundation.exp(1.0), accuracy: 2e-15)
        let harmonic = try engine.analyzeSeries("(-1)^(n+1)/n", options: .init(maximumTerms: 8))
        XCTAssertEqual(try engine.evaluateReal(XCTUnwrap(harmonic.exactSum)), Foundation.log(2.0), accuracy: 2e-15)
        let square = try engine.analyzeSeries("1/n^2", options: .init(maximumTerms: 8))
        XCTAssertEqual(try engine.evaluateReal(XCTUnwrap(square.exactSum)), Double.pi * Double.pi / 6, accuracy: 3e-15)
        let degrees = try engine.analyzeSeries("sin(180*n)/n", options: .init(maximumTerms: 16))
        XCTAssertEqual(degrees.convergence, .undetermined)
        XCTAssertFalse(degrees.toleranceCertified)
    }

    func testOriginalUndefinedTermsAreNeverCancelledOrSkipped() throws {
        let engine = MathEngine()
        for source in ["1/(n-3)", "0/(n-3)"] {
            let result = try engine.analyzeSeries(source, options: .init(maximumTerms: 8))
            XCTAssertEqual(result.convergence, .undetermined)
            XCTAssertEqual(result.termsSummed, 2)
            XCTAssertEqual(result.evaluations, 3)
            XCTAssertEqual(result.failedIndex, 3)
            XCTAssertEqual(result.stopReason, .undefinedTerm)
            XCTAssertNotNil(result.errorMessage)
        }
        let hole = try engine.analyzeSeries("(n-1)/(n-1)")
        XCTAssertEqual(hole.termsSummed, 0)
        XCTAssertEqual(hole.failedIndex, 1)
        XCTAssertNil(hole.exactSum)
        let zeroPower = try engine.analyzeSeries("0^n", from: 0)
        XCTAssertEqual(zeroPower.stopReason, .undefinedTerm)
        XCTAssertEqual(zeroPower.termsSummed, 0)
        let zero = try engine.analyzeSeries("0")
        XCTAssertEqual(zero.convergence, .absolute)
        XCTAssertTrue(zero.toleranceCertified)
    }

    func testFiniteSamplingCannotProveADeceptivelyGeometricTail() throws {
        let result = try MathEngine().analyzeSeries("{n<1000:(1/2)^n,1}", options: .init(maximumTerms: 64, absoluteTolerance: 1e-6))
        XCTAssertEqual(result.convergence, .undetermined)
        XCTAssertEqual(result.stopReason, .termBudget)
        XCTAssertEqual(result.termsSummed, 64)
        XCTAssertFalse(result.toleranceCertified)
        XCTAssertNil(result.remainderBound)
        XCTAssertNil(result.exactSum)
        XCTAssertTrue(result.evidence.allSatisfy { $0.kind == .numericalObservation })
        XCTAssertLessThan(try XCTUnwrap(result.recentBlockMagnitude), 1e-10)
    }

    func testExactExtremeScalesStayNonzeroAndBudgetsDoNotBecomeFakeSums() throws {
        let engine = MathEngine()
        let tiny = try engine.analyzeSeries("1e-400*(1/2)^n", options: .init(maximumTerms: 8))
        XCTAssertEqual(tiny.convergence, .absolute)
        XCTAssertTrue(tiny.toleranceCertified)
        XCTAssertFalse(try seriesTestExact(tiny.partialSum).isZero)
        XCTAssertFalse(try XCTUnwrap(tiny.remainderBound?.exactUpperBound).isZero)
        XCTAssertNil(tiny.remainderBound?.approximateUpperBound)
        XCTAssertNil(tiny.recentBlockMagnitude)
        let huge = try engine.analyzeSeries("1e400*(1/2)^n", options: .init(maximumTerms: 4))
        XCTAssertEqual(huge.convergence, .absolute)
        XCTAssertTrue(huge.partialSum.isExact)
        XCTAssertEqual(huge.stopReason, .termBudget)
        XCTAssertEqual(huge.termsSummed, 4)
        let limited = try engine.analyzeSeries("1e100/n^2", options: .init(maximumTerms: 8, maximumExactDigits: 32))
        XCTAssertEqual(limited.stopReason, .exactArithmeticBudget)
        XCTAssertEqual(limited.termsSummed, 0)
        XCTAssertEqual(limited.evaluations, 1)
        XCTAssertEqual(limited.failedIndex, 1)

        var numeric = MathEngine()
        numeric.setVariable(name: "tiny", value: .real(1e-300))
        let underflow = try numeric.analyzeSeries("tiny*(1/2)^n", from: 1000, options: .init(maximumTerms: 4))
        XCTAssertEqual(underflow.convergence, .absolute)
        XCTAssertEqual(underflow.stopReason, .numericalRange)
        XCTAssertEqual(underflow.termsSummed, 0)
        numeric.registerFunction(name: "largeTerm") { arguments in
            .real(try arguments[0].requireReal() < 3 ? 1e308 : -1e308)
        }
        let overflow = try numeric.analyzeSeries("largeTerm(n)", options: .init(maximumTerms: 4))
        XCTAssertEqual(overflow.stopReason, .numericalRange)
        XCTAssertEqual(overflow.termsSummed, 1)
        XCTAssertEqual(overflow.failedIndex, 2)
        XCTAssertEqual(overflow.partialSum, .real(1e308))
    }

    func testSuppliedBindingsAndOptionValidationAreSharedWithTheEngine() throws {
        var engine = MathEngine()
        engine.setVariable(name: "a", value: .exact(try Rational(3).divided(by: 7)))
        let result = try engine.analyzeSeries("a/2^n", from: 0)
        XCTAssertEqual(try engine.evaluate(XCTUnwrap(result.exactSum)), .exact(try Rational(6).divided(by: 7)))
        XCTAssertTrue(result.toleranceCertified)
        XCTAssertThrowsError(try engine.analyzeSeries("1/n", options: .init(maximumTerms: 0)))
        XCTAssertThrowsError(try engine.analyzeSeries("1/n", options: .init(absoluteTolerance: .nan)))
        XCTAssertThrowsError(try engine.analyzeSeries("1/n", options: .init(maximumExactDigits: 15)))
        XCTAssertThrowsError(try engine.analyzeSeries("1/n", from: 1_000_000_001))
    }
}

@MainActor final class SeriesCancellationTests: XCTestCase {
    func testCancellationDuringTermEvaluationStopsTheSeriesLoop() async throws {
        let task = Task.detached { () throws -> SeriesAnalysisResult in
            var engine = MathEngine()
            engine.registerFunction(name: "cancelTerm") { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return .integer(1)
            }
            return try engine.analyzeSeries("cancelTerm(n)", options: .init(maximumTerms: 10_000))
        }
        do { _ = try await task.value; XCTFail("A cancelled series must stop sampling") }
        catch is CancellationError { }
        catch { XCTFail("Expected CancellationError, received \(error)") }
    }
}

private func seriesTestExact(_ value: MathValue) throws -> Rational {
    guard case .exact(let rational) = value else { throw MathError.domain("This series fixture expects an exact rational partial sum") }
    return rational
}
