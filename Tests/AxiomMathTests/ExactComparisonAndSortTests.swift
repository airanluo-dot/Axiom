import XCTest
@testable import AxiomMath

final class ExactComparisonAndSortTests: XCTestCase {
    func testSortKeepsDistinctExactIntegerKeysBeyondBinary64Precision() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("sort([9007199254740993,9007199254740992])"),
                       .list([.integer(9_007_199_254_740_992), .integer(9_007_199_254_740_993)]))
        XCTAssertEqual(try engine.evaluate("sort([10,20],[9007199254740993,9007199254740992])"),
                       .list([.integer(20), .integer(10)]))
        XCTAssertEqual(try engine.evaluate("sort([-9007199254740992,-9007199254740993])"),
                       .list([.integer(-9_007_199_254_740_993), .integer(-9_007_199_254_740_992)]))
    }

    func testSortRetainsFractionalDifferencesAndExactKeysOutsideBinary64Range() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("sort([30,10,20],[1/3+1e-400,1/3,1/3])"),
                       .list([.integer(10), .integer(20), .integer(30)]))
        let expected = try ["-1e400", "-1e-400", "0", "1e-400", "1e400"].map {
            MathValue.exact(try Rational(decimal: $0))
        }
        XCTAssertEqual(try engine.evaluate("sort([1e400,1e-400,-1e400,0,-1e-400])"), .list(expected))
        XCTAssertEqual(try engine.evaluate("sort([])"), .list([]))
    }

    func testPairedSortKeepsStableTiesAcrossExactAndStoredRealKeys() throws {
        let boundary = 9_007_199_254_740_992.0
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("sort([10,20,30,40],[9007199254740993,a,9007199254740992,a])", variables: ["a": boundary]),
                       .list([.integer(20), .integer(30), .integer(40), .integer(10)]))
        XCTAssertEqual(try engine.evaluate("sort([a,9007199254740993,9007199254740992])", variables: ["a": boundary]),
                       .list([.real(boundary), .integer(9_007_199_254_740_992), .integer(9_007_199_254_740_993)]))
        XCTAssertEqual(try engine.evaluate("sort([3,1,2],[z,0,-z])", variables: ["z": -0.0]),
                       .list([.integer(3), .integer(1), .integer(2)]))
    }

    func testAllMixedComparisonsRetainExactOrderInBothDirections() throws {
        let engine = MathEngine(), variables = ["a": 9_007_199_254_740_992.0]
        let relations: [(String, Bool, Bool)] = [
            ("=", false, false), ("!=", true, true), ("<", false, true),
            (">", true, false), ("<=", false, true), (">=", true, false)
        ]
        for (operation, forward, reverse) in relations {
            XCTAssertEqual(try engine.evaluate("9007199254740993\(operation)a", variables: variables), .boolean(forward), operation)
            XCTAssertEqual(try engine.evaluate("a\(operation)9007199254740993", variables: variables), .boolean(reverse), operation)
        }
        XCTAssertEqual(try engine.evaluate("[9007199254740992=a,-9007199254740993 < -a]", variables: variables),
                       .list([.boolean(true), .boolean(true)]))
    }

    func testMixedDecimalComparisonUsesStoredBitsRatherThanPrintedDecimals() throws {
        let engine = MathEngine()
        // binary64 0.1 is 3602879701896397 / 36028797018963968,
        // strictly greater than 1/10. binary64 0.5 is exactly 1/2.
        XCTAssertEqual(try engine.evaluate("[1/10=a,1/10<a,a>1/10]", variables: ["a": 0.1]),
                       .list([.boolean(false), .boolean(true), .boolean(true)]))
        XCTAssertEqual(try engine.evaluate("[a=1/2,a<=1/2,a>=1/2]", variables: ["a": 0.5]),
                       .list([.boolean(true), .boolean(true), .boolean(true)]))
        XCTAssertEqual(try engine.evaluate("[a=b,a<b,a>b]", variables: ["a": 0.1, "b": 0.1]),
                       .list([.boolean(true), .boolean(false), .boolean(false)]))
    }

    func testExactAndFiniteRealComparisonsDoNotUnderflowOrOverflow() throws {
        let engine = MathEngine()
        let variables = ["z": 0.0, "d": Double.leastNonzeroMagnitude, "m": Double.greatestFiniteMagnitude]
        XCTAssertEqual(try engine.evaluate("[1e-400>z,1e-400<d,-1e-400<z,1e400>m,-1e400 < -m]", variables: variables),
                       .list(Array(repeating: .boolean(true), count: 5)))
        XCTAssertEqual(try engine.evaluate("[1e-400=z,z=1e-400,d=1/(2^1074)]", variables: variables),
                       .list([.boolean(false), .boolean(false), .boolean(true)]))
    }

    func testComparisonBroadcastingKeepsNestedListShape() throws {
        let engine = MathEngine(), variables = ["a": 9_007_199_254_740_992.0]
        XCTAssertEqual(try engine.evaluate("[[9007199254740993,9007199254740992],[9007199254740992]]>a", variables: variables),
                       .list([.list([.boolean(true), .boolean(false)]), .list([.boolean(false)])]))
        XCTAssertEqual(try engine.evaluate("a=[9007199254740993,9007199254740992]", variables: variables),
                       .list([.boolean(false), .boolean(true)]))
        XCTAssertThrowsError(try engine.evaluate("[1,2]<[1]")) { error in
            XCTAssertEqual((error as? MathError)?.code, "dimension_mismatch")
        }
    }

    func testComplexEqualityAndBooleanRulesRemainDistinct() throws {
        let engine = MathEngine(), variables = ["a": 9_007_199_254_740_992.0]
        XCTAssertEqual(try engine.evaluate("[complex(a,0)=9007199254740993,complex(a,0)<9007199254740993,complex(a,1)=complex(a,1),complex(a,1)!=complex(a,2)]", variables: variables),
                       .list([.boolean(false), .boolean(true), .boolean(true), .boolean(true)]))
        XCTAssertEqual(try engine.evaluate("[1=complex(1,0),1=complex(1,1),true=1,true!=1,true=true,false=false,false=0]"),
                       .list([true, false, false, true, true, true, false].map(MathValue.boolean)))
        XCTAssertThrowsError(try engine.evaluate("complex(a,1)<9007199254740993", variables: variables)) { error in
            XCTAssertEqual((error as? MathError)?.code, "non_real_result")
        }
        XCTAssertThrowsError(try engine.evaluate("true<1")) { error in
            XCTAssertEqual((error as? MathError)?.code, "non_real_result")
        }
    }

    func testComponentSortUsesTheSameExactKeysAndDynamicMembership() throws {
        let plan = try MathEngine().componentPlan("sort([10,20,30],[9007199254740993,a,9007199254740992])", independentVariables: ["a"])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1], [2], [3]])
        let session = try plan.makeSession()
        let scenarios: [(MathValue, [Int64])] = [
            (.real(9_007_199_254_740_992), [20, 30, 10]),
            (.integer(9_007_199_254_740_994), [30, 10, 20])
        ]
        for (key, expected) in scenarios {
            for (offset, value) in expected.enumerated() {
                XCTAssertEqual(try session.evaluate(path: .init(indices: [offset + 1]), bindings: ["a": key]), .integer(value))
            }
        }
    }

    func testInvalidKeysAndOriginalEvaluationErrorsStillPropagate() throws {
        let engine = MathEngine()
        let cases = [
            ("sort([1,2],[1])", "dimension_mismatch"),
            ("sort([i,1])", "non_real_result"),
            ("sort([true,false])", "non_real_result"),
            ("sort([1,1/0])", "division_by_zero"),
            ("1/0=a", "division_by_zero")
        ]
        for (source, code) in cases {
            XCTAssertThrowsError(try engine.evaluate(source, variables: ["a": 0])) { error in
                XCTAssertEqual((error as? MathError)?.code, code, source)
            }
        }
        for source in ["sort([a,1])", "1=a"] {
            XCTAssertThrowsError(try engine.evaluate(source, variables: ["a": .infinity])) { error in
                XCTAssertEqual((error as? MathError)?.code, "domain_error", source)
            }
        }
    }

    func testExactInputBudgetErrorsAreNotConvertedIntoAnOrdering() throws {
        let oversized = MathValue.exact(Rational(try BigInteger("1" + String(repeating: "0", count: 100_000))))
        XCTAssertThrowsError(try arithmetic("=", oversized, .real(0))) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
        XCTAssertThrowsError(try BuiltinFunctions.apply("sort", [.list([oversized, .integer(0)])], options: .init())) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
    }

    @MainActor func testCancelledSortAndMixedComparisonPropagateCancellation() async {
        let cancelled = await Task.detached { () -> [Bool] in
            withUnsafeCurrentTask { $0?.cancel() }
            var results: [Bool] = []
            do {
                _ = try BuiltinFunctions.apply("sort", [.list([.integer(2), .integer(1)])], options: .init())
                results.append(false)
            } catch is CancellationError { results.append(true) }
            catch { results.append(false) }
            do {
                _ = try arithmetic("=", .integer(9_007_199_254_740_993), .real(9_007_199_254_740_992))
                results.append(false)
            } catch is CancellationError { results.append(true) }
            catch { results.append(false) }
            return results
        }.value
        XCTAssertEqual(cancelled, [true, true])
    }
}
