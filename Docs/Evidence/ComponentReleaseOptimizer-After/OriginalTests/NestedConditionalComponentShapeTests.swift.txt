import Foundation
import XCTest
@testable import AxiomMath

private final class NestedShapeCallbackCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0
    func increment() { lock.lock(); defer { lock.unlock() }; storage += 1 }
    var count: Int { lock.lock(); defer { lock.unlock() }; return storage }
}

final class NestedConditionalComponentShapeTests: XCTestCase {
    private func at(_ session: MathComponentSession, _ path: [Int], _ bindings: [String: MathValue] = [:]) throws -> MathValue {
        try session.evaluate(path: .init(indices: path), bindings: bindings)
    }

    func testDynamicNestedIfAndPiecewiseRetainTheSameResultAxes() throws {
        for source in [
            "if([true],if([x<0],[[x,2*x]],[[3*x,4*x]]),missing)",
            "if([true],{[x<0]:[[x,2*x]],[[3*x,4*x]]},missing)"
        ] {
            let plan = try MathEngine().componentPlan(source, independentVariables: ["x"])
            XCTAssertEqual(plan.components.map(\.path.indices), [[1,1],[1,2]], source)
            let session = try plan.makeSession()
            for (x, answers): (Int64, [Int64]) in [(-2,[-2,-4]), (0,[0,0]), (3,[9,12])] {
                for (component, answer) in zip(plan.components, answers) {
                    XCTAssertEqual(try at(session, component.path.indices, ["x":.integer(x)]), .integer(answer), source)
                }
            }
        }
        let twoControls = try MathEngine().componentPlan(
            "if([x<0,x>=0],if([x<0,x>=0],[[x,2*x],[3*x,4*x]],[[5*x,6*x],[7*x,8*x]]),[[9*x,10*x],[11*x,12*x]])",
            independentVariables: ["x"])
        XCTAssertEqual(twoControls.components.map(\.path.indices), [[1,1],[1,2],[2,1],[2,2]])
        let session = try twoControls.makeSession()
        for (x, answers): (Int64, [Int64]) in [(-1,[-1,-2,-11,-12]), (1,[9,10,3,4])] {
            for (component, answer) in zip(twoControls.components, answers) {
                XCTAssertEqual(try at(session, component.path.indices, ["x":.integer(x)]), .integer(answer))
            }
        }
    }

    func testNestedControlLeavesCallbacksAndSiblingsUnevaluatedUntilSelected() throws {
        let counter = NestedShapeCallbackCounter()
        var engine = MathEngine()
        engine.registerFunction(name: "observe") { _ in counter.increment(); return .integer(11) }
        let plan = try engine.componentPlan(
            "if([true],if([x<0],[[observe(),1/0]],[[7,8]]),missing)", independentVariables: ["x"])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1,1],[1,2]])
        XCTAssertEqual(counter.count, 0)
        let session = try plan.makeSession()
        XCTAssertEqual(try at(session,[1,1],["x":.integer(1)]), .integer(7))
        XCTAssertEqual(try at(session,[1,2],["x":.integer(1)]), .integer(8))
        XCTAssertEqual(counter.count, 0)
        XCTAssertEqual(try at(session,[1,1],["x":.integer(-1)]), .integer(11))
        XCTAssertEqual(counter.count, 1)
        XCTAssertThrowsError(try at(session,[1,2],["x":.integer(-1)])) { error in
            XCTAssertEqual((error as? MathError)?.code, "division_by_zero")
        }
        XCTAssertEqual(counter.count, 1)
    }

    func testNestedPiecewiseKeepsFirstMatchAndLaterConditionDomains() throws {
        let plan = try MathEngine().componentPlan(
            "if([true],{[x<=0]:[[11,12]],[x<1]:[[21,22]],[[31,32]]},missing)", independentVariables: ["x"])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1,1],[1,2]])
        let session = try plan.makeSession()
        XCTAssertEqual(try at(session,[1,1],["x":.integer(0)]), .integer(11))
        XCTAssertEqual(try at(session,[1,2],["x":.exact(try Rational(1,2))]), .integer(22))
        XCTAssertEqual(try at(session,[1,1],["x":.integer(2)]), .integer(31))
        let guarded = try MathEngine().componentPlan(
            "if([true],{[x<0]:[[1,2]],[1/0>0]:[[3,4]],[[5,6]]},missing)", independentVariables: ["x"]).makeSession()
        XCTAssertEqual(try at(guarded,[1,2],["x":.integer(-1)]), .integer(2))
        XCTAssertThrowsError(try at(guarded,[1,1],["x":.integer(1)])) { error in
            XCTAssertEqual((error as? MathError)?.code, "division_by_zero")
        }
    }

    func testNestedUserFunctionsAndShadowedBooleanBindingsKeepTheirScope() throws {
        var engine = MathEngine()
        try engine.define(name: "pair", parameters: ["true","t"], expression: "if([true],[[t,2*t]],[[3*t,4*t]])")
        let function = try engine.componentPlan("if([true],pair(x<0,x),missing)", independentVariables: ["x"])
        XCTAssertEqual(function.components.map(\.path.indices), [[1,1],[1,2]])
        XCTAssertEqual(try at(function.makeSession(),[1,2],["x":.integer(-2)]), .integer(-4))
        XCTAssertEqual(try at(function.makeSession(),[1,2],["x":.integer(2)]), .integer(8))

        engine.setVariable(name: "true", value: .boolean(false))
        let shadowed = try engine.componentPlan(
            "if([x<0],if([true],[[x,2*x]],[[3*x,4*x]]),[[5*x,6*x]])", independentVariables: ["x"]).makeSession()
        XCTAssertEqual(try at(shadowed,[1,2],["x":.integer(-2)]), .integer(-8))
        XCTAssertEqual(try at(shadowed,[1,2],["x":.integer(-2),"true":.boolean(true)]), .integer(-4))
        XCTAssertEqual(try at(shadowed,[1,2],["x":.integer(2)]), .integer(12))
    }

    func testNativeOverridesAndConflictingRanksDoNotBorrowAUserShape() throws {
        let counter = NestedShapeCallbackCounter()
        var engine = MathEngine()
        try engine.define(name: "pair", parameters: ["t"], expression: "if([t<0],[[t,2*t]],[[3*t,4*t]])")
        engine.registerFunction(name: "pair") { _ in counter.increment(); return .list([.list([.integer(9)])]) }
        let opaque = try engine.componentPlan("if([true],pair(x),missing)", independentVariables: ["x"])
        XCTAssertEqual(opaque.components.map(\.path.indices), [[1]])
        XCTAssertEqual(counter.count, 0)
        XCTAssertThrowsError(try at(opaque.makeSession(),[1],["x":.integer(1)])) { error in
            XCTAssertEqual((error as? MathError)?.code, "unsupported_operation")
        }
        XCTAssertEqual(counter.count, 1)
        let conflicting = try MathEngine().componentPlan(
            "if([true],if([x>0],[[1,2]],0),missing)", independentVariables: ["x"])
        XCTAssertEqual(conflicting.components.map(\.path.indices), [[1]])
        XCTAssertEqual(try at(conflicting.makeSession(),[1],["x":.integer(-1)]), .integer(0))
        XCTAssertThrowsError(try at(conflicting.makeSession(),[1],["x":.integer(1)])) { error in
            XCTAssertEqual((error as? MathError)?.code, "unsupported_operation")
        }
    }

    func testNestedComputedEmptyResultsRetainRequiredValidation() throws {
        for (source, code) in [
            ("if([true],if([1],[[]],[[]]),missing)", "domain_error"),
            ("if([true],if([x<0],sin([[]],9),[[]]),missing)", "function_arity"),
            ("if([true],if([x<0],onDomain(1/0,[[]]),[[]]),missing)", "division_by_zero"),
            ("if([true],if([x>0],[[1,2]]),missing)", "domain_error")
        ] {
            let plan = try MathEngine().componentPlan(source, independentVariables: ["x"])
            XCTAssertFalse(plan.components.isEmpty, source)
            let path = try XCTUnwrap(plan.components.first?.path.indices)
            XCTAssertThrowsError(try at(plan.makeSession(),path,["x":.integer(-1)])) { error in
                XCTAssertEqual((error as? MathError)?.code, code, source)
            }
        }
        let empty = try MathEngine().componentPlan("if([true],[if([],missing,1/0)],missing)", independentVariables: [])
        XCTAssertTrue(empty.isList)
        XCTAssertTrue(empty.components.isEmpty)
    }

    func testNestedPointResultsRetainPointKinds() throws {
        let plan = try MathEngine().componentPlan(
            "if([true],if([x<0],[[(x,2*x),(x,3*x)]],[[(x,4*x),(x,5*x)]]),missing)", independentVariables: ["x"])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1,1],[1,2]])
        XCTAssertTrue(plan.components.allSatisfy { $0.valueKind == .point2D })
        XCTAssertEqual(try at(plan.makeSession(),[1,2],["x":.integer(-2)]).pointValue?.coordinates, [.integer(-2),.integer(-6)])
        XCTAssertEqual(try at(plan.makeSession(),[1,1],["x":.integer(2)]).pointValue?.coordinates, [.integer(2),.integer(8)])
    }
}
