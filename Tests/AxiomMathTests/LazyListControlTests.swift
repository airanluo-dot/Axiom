import Foundation
import XCTest
@testable import AxiomMath

private final class LazyControlCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Double] = []
    func record(_ value: Double) { lock.lock(); defer { lock.unlock() }; values.append(value) }
    var recorded: [Double] { lock.lock(); defer { lock.unlock() }; return values }
}

final class LazyListControlTests: XCTestCase {
    func testOriginalListLogicalAndUserPiecewiseFailures() throws {
        var engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("[1,2,3][([1,2,3]>1) and ([1,2,3]<3)]"), .list([.integer(2)]))
        XCTAssertEqual(try engine.evaluate("[true,false] or [false,true]"), .list([.boolean(true), .boolean(true)]))
        try engine.define(name: "f", parameters: ["t"], expression: "{t<0:-t,t}")
        XCTAssertEqual(try engine.evaluate("f([-2,0,3])"), .list([.integer(2), .integer(0), .integer(3)]))
    }

    func testMaskedReciprocalsHavePerElementShortCircuitDomains() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("with((x!=0) and (1/x>0),x,[-1,0,2])"),
                       .list([.boolean(false), .boolean(false), .boolean(true)]))
        XCTAssertEqual(try engine.evaluate("with((x=0) or (1/x>0),x,[-1,0,2])"),
                       .list([.boolean(false), .boolean(true), .boolean(true)]))
        XCTAssertEqual(try engine.evaluate("[true,false] and [true,1/0=0]"), .list([.boolean(true), .boolean(false)]))
        XCTAssertEqual(try engine.evaluate("with(if(x!=0,1/x,0),x,[0,2])"), .list([.integer(0), .exact(try Rational(1, 2))]))
    }

    func testScalarShortCircuitKeepsItsOriginalRankAndUnreachableSymbols() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("false and [true,false]"), .boolean(false))
        XCTAssertEqual(try engine.evaluate("true or [false,true]"), .boolean(true))
        XCTAssertEqual(try engine.evaluate("false and missing"), .boolean(false))
        XCTAssertEqual(try engine.evaluate("true or 1/0=0"), .boolean(true))
        XCTAssertEqual(try engine.evaluate("true and [true,false]"), .list([.boolean(true), .boolean(false)]))
        XCTAssertEqual(try engine.evaluate("false or []"), .list([]))
        XCTAssertEqual(try engine.evaluate("if(true,[1,2],missing)"), .list([.integer(1), .integer(2)]))
    }

    func testNestedAndEmptyControlsRetainTheirShapesWithoutEvaluatingValues() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("[[true,false],[true]] and true"),
                       .list([.list([.boolean(true), .boolean(false)]), .list([.boolean(true)])]))
        XCTAssertEqual(try engine.evaluate("not [[true,false],[false]]"),
                       .list([.list([.boolean(false), .boolean(true)]), .list([.boolean(true)])]))
        XCTAssertEqual(try engine.evaluate("if([[true,false],[]],[[1,1/0],[]],[[1/0,2],[]])"),
                       .list([.list([.integer(1), .integer(2)]), .list([])]))
        XCTAssertEqual(try engine.evaluate("[] and missing"), .list([]))
        XCTAssertEqual(try engine.evaluate("if([],1/0,missing)"), .list([]))
        XCTAssertEqual(try engine.evaluate("if([true,false],[[1,2],[3,4]],0)"),
                       .list([.list([.integer(1), .integer(2)]), .integer(0)]))
    }

    func testDemandedDimensionsAreStrictButUnusedShapesAreNotProbed() throws {
        let engine = MathEngine()
        for expression in ["[true,false] and [true]", "if([true,false],[1],0)", "if([[true,false]],[1,2],0)"] {
            XCTAssertThrowsError(try engine.evaluate(expression)) { error in
                XCTAssertEqual((error as? MathError)?.code, "dimension_mismatch", expression)
            }
        }
        XCTAssertEqual(try engine.evaluate("[false,false] and [true]"), .list([.boolean(false), .boolean(false)]))
        XCTAssertEqual(try engine.evaluate("if([false,false],[1,2,3],0)"), .list([.integer(0), .integer(0)]))
        XCTAssertEqual(try engine.evaluate("if([true,true],1,range(1,2,0))"), .list([.integer(1), .integer(1)]))
    }

    func testOnlyBooleanConditionsAreAcceptedAndMissingBranchesStayErrors() throws {
        let engine = MathEngine()
        for expression in ["[true,1] and true", "[true,false] and [1,true]", "if([true,0],1,2)", "if([true,false],[1,2])"] {
            XCTAssertThrowsError(try engine.evaluate(expression)) { error in
                XCTAssertEqual((error as? MathError)?.code, "domain_error", expression)
            }
        }
        XCTAssertEqual(try engine.evaluate("[false,false] and [1,true]"), .list([.boolean(false), .boolean(false)]))
    }

    func testDemandedEmptyScalarCallsStillCheckArityWithoutProbingSkippedCalls() throws {
        let engine = MathEngine()
        for source in ["sin([[],[]],1)", "root([[],[]])", "clamp([[],[]],0)"] {
            XCTAssertThrowsError(try engine.evaluate("if([true,false],\(source),0)")) { error in
                XCTAssertEqual((error as? MathError)?.code, "function_arity", source)
            }
            XCTAssertEqual(try engine.evaluate("if([false,false],\(source),0)"), .list([.integer(0), .integer(0)]))
            XCTAssertEqual(try engine.evaluate("if([],\(source),0)"), .list([]))
        }
        var overridden = MathEngine()
        overridden.registerFunction(name: "sin", broadcast: .all) { .integer(Int64($0.count)) }
        XCTAssertEqual(try overridden.evaluate("if([true,false],sin([[],[]],1),0)"), .list([.list([]), .integer(0)]))
    }

    func testPiecewiseFirstMatchAlsoMasksLaterConditions() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("with({x<0:-x,x=0:5,1/x},x,[-2,0,2])"),
                       .list([.integer(2), .integer(5), .exact(try Rational(1, 2))]))
        XCTAssertEqual(try engine.evaluate("with({x=0:7,1/x>0:1,-1},x,[0,2,-2])"),
                       .list([.integer(7), .integer(1), .integer(-1)]))
        XCTAssertEqual(try engine.evaluate("with({x>=0:1,x>0:2,3},x,[-1,0,1])"),
                       .list([.integer(3), .integer(1), .integer(1)]))
    }

    func testWholeListReducersAreNotConvertedToFunctionWideBroadcasting() throws {
        var engine = MathEngine()
        try engine.define(name: "g", parameters: ["x"], expression: "sum(x)")
        try engine.define(name: "f", parameters: ["x"], expression: "{x<0:sum(x),x}")
        try engine.define(name: "h", parameters: ["x", "data"], expression: "if(x!=0,1/x,mean(data))")
        XCTAssertEqual(try engine.evaluate("g([1,2,3])"), .integer(6))
        XCTAssertEqual(try engine.evaluate("f([-1,2])"), .list([.integer(1), .integer(2)]))
        XCTAssertEqual(try engine.evaluate("h([0,2],[10,20,30])"), .list([.integer(20), .exact(try Rational(1, 2))]))
        XCTAssertThrowsError(try engine.evaluate("if([false,true],sum([1/0,2]),0)")) { error in
            XCTAssertEqual((error as? MathError)?.code, "division_by_zero")
        }
    }

    func testOrdinaryFunctionArgumentsRemainEagerIncludingUnusedLists() throws {
        var engine = MathEngine()
        try engine.define(name: "discard", parameters: ["x"], expression: "1")
        try engine.define(name: "pick", parameters: ["x"], expression: "if([false,true],x,0)")
        for expression in ["discard([1/0,2])", "pick([1/0,2])", "if([false,true],discard(1/0),0)"] {
            XCTAssertThrowsError(try engine.evaluate(expression)) { error in
                XCTAssertEqual((error as? MathError)?.code, "division_by_zero", expression)
            }
        }
        XCTAssertEqual(try engine.evaluate("if([false,false],discard(1/0),0)"), .list([.integer(0), .integer(0)]))
        XCTAssertThrowsError(try engine.evaluate("if([false,true],onDomain(1/0,1),0)")) { error in
            XCTAssertEqual((error as? MathError)?.code, "division_by_zero")
        }
    }

    func testScopedGlobalsAndCallerParametersDoNotLeakBetweenBranchesOrCalls() throws {
        var engine = MathEngine()
        engine.setVariable(name: "a", value: .integer(100))
        engine.setVariable(name: "data", value: .list([.integer(10), .integer(20)]))
        try engine.define(name: "inner", parameters: ["t"], expression: "a+t")
        try engine.define(name: "outer", parameters: ["a"], expression: "if([true,false],inner(1),a)")
        try engine.define(name: "f", parameters: ["t"], expression: "if(t<0,mean(data),t)")
        XCTAssertEqual(try engine.evaluate("outer(99)"), .list([.integer(101), .integer(99)]))
        XCTAssertEqual(try engine.evaluate("with(outer(99),a,7)"), .list([.integer(8), .integer(99)]))
        XCTAssertEqual(try engine.evaluate("with(f([-1,1]),data,[1,3])"), .list([.integer(2), .integer(1)]))
        XCTAssertEqual(try engine.evaluate("[if([true,false],with(a,a,7),a),a]"),
                       .list([.list([.integer(7), .integer(100)]), .integer(100)]))
        XCTAssertEqual(try engine.evaluate("if([false,true],(1/t for t=[0,2]),0)"),
                       .list([.integer(0), .exact(try Rational(1, 2))]))
    }

    func testNativeScalarResultsAreCachedOnlyWhenDemanded() throws {
        let calls = LazyControlCalls()
        var engine = MathEngine()
        engine.registerFunction(name: "observe") { values in
            calls.record(try values[0].requireReal()); return values[0]
        }
        XCTAssertEqual(try engine.evaluate("if([true,true,false],observe(7),0)"),
                       .list([.integer(7), .integer(7), .integer(0)]))
        XCTAssertEqual(calls.recorded, [7])
        XCTAssertEqual(try engine.evaluate("if([true,false],[observe(1),observe(2)],0)"),
                       .list([.integer(1), .integer(0)]))
        XCTAssertEqual(calls.recorded, [7, 1])
        XCTAssertEqual(try engine.evaluate("if([false,false],observe(9),0)"), .list([.integer(0), .integer(0)]))
        XCTAssertEqual(calls.recorded, [7, 1])
    }

    func testNativeBroadcastMetadataAndBuiltinOverridesKeepTheirActualContracts() throws {
        let calls = LazyControlCalls()
        var engine = MathEngine()
        engine.registerFunction(name: "blend", broadcast: .arguments([0])) { values in
            let x = try values[0].requireReal(), data = try values[1].requireList()
            calls.record(Double(data.count))
            return .real(try x + data.reduce(0) { try $0 + $1.requireReal() })
        }
        engine.registerFunction(name: "sin", broadcast: .all) { .real(try $0[0].requireReal() + 10) }
        XCTAssertEqual(try engine.evaluate("if([false,true],blend([1,2],[10,20,30]),0)"), .list([.integer(0), .real(62)]))
        XCTAssertEqual(calls.recorded, [3])
        XCTAssertEqual(try engine.evaluate("if([true,false],sin([1,1/0]),0)"), .list([.real(11), .integer(0)]))
        XCTAssertEqual(try engine.evaluate("if([true,false],builtin(sin,[0,1/0]),0)"), .list([.real(0), .integer(0)]))
        var user = MathEngine()
        try user.define(name: "sin", parameters: ["xs"], expression: "sum(xs)")
        XCTAssertEqual(try user.evaluate("if([true,false],sin([1,2]),0)"), .list([.integer(3), .integer(0)]))
    }

    func testRecursiveListConditionsShareTheOriginalStepAndDepthLimits() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["n"], expression: "if(n<=0,1,n*f(n-1))")
        XCTAssertEqual(try engine.evaluate("f([0,3])"), .list([.integer(1), .integer(6)]))
        engine.options.maximumSteps = 200
        try engine.define(name: "loop", parameters: ["n"], expression: "if(n=0,0,loop(n))")
        XCTAssertThrowsError(try engine.evaluate("loop([1])")) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
    }

    func testRandomCallsRetainOneSharedFrameAndOrdinal() throws {
        let engine = MathEngine(randomSeed: 42)
        let evaluator = ExpressionEvaluator(engine: engine, globalBindings: [:], randomSource: "list-control-reference")
        let reference = ExpressionEvaluator(engine: engine, globalBindings: [:], randomSource: "list-control-reference")
        let call = try engine.parse("random()")
        let first = try reference.evaluate(call, variables: [:], depth: 0)
        let second = try reference.evaluate(call, variables: [:], depth: 0)
        let actual = try evaluator.evaluate(engine.parse("if([true,true],random(),0)"), variables: [:], depth: 0)
        XCTAssertEqual(actual, .list([first, first]))
        XCTAssertEqual(try evaluator.evaluate(call, variables: [:], depth: 0), second)
    }

    @MainActor func testCancellationDuringADemandedCallbackDoesNotReturnPartialResults() async {
        let cancelled = await Task.detached {
            var engine = MathEngine()
            engine.registerFunction(name: "cancelNow") { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return .integer(1)
            }
            do { _ = try engine.evaluate("if([true,true],cancelNow(),0)"); return false }
            catch is CancellationError { return true }
            catch { return false }
        }.value
        XCTAssertTrue(cancelled)
    }
}
