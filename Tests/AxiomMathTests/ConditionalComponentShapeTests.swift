import Foundation
import XCTest
@testable import AxiomMath

private final class ShapeCallbackCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    func increment() { lock.lock(); defer { lock.unlock() }; calls += 1 }
    var count: Int { lock.lock(); defer { lock.unlock() }; return calls }
}

final class ConditionalComponentShapeTests: XCTestCase {
    private func at(_ session: MathComponentSession, _ path: [Int], _ bindings: [String: MathValue] = [:]) throws -> MathValue {
        try session.evaluate(path: .init(indices: path), bindings: bindings)
    }

    func testLiteralControlRetainsExtraDimensionsAndScalarSibling() throws {
        let plan = try MathEngine().componentPlan("if([true,false],[[x,2*x],[3*x,4*x]],0)", independentVariables: ["x"])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1, 1], [1, 2], [2]])
        let session = try plan.makeSession()
        for x: Int64 in [-2, 0, 3] {
            XCTAssertEqual(try at(session, [1, 1], ["x": .integer(x)]), .integer(x))
            XCTAssertEqual(try at(session, [1, 2], ["x": .integer(x)]), .integer(2 * x))
            XCTAssertEqual(try at(session, [2]), .integer(0))
        }
    }

    func testCoordinateDependentControlSelectsBetweenTheSameNestedShape() throws {
        let source = "if([x<0,x>=0],[[x,2*x],[3*x,4*x]],[[5*x,6*x],[7*x,8*x]])"
        let engine = MathEngine(), plan = try engine.componentPlan(source, independentVariables: ["x"])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1, 1], [1, 2], [2, 1], [2, 2]])
        let session = try plan.makeSession()
        for (x, expected): (Int64, [Int64]) in [(-2, [-2,-4,-14,-16]), (0,[0,0,0,0]), (3,[15,18,9,12])] {
            for (component, answer) in zip(plan.components, expected) {
                XCTAssertEqual(try at(session, component.path.indices, ["x": .integer(x)]), .integer(answer))
            }
        }
    }

    func testRequestedExtraLeafDoesNotEvaluateItsSiblingOrAnUnselectedBranch() throws {
        let counter = ShapeCallbackCounter()
        var engine = MathEngine()
        engine.registerFunction(name: "observe") { _ in counter.increment(); return .integer(11) }
        let plan = try engine.componentPlan("if([true,false],[[observe(),1/0],missing],[[missing,missing],[7,8]])", independentVariables: [])
        XCTAssertEqual(counter.count, 0)
        XCTAssertEqual(plan.components.map(\.path.indices), [[1, 1], [1, 2], [2, 1], [2, 2]])
        let session = try plan.makeSession()
        XCTAssertEqual(try at(session, [2, 1]), .integer(7))
        XCTAssertEqual(counter.count, 0)
        XCTAssertEqual(try at(session, [1, 1]), .integer(11))
        XCTAssertEqual(counter.count, 1)
        XCTAssertThrowsError(try at(session, [1, 2])) { error in XCTAssertEqual((error as? MathError)?.code, "division_by_zero") }
        XCTAssertEqual(counter.count, 1)
    }

    func testCapturedListsAndUserFunctionBodiesAreInspectedWithoutExecutingCalls() throws {
        let counter = ShapeCallbackCounter()
        var engine = MathEngine()
        engine.setVariable(name: "data", value: .list([.list([.integer(1),.integer(2)]),.list([.integer(3),.integer(4)])]))
        try engine.define(name: "pair", parameters: ["t"], expression: "[t,2*t]")
        engine.registerFunction(name: "unused") { _ in counter.increment(); return .list([.integer(9)]) }
        let source = "if([true,false],[pair(x),unused()],data)"
        let plan = try engine.componentPlan(source, independentVariables: ["x"])
        XCTAssertEqual(counter.count, 0)
        XCTAssertEqual(plan.components.map(\.path.indices), [[1,1],[1,2],[2,1],[2,2]])
        let session = try plan.makeSession()
        XCTAssertEqual(try at(session,[1,2],["x":.integer(3)]), .integer(6))
        XCTAssertEqual(try at(session,[2,2]), .integer(4))
        XCTAssertEqual(counter.count, 0)
        XCTAssertThrowsError(try at(session,[2,2],["data":.list([.integer(1),.integer(2)])])) { error in
            XCTAssertEqual((error as? MathError)?.code, "unsupported_operation")
        }
    }

    func testLogicalListsAndPiecewiseResultsKeepAdditionalPaths() throws {
        let logical = try MathEngine().componentPlan("[true,false] and [[x>0,x<0],missing]", independentVariables: ["x"])
        XCTAssertEqual(logical.components.map(\.path.indices), [[1,1],[1,2],[2]])
        let session = try logical.makeSession()
        XCTAssertEqual(try at(session,[1,1],["x":.integer(2)]), .boolean(true))
        XCTAssertEqual(try at(session,[1,2],["x":.integer(2)]), .boolean(false))
        XCTAssertEqual(try at(session,[2]), .boolean(false))
        let piecewise = try MathEngine().componentPlan("{[x<0,x>=0]:[[x,2*x],[3*x,4*x]],[[5*x,6*x],[7*x,8*x]]}", independentVariables: ["x"])
        XCTAssertEqual(piecewise.components.map(\.path.indices), [[1,1],[1,2],[2,1],[2,2]])
        XCTAssertEqual(try at(piecewise.makeSession(),[2,2],["x":.integer(-2)]), .integer(-16))
    }

    func testUnknownNativeRanksAndChangingKnownRanksRemainExplicit() throws {
        let counter = ShapeCallbackCounter()
        var engine = MathEngine()
        engine.registerFunction(name: "opaque") { _ in counter.increment(); return .list([.integer(1),.integer(2)]) }
        let opaque = try engine.componentPlan("if([true,false],opaque(),0)", independentVariables: [])
        XCTAssertEqual(counter.count, 0)
        XCTAssertEqual(try at(opaque.makeSession(),[2]), .integer(0))
        XCTAssertEqual(counter.count, 0)
        // The opaque result is zipped against the two-element condition, so
        // the demanded first member is an ordinary scalar without a guessed axis.
        XCTAssertEqual(try at(opaque.makeSession(),[1]), .integer(1))
        XCTAssertEqual(counter.count, 1)
        let changing = try engine.componentPlan("if([x>0],[[1,2]],0)", independentVariables: ["x"]).makeSession()
        XCTAssertEqual(try at(changing,[1],["x":.integer(-1)]), .integer(0))
        XCTAssertThrowsError(try at(changing,[1],["x":.integer(1)])) { error in
            XCTAssertEqual((error as? MathError)?.code, "unsupported_operation")
        }
    }

    func testEmptyDimensionsDoNotEraseArityDomainsOrEagerFunctionArguments() throws {
        let engine = MathEngine()
        let empty = try engine.componentPlan("if([true,false],[[],missing],0)", independentVariables: [])
        XCTAssertEqual(empty.components.map(\.path.indices), [[2]])
        XCTAssertEqual(try at(empty.makeSession(),[2]), .integer(0))
        for (source, code) in [
            ("if([true],sin([[]],9),0)", "function_arity"),
            ("if([true],onDomain(1/0,[[]]),0)", "division_by_zero"),
            ("if([1],[[]],[[]])", "domain_error")
        ] {
            let plan = try engine.componentPlan(source, independentVariables: [])
            XCTAssertFalse(plan.components.isEmpty, source)
            XCTAssertThrowsError(try at(plan.makeSession(),[1])) { error in XCTAssertEqual((error as? MathError)?.code, code, source) }
        }
        var functions = MathEngine()
        try functions.define(name: "empty", parameters: ["unused"], expression: "[[]]")
        let eager = try functions.componentPlan("if([true],empty(1/0),0)", independentVariables: []).makeSession()
        XCTAssertThrowsError(try at(eager,[1])) { error in XCTAssertEqual((error as? MathError)?.code, "division_by_zero") }
    }

    func testKnownPointLeavesAndReversedRaggedStructureRetainKindsAndPaths() throws {
        let point = try MathEngine().componentPlan("if([true],[(x,x+1)+(1,2)],0)", independentVariables:["x"])
        XCTAssertEqual(point.components.first?.valueKind, .point2D)
        XCTAssertEqual(try at(point.makeSession(),[1],["x":.integer(2)]).pointValue?.coordinates, [.integer(3),.integer(5)])
        let reverse = try MathEngine().componentPlan("if([true,false],reverse([0,[x,2*x]]),0)", independentVariables:["x"])
        XCTAssertEqual(reverse.components.map(\.path.indices), [[1,1],[1,2],[2]])
        XCTAssertEqual(try at(reverse.makeSession(),[1,2],["x":.integer(3)]), .integer(6))
    }
    func testBooleanBuiltinShapeProofsRejectChangedFallbackBindings() throws {
        let plan = try MathEngine().componentPlan("if([true,false],[[1,2],missing],0)", independentVariables: [])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1,1],[1,2],[2]])
        let session = try plan.makeSession()
        XCTAssertEqual(try at(session,[1,2],["true":.boolean(true)]), .integer(2))
        XCTAssertThrowsError(try at(session,[1,2],["true":.boolean(false)])) { error in
            XCTAssertEqual((error as? MathError)?.code, "unsupported_operation")
        }
        var shadowed = MathEngine()
        shadowed.setVariable(name: "true", value: .boolean(false))
        let dynamic = try shadowed.componentPlan("if([true],[[1,2]],[[3,4]])", independentVariables: []).makeSession()
        XCTAssertEqual(try at(dynamic,[1,2]), .integer(4))
        XCTAssertEqual(try at(dynamic,[1,2],["true":.boolean(true)]), .integer(2))
    }

}
