import XCTest
@testable import AxiomMath

final class NativeRationalConversionTests: XCTestCase {
    func testNearestEvenMidpointsAndAdjacentSubnormalRounding() throws {
        let one: Rational = 1, next = try Rational(exactBinary64: 1.0.nextUp)
        let nextNext = try Rational(exactBinary64: 1.0.nextUp.nextUp)
        XCTAssertEqual(try (one + next).divided(by: 2).roundedBinary64(), 1)
        XCTAssertEqual(try (next + nextNext).divided(by: 2).roundedBinary64(), 1.0.nextUp.nextUp)
        let least = try Rational(exactBinary64: Double.leastNonzeroMagnitude)
        let midpoint = try least.divided(by: 2)
        let epsilon = try Rational(1).divided(by: Rational(BigInteger(2).power(2000)))
        XCTAssertEqual(try midpoint.roundedBinary64(), 0)
        XCTAssertEqual(try (midpoint - epsilon).roundedBinary64(), 0)
        XCTAssertEqual(try (midpoint + epsilon).roundedBinary64(), Double.leastNonzeroMagnitude)
        let negativeZero = try (-midpoint).roundedBinary64()
        XCTAssertEqual(negativeZero, 0)
        XCTAssertEqual(negativeZero.sign, .minus)
    }

    func testSquareRootIsRoundedBeforeBinary64RangeReduction() throws {
        let greatest = try Rational(exactBinary64: Double.greatestFiniteMagnitude)
        let least = try Rational(exactBinary64: Double.leastNonzeroMagnitude)
        XCTAssertEqual(try (greatest * greatest).roundedBinary64(squareRoot: true), Double.greatestFiniteMagnitude)
        XCTAssertEqual(try (least * least).roundedBinary64(squareRoot: true), Double.leastNonzeroMagnitude)
        let midpoint = try (Rational(1) + Rational(exactBinary64: 1.0.nextUp)).divided(by: 2)
        let epsilon = try Rational(1).divided(by: Rational(BigInteger(2).power(2000)))
        let square = midpoint * midpoint
        XCTAssertEqual(try square.roundedBinary64(squareRoot: true), 1)
        XCTAssertEqual(try (square - epsilon).roundedBinary64(squareRoot: true), 1)
        XCTAssertEqual(try (square + epsilon).roundedBinary64(squareRoot: true), 1.0.nextUp)
    }

    func testConversionDomainAndSizeLimitsRemainExplicit() throws {
        XCTAssertThrowsError(try Rational(-1).roundedBinary64(squareRoot: true)) { error in
            XCTAssertEqual((error as? MathError)?.code, "domain_error")
        }
        let oversized = Rational(try BigInteger(10).power(4096))
        XCTAssertThrowsError(try oversized.roundedBinary64()) { error in
            guard case MathError.resourceLimit = error else {
                return XCTFail("Expected the native input size budget, received \(error)")
            }
        }
    }
}

@MainActor
final class NativeMathExtensionCancellationTests: XCTestCase {
    func testCancelledPrecisionAndRationalConversionsDoNotReturnValues() async {
        let outcomes = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            var result: [Bool] = []
            do { _ = try MathEngine().highPrecision("asinh(1)", digits: 80); result.append(false) }
            catch is CancellationError { result.append(true) }
            catch { result.append(false) }
            do { _ = try Rational(2).roundedBinary64(squareRoot: true); result.append(false) }
            catch is CancellationError { result.append(true) }
            catch { result.append(false) }
            return result
        }.value
        XCTAssertEqual(outcomes, [true, true])
    }
}
