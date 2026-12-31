import Foundation
import XCTest
@testable import AxiomMath

private final class LazyComponentCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0
    func increment() { lock.lock(); defer { lock.unlock() }; storage += 1 }
    var count: Int { lock.lock(); defer { lock.unlock() }; return storage }
}

final class LazyListComponentTests: XCTestCase {
    private func value(_ session: MathComponentSession, _ path: [Int], _ bindings: [String: MathValue] = [:]) throws -> MathValue {
        try session.evaluate(path: .init(indices: path), bindings: bindings)
    }

    func testMaskedGraphComponentsChangeBranchesWithoutAStaleCache() throws {
        var engine = MathEngine()
        engine.setVariable(name: "xs", value: .list([.integer(-1), .integer(0), .integer(2)]))
        let plan = try engine.componentPlan("if(xs!=0,1/xs,0)*t", independentVariables: ["t"])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1], [2], [3]])
        let session = try plan.makeSession()
        XCTAssertEqual(try value(session, [1], ["t": .integer(2)]), .integer(-2))
        XCTAssertEqual(try value(session, [2], ["t": .integer(2)]), .integer(0))
        XCTAssertEqual(try value(session, [3], ["t": .integer(2)]), .integer(1))
        let changed: [String: MathValue] = ["t": .integer(2), "xs": .list([.integer(0), .integer(4), .integer(-2)])]
        XCTAssertEqual(try value(session, [1], changed), .integer(0))
        XCTAssertEqual(try value(session, [2], changed), .exact(try Rational(1, 2)))
        XCTAssertEqual(try value(session, [3], changed), .integer(-1))
    }

    func testUserListParametersAndIndependentDataListsKeepTheirShapes() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["t"], expression: "{t<0:-t,t}")
        let f = try engine.componentPlan("f([-2,0,3])*x", independentVariables: ["x"]).makeSession()
        XCTAssertEqual(try value(f, [1], ["x": .integer(2)]), .integer(4))
        XCTAssertEqual(try value(f, [2], ["x": .integer(2)]), .integer(0))
        XCTAssertEqual(try value(f, [3], ["x": .integer(2)]), .integer(6))
        try engine.define(name: "g", parameters: ["x", "data"], expression: "if(x!=0,1/x,mean(data))")
        let g = try engine.componentPlan("g([0,2],[10,20,30])", independentVariables: []).makeSession()
        XCTAssertEqual(try value(g, [1]), .integer(20))
        XCTAssertEqual(try value(g, [2]), .exact(try Rational(1, 2)))
    }

    func testRequestedComponentsDoNotEvaluateAnUnreachableSiblingOrMissingBranch() throws {
        let engine = MathEngine()
        let safe = try engine.componentPlan("if([true,false],[1,1/0],0)", independentVariables: []).makeSession()
        XCTAssertEqual(try value(safe, [1]), .integer(1))
        XCTAssertEqual(try value(safe, [2]), .integer(0))
        let hole = try engine.componentPlan("if([true,false],[1,2])", independentVariables: []).makeSession()
        XCTAssertEqual(try value(hole, [1]), .integer(1))
        XCTAssertThrowsError(try value(hole, [2])) { error in
            XCTAssertEqual((error as? MathError)?.code, "domain_error")
        }
        let unknown = try engine.componentPlan("[false,false] and missing", independentVariables: []).makeSession()
        XCTAssertEqual(try value(unknown, [1]), .boolean(false))
        XCTAssertEqual(try value(unknown, [2]), .boolean(false))
    }

    func testGraphPlanningDoesNotInvokeNativeBranchesAndOneFrameCachesSharedCalls() throws {
        let calls = LazyComponentCounter()
        var engine = MathEngine()
        engine.registerFunction(name: "observe") { values in calls.increment(); return values[0] }
        let plan = try engine.componentPlan("sum(if([true,true],observe(7),0))", independentVariables: [])
        XCTAssertEqual(calls.count, 0)
        XCTAssertEqual(try value(plan.makeSession(), []), .integer(14))
        XCTAssertEqual(calls.count, 1)
        let skipped = try engine.componentPlan("if([false,false],observe(9),0)", independentVariables: [])
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(try value(skipped.makeSession(), [2]), .integer(0))
        XCTAssertEqual(calls.count, 1)
    }

    func testCallsDoNotReadAnIndependentGlobalFromAnUnselectedBranch() throws {
        var engine = MathEngine()
        try engine.define(name: "unusedGlobal", parameters: [], expression: "if(1<2,7,x)")
        try engine.define(name: "neededGlobal", parameters: [], expression: "x+1")
        for (source, expected) in [("sin(0)", MathValue.real(0)), ("sum(if(1<2,[1,2],x))", .integer(3)), ("unusedGlobal()", .integer(7))] {
            let plan = try engine.componentPlan("if([true,false],\(source),x)", independentVariables: ["x"])
            XCTAssertEqual(plan.independentSymbols, ["x"])
            let session = try plan.makeSession()
            XCTAssertEqual(try value(session, [1]), expected, source)
            XCTAssertThrowsError(try value(session, [2])) { error in
                XCTAssertEqual((error as? MathError)?.code, "undefined_symbol", source)
            }
        }
        let needed = try engine.componentPlan("if([true,false],neededGlobal(),0)", independentVariables: ["x"]).makeSession()
        XCTAssertThrowsError(try value(needed, [1])) { error in
            XCTAssertEqual((error as? MathError)?.code, "undefined_symbol")
        }
        XCTAssertEqual(try value(needed, [1], ["x": .integer(41)]), .integer(42))
        XCTAssertEqual(try value(needed, [2]), .integer(0))
        engine.setVariable(name: "a", value: .integer(100))
        try engine.define(name: "scoped", parameters: [], expression: "a+1")
        let overridden = try engine.componentPlan("with(if([true,false],scoped(),x),a,7)", independentVariables: ["x"]).makeSession()
        XCTAssertEqual(try value(overridden, [1]), .integer(8))
        XCTAssertThrowsError(try value(overridden, [2])) { error in
            XCTAssertEqual((error as? MathError)?.code, "undefined_symbol")
        }
    }

    func testSelectedRandomCallsRetainTheExistingComponentOrderRestriction() throws {
        var engine = MathEngine(randomSeed: 42)
        try engine.define(name: "draw", parameters: [], expression: "random()")
        for source in ["random()", "draw()", "shuffle([1,2])", "normaldist().random()"] {
            let session = try engine.componentPlan("if([true,false],\(source),0)", independentVariables: []).makeSession()
            XCTAssertThrowsError(try value(session, [1])) { error in
                XCTAssertEqual((error as? MathError)?.code, "unsupported_operation", source)
            }
            XCTAssertEqual(try value(session, [2]), .integer(0))
        }
        engine.registerFunction(name: "random") { _ in .integer(7) }
        let native = try engine.componentPlan("if([true,false],random(),0)", independentVariables: []).makeSession()
        XCTAssertEqual(try value(native, [1]), .integer(7))
    }

    func testNestedEmptyAndMismatchedGraphControlsKeepTheirContracts() throws {
        let engine = MathEngine()
        let nested = try engine.componentPlan("[[true,false],[true]] and true", independentVariables: [])
        XCTAssertEqual(nested.components.map(\.path.indices), [[1, 1], [1, 2], [2, 1]])
        XCTAssertEqual(try value(nested.makeSession(), [1, 2]), .boolean(false))
        let empty = try engine.componentPlan("if([],1/0,missing)", independentVariables: [])
        XCTAssertTrue(empty.isList); XCTAssertTrue(empty.components.isEmpty)
        let mismatch = try engine.componentPlan("[true,false] and [true]", independentVariables: []).makeSession()
        XCTAssertThrowsError(try value(mismatch, [1])) { error in
            XCTAssertEqual((error as? MathError)?.code, "dimension_mismatch")
        }
        XCTAssertThrowsError(try engine.componentPlan("(x>0) and [true,false]", independentVariables: ["x"])) { error in
            XCTAssertEqual((error as? MathError)?.code, "unsupported_operation")
        }
    }

    func testScopedFunctionGlobalsStaySeparateFromCallerParameters() throws {
        var engine = MathEngine()
        engine.setVariable(name: "a", value: .integer(100))
        try engine.define(name: "inner", parameters: ["t"], expression: "a+t")
        try engine.define(name: "outer", parameters: ["a"], expression: "if([true,false],inner(1),a)")
        let plain = try engine.componentPlan("outer(99)", independentVariables: []).makeSession()
        XCTAssertEqual(try value(plain, [1]), .integer(101))
        XCTAssertEqual(try value(plain, [2]), .integer(99))
        let scoped = try engine.componentPlan("with(outer(99),a,7)", independentVariables: []).makeSession()
        XCTAssertEqual(try value(scoped, [1]), .integer(8))
        XCTAssertEqual(try value(scoped, [2]), .integer(99))
        try engine.define(name: "ignore", parameters: ["x", "unused"], expression: "if(x>0,1,0)")
        let eager = try engine.componentPlan("ignore([1,2],1/0)", independentVariables: []).makeSession()
        XCTAssertThrowsError(try value(eager, [1])) { error in
            XCTAssertEqual((error as? MathError)?.code, "division_by_zero")
        }
    }

    func testFormerExtraLiteralRankIsPlannedWithoutChangingSessionBudgets() throws {
        let plan = try MathEngine().componentPlan("if([true,false],[[1,2],[3,4]],0)", independentVariables: [])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1, 1], [1, 2], [2]])
        let session = try plan.makeSession()
        XCTAssertEqual(try value(session, [1, 1]), .integer(1))
        XCTAssertEqual(try value(session, [1, 2]), .integer(2))
        XCTAssertEqual(try value(session, [2]), .integer(0))
        let budget = try MathEngine().componentPlan("if([true],1+2+3+4,0)", independentVariables: []).makeSession(maximumSteps: 3)
        XCTAssertThrowsError(try value(budget, [1])) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
    }
}
