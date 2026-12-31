import Foundation
import XCTest
@testable import AxiomMath

final class ComponentEvaluationTests: XCTestCase {
    private func value(_ session: MathComponentSession, _ path: [Int], _ bindings: [String: MathValue] = [:]) throws -> MathValue {
        try session.evaluate(path: .init(indices: path), bindings: bindings)
    }

    func testBroadcastingKeepsOneBasedNestedAndEmptyListIdentity() throws {
        let engine = MathEngine()
        let plan = try engine.componentPlan("[[1,2],[3]]*x+1", independentVariables: ["x"])
        XCTAssertTrue(plan.isList)
        XCTAssertEqual(plan.components.map(\.path.indices), [[1, 1], [1, 2], [2, 1]])
        XCTAssertEqual(plan.independentSymbols, ["x"])
        let session = try plan.makeSession()
        XCTAssertEqual(try value(session, [1, 1], ["x": .integer(5)]), .integer(6))
        XCTAssertEqual(try value(session, [1, 2], ["x": .integer(5)]), .integer(11))
        XCTAssertEqual(try value(session, [2, 1], ["x": .integer(5)]), .integer(16))
        XCTAssertEqual(session.evaluationCount, 3)
        let empty = try engine.componentPlan("[]", independentVariables: ["x"])
        let singleton = try engine.componentPlan("[x]", independentVariables: ["x"])
        let scalar = try engine.componentPlan("x", independentVariables: ["x"])
        XCTAssertTrue(empty.isList); XCTAssertTrue(empty.components.isEmpty)
        XCTAssertTrue(singleton.isList); XCTAssertEqual(singleton.components.map(\.path.indices), [[1]])
        XCTAssertFalse(scalar.isList); XCTAssertEqual(scalar.components.map(\.path.indices), [[]])
        XCTAssertThrowsError(try engine.componentPlan("[x,x^2]", independentVariables: ["x"], maximumComponents: 1))
        XCTAssertThrowsError(try engine.componentPlan("[1,2]+[3]", independentVariables: []))
    }

    func testOneUndefinedMemberDoesNotEraseAnIndependentValidMember() throws {
        let plan = try MathEngine().componentPlan("[sqrt(x),ln(x),1/x]", independentVariables: ["x"])
        let session = try plan.makeSession()
        XCTAssertEqual(try value(session, [1], ["x": .integer(0)]).requireReal(), 0)
        XCTAssertThrowsError(try value(session, [2], ["x": .integer(0)]))
        XCTAssertThrowsError(try value(session, [3], ["x": .integer(0)]))
        XCTAssertEqual(try value(session, [1], ["x": .integer(4)]).requireReal(), 2, accuracy: 1e-14)
        XCTAssertEqual(try value(session, [2], ["x": .integer(4)]).requireReal(), Foundation.log(Double(4)), accuracy: 1e-14)
        XCTAssertEqual(try value(session, [3], ["x": .integer(4)]), .exact(try Rational(1, 4)))
        XCTAssertEqual(session.evaluationCount, 6, "Failed members still consume the shared evaluation budget")
    }

    func testPiecewiseStructuralUnionKeepsMissingPathsInsteadOfRenumbering() throws {
        let plan = try MathEngine().componentPlan("if(x<0,[x,-x],[x^2])+1", independentVariables: ["x"])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1], [2]])
        let session = try plan.makeSession()
        XCTAssertEqual(try value(session, [1], ["x": .integer(-3)]), .integer(-2))
        XCTAssertEqual(try value(session, [2], ["x": .integer(-3)]), .integer(4))
        XCTAssertEqual(try value(session, [1], ["x": .integer(3)]), .integer(10))
        XCTAssertThrowsError(try value(session, [2], ["x": .integer(3)])) { error in
            guard case MathError.domain = error else { return XCTFail("A missing branch member must be an explicit domain hole: \(error)") }
        }
        XCTAssertThrowsError(try MathEngine().componentPlan("if(x<0,x,[x])", independentVariables: ["x"])) { error in
            guard case MathError.unsupported = error else { return XCTFail("Mixed scalar/list rank cannot invent a stable component path") }
        }
    }

    func testUserFunctionGlobalsDoNotCaptureCallerParametersAndWithIsSimultaneous() throws {
        var engine = MathEngine()
        engine.setVariable(name: "x", value: .integer(100))
        engine.setVariable(name: "a", value: .integer(10))
        engine.setVariable(name: "b", value: .integer(20))
        try engine.defineAll([
            .init(name: "g", parameters: [], expression: "x"),
            .init(name: "f", parameters: ["x"], expression: "[g()+x,2*x]"),
            .init(name: "h", parameters: ["s"], expression: "(s,t+s)")
        ])
        let plan = try engine.componentPlan("f(t)", independentVariables: ["x", "t"])
        XCTAssertEqual(plan.independentSymbols, ["t"])
        let session = try plan.makeSession()
        XCTAssertEqual(try value(session, [1], ["t": .integer(3)]), .integer(103))
        XCTAssertEqual(try value(session, [2], ["t": .integer(3)]), .integer(6))
        let scoped = try engine.componentPlan("f(2) with x=3", independentVariables: ["x", "t"])
        XCTAssertTrue(scoped.independentSymbols.isEmpty)
        XCTAssertEqual(try value(scoped.makeSession(), [1]), .integer(5))
        let simultaneous = try engine.componentPlan("[a,b] with a=b,b=a", independentVariables: [])
        let swap = try simultaneous.makeSession()
        XCTAssertEqual(try value(swap, [1]), .integer(20)); XCTAssertEqual(try value(swap, [2]), .integer(10))
        let freeParameter = try engine.componentPlan("h(1)", independentVariables: ["t"])
        XCTAssertEqual(freeParameter.components[0].valueKind, .point2D)
        XCTAssertEqual(freeParameter.components[0].independentSymbols, ["t"])
        let point = try XCTUnwrap(value(freeParameter.makeSession(), [], ["t": .integer(4)]).pointValue)
        XCTAssertEqual(point.coordinates, [.integer(1), .integer(5)])
    }

    func testLiteralConditionsDoNotInspectUnreachableShapesOrUndefinedSymbols() throws {
        let engine = MathEngine()
        let plan = try engine.componentPlan("if(1<2,[x],range(1,2,0))", independentVariables: ["x"])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1]])
        XCTAssertEqual(try value(plan.makeSession(), [1], ["x": .integer(4)]), .integer(4))
        let skipped = try engine.componentPlan("(1>2) and (1/0=0)", independentVariables: [])
        XCTAssertEqual(try value(skipped.makeSession(), []), .boolean(false))
        let unknown = try engine.componentPlan("if(1<2,x,missing)", independentVariables: ["x"])
        XCTAssertEqual(try value(unknown.makeSession(), [], ["x": .integer(3)]), .integer(3))
    }

    func testPointBroadcastAndNativeDataArgumentMetadataUseTheSharedDispatcher() throws {
        var engine = MathEngine()
        engine.registerFunction(name: "offsetByData", broadcast: .arguments([0])) { values in
            let data = try values[1].requireList().map { try $0.requireReal() }
            return .real(try values[0].requireReal() + data.reduce(0, +))
        }
        let plan = try engine.componentPlan("point(t,offsetByData([1,2]*t,[10,20]))", independentVariables: ["t"])
        XCTAssertEqual(plan.components.map(\.valueKind), [.point2D, .point2D])
        let session = try plan.makeSession()
        let first = try XCTUnwrap(value(session, [1], ["t": .integer(2)]).pointValue)
        let second = try XCTUnwrap(value(session, [2], ["t": .integer(2)]).pointValue)
        XCTAssertEqual(try first.coordinates.map { try $0.requireReal() }, [2, 32])
        XCTAssertEqual(try second.coordinates.map { try $0.requireReal() }, [2, 34])
        engine.registerFunction(name: "sin", broadcast: .all) { values in .real(try values[0].requireReal() + 10) }
        let overridden = try engine.componentPlan("[sin(x),builtin(sin,x)]", independentVariables: ["x"]).makeSession()
        XCTAssertEqual(try value(overridden, [1], ["x": .integer(0)]).requireReal(), 10)
        XCTAssertEqual(try value(overridden, [2], ["x": .integer(0)]).requireReal(), 0)
    }

    func testFunctionArgumentIsEvaluatedOnceAndUnusedScalarArgumentsStayEager() throws {
        let counter = ComponentCallCounter()
        var engine = MathEngine()
        engine.registerFunction(name: "observe") { values in
            counter.increment()
            return .real(try values[0].requireReal() + 1)
        }
        try engine.define(name: "twice", parameters: ["a"], expression: "a+a")
        try engine.define(name: "discard", parameters: ["a"], expression: "1")
        let plan = try engine.componentPlan("twice(observe(x))", independentVariables: ["x"])
        XCTAssertEqual(counter.count, 0, "The planner must not probe a coordinate to infer shape")
        XCTAssertEqual(try value(plan.makeSession(), [], ["x": .integer(2)]).requireReal(), 6)
        XCTAssertEqual(counter.count, 1)
        let unused = try engine.componentPlan("[discard(1/x),x]", independentVariables: ["x"]).makeSession()
        XCTAssertThrowsError(try value(unused, [1], ["x": .integer(0)]))
        XCTAssertEqual(try value(unused, [2], ["x": .integer(0)]), .integer(0))
    }

    func testOneBasedSelectionFiltersSlicesAndSortingKeepRealSourceMembership() throws {
        let engine = MathEngine()
        let selected = try engine.componentPlan("[sqrt(x),ln(x)][1]", independentVariables: ["x"])
        XCTAssertFalse(selected.isList)
        XCTAssertEqual(try value(selected.makeSession(), [], ["x": .integer(0)]).requireReal(), 0)
        let onlyNeeded = try engine.componentPlan("[x,t][1]", independentVariables: ["x", "t"])
        XCTAssertEqual(onlyNeeded.independentSymbols, ["x"])
        let nested = try engine.componentPlan("[[1,2],3][1]", independentVariables: [])
        XCTAssertEqual(nested.components.map(\.path.indices), [[1], [2]])
        let filtered = try engine.componentPlan("[10,20,30][[x>0,true,x<0]]", independentVariables: ["x"])
        let filterSession = try filtered.makeSession()
        XCTAssertEqual(try value(filterSession, [1], ["x": .integer(-1)]), .integer(20))
        XCTAssertEqual(try value(filterSession, [2], ["x": .integer(-1)]), .integer(30))
        XCTAssertThrowsError(try value(filterSession, [3], ["x": .integer(-1)]))
        let sliced = try engine.componentPlan("slice([10,20,30],1,x)", independentVariables: ["x"]).makeSession()
        XCTAssertEqual(try value(sliced, [2], ["x": .integer(2)]), .integer(20))
        XCTAssertThrowsError(try value(sliced, [3], ["x": .integer(2)]))
        let sorted = try engine.componentPlan("sort([10,20,30],[x,0,-x])", independentVariables: ["x"]).makeSession()
        XCTAssertEqual(try value(sorted, [1], ["x": .integer(2)]), .integer(30))
        XCTAssertEqual(try value(sorted, [3], ["x": .integer(2)]), .integer(10))
    }

    func testComprehensionsAndFiniteSequencesUseLexicalBindersAndKeepExactValues() throws {
        var engine = MathEngine()
        engine.setVariable(name: "a", value: .integer(100))
        try engine.define(name: "globalA", parameters: [], expression: "a")
        let source = "[a*t,globalA()+b] for a=[1,2],b=[10,20]"
        let plan = try engine.componentPlan(source, independentVariables: ["t", "a", "b"])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1, 1], [1, 2], [2, 1], [2, 2], [3, 1], [3, 2], [4, 1], [4, 2]])
        XCTAssertEqual(plan.independentSymbols, ["t"])
        let session = try plan.makeSession()
        XCTAssertEqual(try value(session, [3, 1], ["t": .integer(7)]), .integer(14))
        XCTAssertEqual(try value(session, [3, 2], ["t": .integer(7)]), .integer(110))
        let sequence = try engine.componentPlan("sequence(k*x,k,1,3)", independentVariables: ["x"]).makeSession()
        XCTAssertEqual(try value(sequence, [3], ["x": .exact(try Rational(1, 3))]), .integer(1))
        let reduction = try engine.componentPlan("sum(k*x,k,1,1000)", independentVariables: ["x"]).makeSession()
        XCTAssertEqual(try value(reduction, [], ["x": .integer(2)]), .integer(1_001_000))
        XCTAssertThrowsError(try engine.componentPlan("sequence(k,k,1,x)", independentVariables: ["x"])) { error in
            guard case MathError.unsupported = error else { return XCTFail("Dynamic unbounded shape must be explicit") }
        }
        XCTAssertThrowsError(try engine.componentPlan("range(1,x)", independentVariables: ["x"]))
    }

    func testBoundListsCanChangeValuesButCannotSilentlyChangeTheirShape() throws {
        var engine = MathEngine()
        engine.setVariable(name: "L", value: .list([.integer(2), .integer(3)]))
        engine.setVariable(name: "a", value: .integer(5))
        let plan = try engine.componentPlan("L*x+a", independentVariables: ["x", "a"])
        XCTAssertEqual(plan.independentSymbols, ["x"])
        let session = try plan.makeSession()
        XCTAssertEqual(try value(session, [2], ["x": .integer(4), "a": .integer(7)]), .integer(19))
        XCTAssertEqual(try value(session, [2], ["x": .integer(4), "L": .list([.integer(1), .integer(8)])]), .integer(37))
        XCTAssertThrowsError(try value(session, [1], ["x": .integer(4), "L": .list([.integer(1)])])) { error in
            guard case MathError.unsupported = error else { return XCTFail("Changing shape must propagate, not become a plotted domain hole") }
        }
        let pi = try engine.componentPlan("[pi,builtin(pi)]", independentVariables: []).makeSession()
        XCTAssertEqual(try value(pi, [1], ["pi": .integer(3)]), .integer(3))
        XCTAssertEqual(try value(pi, [2], ["pi": .integer(3)]).requireReal(), Double.pi)
    }

    func testDerivativeAndIntegralUseActualFunctionGlobalsAndSharedNumericalKernel() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["s"], expression: "a*s^2")
        let derivative = try engine.componentPlan("f'(2)", independentVariables: ["a"])
        XCTAssertEqual(derivative.independentSymbols, ["a"])
        XCTAssertEqual(try value(derivative.makeSession(), [], ["a": .integer(3)]).requireReal(), 12, accuracy: 1e-12)
        let integral = try engine.componentPlan("[integral(t^2,t,0,x),x^2]", independentVariables: ["x", "t"])
        XCTAssertEqual(integral.independentSymbols, ["x"])
        let session = try integral.makeSession()
        XCTAssertEqual(try value(session, [1], ["x": .integer(3)]).requireReal(), 9, accuracy: 1e-10)
        XCTAssertEqual(try value(session, [2], ["x": .integer(3)]), .integer(9))
        XCTAssertGreaterThan(session.stepCount, 10)
    }

    func testStaticSpatialKindsRequireActualTypesAndKnownCoordinateDimensions() throws {
        let plan = try MathEngine().componentPlan("[segment((0,0),(1,1)),sphere((0,0,0),2),2*vector(1,2)]", independentVariables: ["x", "y", "z"])
        XCTAssertEqual(plan.components.map(\.valueKind), [.spatial2D, .spatial3D, .spatial2D])
        XCTAssertTrue(plan.independentSymbols.isEmpty)
        let session = try plan.makeSession()
        XCTAssertEqual(try value(session, [1]).spatialValue?.dimension, 2)
        XCTAssertEqual(try value(session, [2]).sphereValue?.radius, .integer(2))
        XCTAssertEqual(try value(session, [3]).vectorValue?.end.coordinates, [.integer(2), .integer(4)])
    }

    func testAllComponentsShareEvaluationAndStepBudgets() throws {
        let plan = try MathEngine().componentPlan("[x+1,x^2]", independentVariables: ["x"])
        let calls = try plan.makeSession(maximumEvaluations: 2)
        _ = try value(calls, [1], ["x": .integer(2)])
        _ = try value(calls, [2], ["x": .integer(2)])
        XCTAssertThrowsError(try value(calls, [1], ["x": .integer(3)])) { error in
            guard case MathError.resourceLimit = error else { return XCTFail("Expected the shared evaluation budget") }
        }
        XCTAssertEqual(calls.evaluationCount, 2)
        let steps = try plan.makeSession(maximumSteps: 4, maximumEvaluations: 100)
        _ = try value(steps, [1], ["x": .integer(2)])
        XCTAssertThrowsError(try value(steps, [2], ["x": .integer(2)])) { error in
            guard case MathError.resourceLimit = error else { return XCTFail("Step budget must not reset for the next component") }
        }
        var opaque = MathEngine()
        opaque.registerFunction(name: "dynamic") { values in .list(Array(repeating: .integer(1), count: Int(try values[0].requireReal()))) }
        let unknown = try opaque.componentPlan("dynamic(x)", independentVariables: ["x"]).makeSession()
        XCTAssertThrowsError(try value(unknown, [], ["x": .integer(2)])) { error in
            guard case MathError.unsupported = error else { return XCTFail("An opaque dynamic shape cannot be sampled as a scalar") }
        }
    }
}

private final class ComponentCallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func increment() { lock.lock(); defer { lock.unlock() }; value += 1 }
    var count: Int { lock.lock(); defer { lock.unlock() }; return value }
}

@MainActor final class ComponentCancellationTests: XCTestCase {
    func testActualCancellationBetweenComponentSamplesIsNotADomainHole() async throws {
        let operation = Task.detached { () throws -> (Int, Bool) in
            let plan = try MathEngine().componentPlan("[x,x^2]", independentVariables: ["x"])
            let session = try plan.makeSession()
            do {
                for index in 0..<10_000 {
                    if index == 128 { withUnsafeCurrentTask { $0?.cancel() } }
                    _ = try session.evaluate(path: .init(indices: [index % 2 + 1]), variables: ["x": Double(index)])
                }
                return (session.evaluationCount, false)
            } catch is CancellationError { return (session.evaluationCount, true) }
        }
        let result = try await operation.value
        XCTAssertEqual(result.0, 128)
        XCTAssertTrue(result.1)
    }
}
