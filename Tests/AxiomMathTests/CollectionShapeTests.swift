import Foundation
import XCTest
@testable import AxiomMath

private final class ShapeObserver: @unchecked Sendable {
    private let lock = NSLock()
    private var observed = 0
    func observe() { lock.lock(); defer { lock.unlock() }; observed += 1 }
    var count: Int { lock.lock(); defer { lock.unlock() }; return observed }
}

final class CollectionShapeTests: XCTestCase {
    private func evaluate(_ session: MathComponentSession, _ path: [Int], _ x: Int64) throws -> MathValue {
        try session.evaluate(path: .init(indices: path), bindings: ["x": .integer(x)])
    }

    func testNestedCollectionsKeepTheSameShapeAsSharedEvaluation() throws {
        let engine = MathEngine()
        for source in [
            "if([true],[repeat([2*x,3*x],[2,1])],1/0)",
            "if([true],[repeat(x,3)],missing)",
            "if([true],[join(x,2*x,[3*x])],missing)",
            "if([true],[sequence(k*x,k,6,2,-2)],missing)",
            "if([true],[[1,3...5]*x],missing)",
            "if([true],[[x,2*x][[2,1,2]]],missing)",
            "if([true],[slice([x,2*x,3*x,4*x],2)],missing)",
            "if([true],[k*x for k=[1,2,3]],missing)",
            "{[x<0]:[repeat(x,3)],[range(1,3)*x]}"
        ] {
            let plan = try engine.componentPlan(source, independentVariables: ["x"])
            XCTAssertEqual(plan.components.map(\.path.indices), [[1,1],[1,2],[1,3]], source)
            let session = try plan.makeSession()
            for x: Int64 in [-3, 0, 4] {
                let direct = try engine.evaluate(source, bindings: ["x": .integer(x)]).requireList()
                let items = try XCTUnwrap(direct.first?.listValue)
                XCTAssertEqual(items.count, 3)
                XCTAssertEqual(try plan.components.map { try evaluate(session, $0.path.indices, x) }, items, source)
            }
        }
    }

    func testPlanningNeverRunsInactiveCountsCallbacksOrElementValues() throws {
        let calls = ShapeObserver()
        var engine = MathEngine()
        engine.registerFunction(name: "observe") { _ in calls.observe(); return .integer(4) }
        let plan = try engine.componentPlan(
            "if([x<0],[repeat(observe(),2)],[join(x,2*x)])", independentVariables: ["x"])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1,1],[1,2]])
        XCTAssertEqual(calls.count, 0)
        let session = try plan.makeSession()
        XCTAssertEqual(try evaluate(session, [1,1], 1), .integer(1))
        XCTAssertEqual(try evaluate(session, [1,2], 1), .integer(2))
        XCTAssertEqual(calls.count, 0)
        XCTAssertEqual(try evaluate(session, [1,1], -1), .integer(4))
        XCTAssertEqual(calls.count, 1)
        let inactive = try engine.componentPlan("if([true],[sequence(k*x,k,1,2)],[repeat(1/0,observe())])",
                                                 independentVariables: ["x"])
        XCTAssertEqual(try evaluate(inactive.makeSession(), [1,2], 3), .integer(6))
        XCTAssertEqual(calls.count, 1)
    }

    func testInvalidAndEmptyComputedCollectionsCannotLoseValidation() throws {
        let engine = MathEngine()
        for (source, error) in [
            ("if([true],[repeat(1/0,0)],missing)", "division_by_zero"),
            ("if([true],[range(1,3,0)],missing)", "domain_error"),
            ("if([true],[[x,2*x][[0,2]]],missing)", "domain_error"),
            ("if([true],[sequence(k*x,k,1,2,0)],missing)", "domain_error")
        ] {
            let plan = try engine.componentPlan(source, independentVariables: ["x"])
            let component = try XCTUnwrap(plan.components.first, source)
            XCTAssertThrowsError(try evaluate(plan.makeSession(), component.path.indices, 2), source) {
                XCTAssertEqual(($0 as? MathError)?.code, error, source)
            }
        }
        XCTAssertThrowsError(try engine.componentPlan("if([true],[repeat(repeat(x,5000),5000)],missing)",
                                                       independentVariables: ["x"])) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
    }

    func testLexicalComprehensionShapeAndShadowedCollectionNames() throws {
        var engine = MathEngine()
        try engine.define(name: "repeat", parameters: ["u", "n"], expression: "[u,3*u]")
        let override = try engine.componentPlan("if([true],[repeat(x,8)],missing)", independentVariables: ["x"])
        XCTAssertEqual(override.components.map(\.path.indices), [[1,1],[1,2]])
        XCTAssertEqual(try evaluate(override.makeSession(), [1,2], 5), .integer(15))
        let builtin = try engine.componentPlan("if([true],[builtin(repeat,x,3)],missing)", independentVariables: ["x"])
        XCTAssertEqual(builtin.components.map(\.path.indices), [[1,1],[1,2],[1,3]])
        XCTAssertEqual(try evaluate(builtin.makeSession(), [1,3], 5), .integer(5))
        let points = try engine.componentPlan("if([true],[(t,t*x) for t=[2,3]],missing)", independentVariables: ["x"])
        XCTAssertEqual(points.components.map(\.valueKind), [.point2D, .point2D])
        XCTAssertEqual(try evaluate(points.makeSession(), [1,2], 4).pointValue?.coordinates, [.integer(3),.integer(12)])
    }

    func testVariableFrequenciesAndUniqueRespectActualLengthWithoutSampling() throws {
        let engine = MathEngine()
        let plan = try engine.componentPlan("repeat(x,if(x<0,2,3))", independentVariables: ["x"])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1],[2],[3]])
        XCTAssertFalse(plan.diagnostics.isEmpty)
        let session = try plan.makeSession()
        XCTAssertEqual(try evaluate(session, [2], -1), .integer(-1))
        XCTAssertThrowsError(try evaluate(session, [3], -1))
        XCTAssertEqual(try evaluate(session, [3], 4), .integer(4))
        let unique = try engine.componentPlan("unique([x,-x,x])", independentVariables: ["x"])
        XCTAssertEqual(unique.components.map(\.path.indices), [[1],[2]])
        let distinct = try unique.makeSession()
        XCTAssertEqual(try evaluate(distinct, [1], 0), .integer(0))
        XCTAssertThrowsError(try evaluate(distinct, [2], 0))
        XCTAssertEqual(try evaluate(distinct, [2], 3), .integer(-3))
        XCTAssertThrowsError(try engine.componentPlan("repeat(x,x)", independentVariables: ["x"]))
        XCTAssertThrowsError(try engine.componentPlan("repeat(x,if(x>0,1,3))", independentVariables: ["x"], maximumComponents: 2))
        XCTAssertThrowsError(try engine.componentPlan("range(1,x)", independentVariables: ["x"]))
        for expression in ["count(unique([x,-x]))", "sum(unique([x,x]))", "mean(repeat(x,if(x<0,1,3)))",
                           "total(repeat(x,if(x>0,2,0)))"] {
            let reduced = try engine.componentPlan(expression, independentVariables: ["x"]).makeSession()
            for x: Int64 in [-1,0,2] {
                let direct = try engine.evaluate(expression, bindings: ["x": .integer(x)])
                XCTAssertEqual(try evaluate(reduced, [], x), direct, expression)
            }
        }
        XCTAssertThrowsError(try engine.componentPlan("sum(repeat([x,2*x],if(x>0,1,2)))", independentVariables: ["x"]))
    }

    func testChangingScalarReductionsRespectEmptyCollectionsAndRejectNestedShapes() throws {
        let engine = MathEngine()
        let list = "repeat(x,if(x<0,0,3))"
        for (name, positive, empty) in [("sum", 6, 0), ("total", 6, 0), ("product", 8, 1), ("mean", 2, 0)] {
            let plan = try engine.componentPlan("\(name)(\(list))", independentVariables: ["x"])
            let session = try plan.makeSession()
            XCTAssertEqual(try evaluate(session, [], 2), .integer(Int64(positive)), name)
            if name == "mean" {
                XCTAssertThrowsError(try evaluate(session, [], -1))
            } else {
                XCTAssertEqual(try evaluate(session, [], -1), .integer(Int64(empty)), name)
            }
            XCTAssertEqual(try evaluate(session, [], 2), .integer(Int64(positive)), name)
            let nested = "\(name)(repeat([x,x+1],if(x<0,1,3)))"
            XCTAssertThrowsError(try engine.componentPlan(nested, independentVariables: ["x"])) { error in
                guard case MathError.unsupported = error else {
                    return XCTFail("Expected a structural limitation for \(name), got \(error)")
                }
            }
        }
    }

    func testUnselectedPositionsNeverStandInForAnActualListArgument() throws {
        var engine = MathEngine()
        try engine.define(name: "info", parameters: ["a"], expression: "if([true],[[count(a),total(a)]],1/0)")
        let plan = try engine.componentPlan("info(unique([x,-x]))", independentVariables: ["x"])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1,1],[1,2]])
        let session = try plan.makeSession()
        XCTAssertEqual(try evaluate(session, [1,1], 0), .integer(1))
        XCTAssertEqual(try evaluate(session, [1,2], 0), .integer(0))
        XCTAssertEqual(try evaluate(session, [1,1], -3), .integer(2))
        XCTAssertEqual(try evaluate(session, [1,2], -3), .integer(0))
    }
}
