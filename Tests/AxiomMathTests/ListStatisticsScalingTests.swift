import XCTest
@testable import AxiomMath

final class ListStatisticsScalingTests: XCTestCase {
    func testExactVarianceAndPerfectDeviationKeepOriginalDecimals() throws {
        let engine = MathEngine()
        // For the two endpoints a and 3a, population variance is a² and SD
        // is |a|. For a,2a,3a the sample variance is a² as well.
        for exponent in [-200, 200] {
            let a = "1e\(exponent)", b = "2e\(exponent)", c = "3e\(exponent)"
            let scale = try Rational(decimal: a), variance = try Rational(decimal: "1e\(2 * exponent)")
            XCTAssertEqual(try engine.evaluate("varp([\(a),\(c)])"), .exact(variance))
            XCTAssertEqual(try engine.evaluate("stdevp([\(a),\(c)])"), .exact(scale))
            XCTAssertEqual(try engine.evaluate("variance([\(a),\(b),\(c)])"), .exact(variance))
            XCTAssertEqual(try engine.evaluate("stdev([\(a),\(b),\(c)])"), .exact(scale))
            XCTAssertEqual(try engine.evaluate("mad([\(a),\(c)])"), .exact(scale))
        }
        XCTAssertEqual(try engine.evaluate("varp([9007199254740992,9007199254740993])"), .exact(try Rational(1).divided(by: 4)))
        XCTAssertEqual(try engine.evaluate("stdevp([9007199254740992,9007199254740993])"), .exact(try Rational(1).divided(by: 2)))
    }

    func testNonPerfectSampleDeviationRoundsBeforeVarianceNarrowing() throws {
        let engine = MathEngine()
        // Independently rounded Decimal(2).sqrt()*10^e at 1400 digits.
        for (exponent, expected) in [(-200, 1.414213562373095e-200), (200, 1.414213562373095e200)] {
            let value = try engine.evaluate("stdev([1e\(exponent),3e\(exponent)])")
            guard case .real(let actual) = value else { return XCTFail("An irrational SD must remain approximate") }
            XCTAssertEqual(actual, expected)
        }
    }

    func testApproximateObservationsRetainRangeAndApproximateIdentity() throws {
        let engine = MathEngine()
        for scale in [1e-200, 1e200] {
            let bindings: [String: MathValue] = ["xs": .list([.real(scale), .real(3 * scale)])]
            let value = try engine.evaluate("stdevp(xs)", bindings: bindings)
            guard case .real(let deviation) = value else { return XCTFail("Stored binary64 input must not become exact source data") }
            // Use exactly symmetric binary observations here; their difference
            // can have a final rounding different from a decimal spelling.
            XCTAssertEqual(deviation, scale, accuracy: scale.ulp)
            for name in ["varp", "var", "variance"] {
                XCTAssertThrowsError(try engine.evaluate("\(name)(xs)", bindings: bindings)) { error in
                    guard case MathError.unsupported(let message) = error else { return XCTFail("Expected an explicit representation limit") }
                    XCTAssertTrue(message.contains("binary64"))
                }
            }
        }
        let tiny = Double.leastNonzeroMagnitude
        let bindings: [String: MathValue] = ["xs": .list([.real(tiny), .real(3 * tiny)])]
        XCTAssertEqual(try engine.evaluate("stdevp(xs)", bindings: bindings), .real(tiny))
    }

    func testSharedQuantileAndMedianAvoidLargeEndpointOverflow() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("quantile([-1e308,1e308],.5)"), .integer(0))
        XCTAssertEqual(try engine.evaluate("quartile([-1e308,1e308],1)"), .exact(try Rational(decimal: "-5e307")))
        XCTAssertEqual(try engine.evaluate("median([-1e308,1e308])"), .integer(0))
        let bindings: [String: MathValue] = ["xs": .list([.real(-1e308), .real(1e308)]), "ys": .list([.real(1e308), .real(1e308)])]
        for (p, expected) in [("0", -1e308), (".25", -5e307), (".5", 0), (".75", 5e307), ("1", 1e308)] {
            XCTAssertEqual(try engine.evaluate("quantile(xs,\(p))", bindings: bindings), .real(expected))
        }
        for expression in ["median(ys)", "quantile(ys,.5)", "mean(ys)"] {
            XCTAssertEqual(try engine.evaluate(expression, bindings: bindings), .real(1e308))
        }
        XCTAssertEqual(try engine.evaluate("quantile([0,10,20,30],.25)"), .exact(try Rational(15).divided(by: 2)))
    }

    func testZeroSampleDomainAndExistingExactMeanArePreserved() throws {
        let engine = MathEngine()
        for name in ["varp", "variance", "stdev", "stdevp"] {
            XCTAssertEqual(try engine.evaluate("\(name)([1e-200,1e-200])"), .integer(0))
        }
        XCTAssertEqual(try engine.evaluate("stdevp([2])"), .integer(0))
        for expression in ["stdev([2])", "variance([2])", "varp([])", "quantile([1,2],1.1)", "stdev([1,i])"] {
            XCTAssertThrowsError(try engine.evaluate(expression))
        }
        XCTAssertEqual(try engine.evaluate("mean([1+i,3+i])"), .complex(.init(real: 2, imaginary: 1)))
        let large = try engine.evaluate("10^4500")
        XCTAssertEqual(try engine.evaluate("mean([a,a])", bindings: ["a": large]), large)
        let bindings: [String: MathValue] = ["xs": .list([.real(0), .real(Double.leastNonzeroMagnitude)])]
        XCTAssertThrowsError(try engine.evaluate("quantile(xs,.5)", bindings: bindings)) { error in
            guard case MathError.unsupported = error else { return XCTFail("A positive half-subnormal quantile is not zero") }
        }
    }

    func testCancelledListMomentAndQuantilePropagateCancellation() async {
        let cancelled = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do { _ = try ListStatistics.moments([1, 2, 3]); return false }
            catch is CancellationError {
                do { _ = try ListStatistics.quantile([1, 2, 3], probability: 0); return false }
                catch is CancellationError { return true }
                catch { return false }
            }
            catch { return false }
        }.value
        XCTAssertTrue(cancelled)
    }
}
