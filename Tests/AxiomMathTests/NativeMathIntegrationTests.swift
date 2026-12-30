import XCTest
@testable import AxiomMath

final class NativeMathIntegrationTests: XCTestCase {
    func testRuntimeReportsTheLockedLibrariesActuallyLinked() {
        let backend = NativeMathBackendInfo.current
        XCTAssertEqual(backend.integerLibrary, "GMP")
        XCTAssertEqual(backend.integerVersion, "6.3.0")
        XCTAssertEqual(backend.elementaryLibrary, "MPFR")
        XCTAssertEqual(backend.elementaryVersion, "4.2.2")
        XCTAssertTrue(backend.elementaryThreadLocalState)
        XCTAssertEqual(backend.polynomialLibrary, "SymEngine")
        XCTAssertEqual(backend.polynomialVersion, "0.16.1")
    }

    func testGMPBoundaryValuesSignsAndCanonicalSerialization() throws {
        XCTAssertEqual(BigInteger(Int64.min).description, "-9223372036854775808")
        XCTAssertEqual((-BigInteger(Int64.min)).description, "9223372036854775808")
        XCTAssertEqual(try BigInteger("+000000").description, "0")
        XCTAssertEqual(try BigInteger("-000001").description, "-1")
        XCTAssertThrowsError(try BigInteger("1\0"))
        for dividend: Int64 in [-17, -1, 0, 1, 17] {
            for divisor: Int64 in [-5, -1, 1, 5] {
                let result = try BigInteger(dividend).quotientAndRemainder(dividingBy: BigInteger(divisor))
                XCTAssertEqual(result.quotient.int64Value, dividend / divisor)
                XCTAssertEqual(result.remainder.int64Value, dividend % divisor)
                XCTAssertEqual(result.quotient * BigInteger(divisor) + result.remainder, BigInteger(dividend))
            }
        }
        XCTAssertEqual(BigInteger.gcd(0, 0), 0)
        XCTAssertEqual(BigInteger.gcd(-24, 18), 6)
        let huge = try BigInteger("9999999999999999999999999999999999999999")
        let root = try (huge * huge + huge).squareRoot()
        XCTAssertEqual(root.root, huge)
        XCTAssertEqual(root.remainder, huge)
        XCTAssertThrowsError(try BigInteger(10).power(100_000))
    }

    func testSymEnginePolynomialPowerPreservesExactRationalCoefficients() throws {
        let polynomial = Polynomial([try Rational(1, 2), try Rational(1, 3)])
        XCTAssertEqual(try polynomial.power(3).coefficients,
                       [try Rational(1, 8), try Rational(1, 4), try Rational(1, 6), try Rational(1, 27)])
        XCTAssertEqual(try Polynomial.zero.power(3).coefficients, [0])
        XCTAssertEqual(try Polynomial([1, 1]).power(10).coefficients,
                       [1, 10, 45, 120, 210, 252, 210, 120, 45, 10, 1])
        XCTAssertThrowsError(try Polynomial([1, 1, 1]).power(33))
        let engine = MathEngine()
        // The public factor operation currently accepts polynomial inputs;
        // its zero-power guard still carries a genuine removable domain hole.
        let factor = try engine.factor("(x^2-1)*(x-1)^0")
        XCTAssertThrowsError(try engine.evaluate(factor, variables: ["x": 1]))
        XCTAssertEqual(try engine.evaluate(factor, variables: ["x": 2]).requireReal(), 3)
    }

    func testMPFRElementaryPathRetainsPrecisionAndDomainSemantics() throws {
        let engine = MathEngine()
        let squareRoot = try engine.highPrecision("sqrt(2)", digits: 80)
        XCTAssertEqual(squareRoot.decimal, "1.41421356237309504880168872420969807856967187537694807317667973799073247846210704")
        XCTAssertTrue(squareRoot.method.contains("MPFR"))
        XCTAssertEqual(try engine.highPrecision("sin(0)+cos(0)", digits: 20).decimal, "1.00000000000000000000")
        XCTAssertEqual(try engine.highPrecision("ln(exp(3))", digits: 40).decimal, "3.0000000000000000000000000000000000000000")
        XCTAssertThrowsError(try engine.highPrecision("ln(0)", digits: 40))
        XCTAssertThrowsError(try engine.highPrecision("sqrt(-1)", digits: 40))
        XCTAssertThrowsError(try engine.highPrecision("onDomain(1/0,0)", digits: 40))
    }
}
