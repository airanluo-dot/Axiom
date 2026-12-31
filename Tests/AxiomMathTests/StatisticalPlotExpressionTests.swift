import Foundation
import Synchronization
import XCTest
@testable import AxiomMath

final class StatisticalPlotExpressionTests: XCTestCase {
    private final class Counter: Sendable {
        private let storage = Mutex(0)
        func increment() { storage.withLock { $0 += 1 } }
        var value: Int { storage.withLock { $0 } }
    }
    private func plot(_ source: String, engine: MathEngine = .init()) throws -> MathStatisticalPlot {
        let value = try engine.evaluate(source)
        return try XCTUnwrap(value.statisticalPlotValue)
    }

    func testConstructorsRetainTheDataListAndDefaultWidth() throws {
        for kind in MathStatisticalPlot.Kind.allCases {
            let result = try plot(kind.rawValue + "([1/3,2,3])")
            XCTAssertEqual(result.kind, kind)
            XCTAssertEqual(result.data, [.exact(try Rational(1, 3)), .integer(2), .integer(3)])
            XCTAssertEqual(result.binWidth, .integer(1))
            XCTAssertFalse(MathValue.statisticalPlot(result).isExact)
            XCTAssertThrowsError(try MathValue.statisticalPlot(result).requireReal())
        }
    }

    func testOnlyTheWidthArgumentBroadcasts() throws {
        let result = try MathEngine().evaluate("histogram([0,1,2],[[1],[2]])").requireList()
        XCTAssertEqual(result.count, 2)
        for index in 0..<2 {
            let value = try XCTUnwrap(result[index].listValue?.first?.statisticalPlotValue)
            XCTAssertEqual(value.data, [.integer(0), .integer(1), .integer(2)])
            XCTAssertEqual(value.binWidth, .integer(Int64(index + 1)))
        }
        XCTAssertEqual(try MathEngine().evaluate("dotplot([1,2],[])"), .list([]))
        XCTAssertThrowsError(try MathEngine().evaluate("histogram([[1,2],[3,4]])"))
    }

    func testUserOverridesAndExplicitBuiltinHaveDifferentDispatch() throws {
        var engine = MathEngine()
        try engine.define(name: "histogram", parameters: ["L"], expression: "sum(L)")
        XCTAssertEqual(try engine.evaluate("histogram([1,2,3])"), .integer(6))
        XCTAssertEqual(try plot("builtin(histogram,[1,2,3])", engine: engine).data.count, 3)
        XCTAssertEqual(try engine.componentPlan("histogram([1,2,3])", independentVariables: []).components.first?.valueKind, .scalar)
        XCTAssertEqual(try engine.componentPlan("builtin(histogram,[1,2,3])", independentVariables: []).components.first?.valueKind, .statistical2D)
    }

    func testSelectedBranchesUseTheActualDataWithoutSpeculativeCallbacks() throws {
        let calls = Counter()
        var engine = MathEngine()
        engine.registerFunction(name: "observations") { _ in
            calls.increment()
            return .list([.integer(1), .integer(2)])
        }
        let source = "if(true,histogram(observations()),histogram([1/0]))"
        let plan = try engine.componentPlan(source, independentVariables: [])
        XCTAssertEqual(calls.value, 0)
        XCTAssertEqual(plan.components.first?.valueKind, .statistical2D)
        let session = try plan.makeSession()
        let value = try session.evaluate(path: .init())
        XCTAssertEqual(value.statisticalPlotValue?.data, [.integer(1), .integer(2)])
        XCTAssertEqual(calls.value, 1)
        XCTAssertEqual(try engine.evaluate("if(false,histogram(observations()),7)"), .integer(7))
        XCTAssertEqual(calls.value, 1)
    }

    func testComponentFamiliesRetainTheirOriginalPaths() throws {
        let engine = MathEngine()
        let plan = try engine.componentPlan("[histogram([0,1],[1,2]),boxplot([1,2,3])]", independentVariables: [])
        XCTAssertEqual(plan.components.map(\.path.indices), [[1,1], [1,2], [2]])
        XCTAssertTrue(plan.components.allSatisfy { $0.valueKind == .statistical2D })
        let session = try plan.makeSession()
        for component in plan.components {
            let value = try session.evaluate(path: component.path)
            XCTAssertNotNil(value.statisticalPlotValue)
        }
    }

    func testFiniteDomainAndUnrepresentableNonzeroSourcesRemainErrors() throws {
        for expression in ["histogram([1],0)", "dotplot([1],-1)", "boxplot([])", "histogram([true])",
                           "boxplot(matrix([[1,2]]))", "histogram([1],-10^-400)"] {
            XCTAssertThrowsError(try MathEngine().evaluate(expression), expression) {
                XCTAssertEqual(($0 as? MathError)?.code, "domain_error")
            }
        }
        XCTAssertThrowsError(try MathEngine().evaluate("histogram([10^-400])")) {
            XCTAssertEqual(($0 as? MathError)?.code, "resource_limit")
        }
        XCTAssertThrowsError(try MathStatisticalPlot(kind: .histogram, data: [.real(.infinity)]))
        XCTAssertThrowsError(try MathEngine().evaluate("boxplot([1,2],2)")) {
            XCTAssertEqual(($0 as? MathError)?.code, "function_arity")
        }
    }

    func testLargeLegalSourceKeepsAllDigitsAndRealZeroSign() throws {
        let denominator = try BigInteger(10).power(5000)
        let exact = try Rational(denominator + .one, denominator)
        let value = try MathStatisticalPlot(kind: .dotplot, data: [.real(-0.0), .exact(exact)])
        XCTAssertEqual(value.data[0].realValue?.sign, .minus)
        XCTAssertEqual(value.data[1], .exact(exact))
        XCTAssertEqual(try value.exactObservations(), [0, exact])
    }

    func testDecodingRevalidatesTheFullDescriptor() throws {
        let original = try plot("histogram([1/3,2])")
        let encoder = JSONEncoder()
        let data = try encoder.encode(original)
        XCTAssertEqual(try JSONDecoder().decode(MathStatisticalPlot.self, from: data), original)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["data"] = []
        XCTAssertThrowsError(try JSONDecoder().decode(MathStatisticalPlot.self, from: JSONSerialization.data(withJSONObject: object)))
        object["data"] = try JSONSerialization.jsonObject(with: encoder.encode(original.data))
        object["binWidth"] = try JSONSerialization.jsonObject(with: encoder.encode(MathValue.integer(0)))
        XCTAssertThrowsError(try JSONDecoder().decode(MathStatisticalPlot.self, from: JSONSerialization.data(withJSONObject: object)))
    }

    func testDescriptorArithmeticCannotMasqueradeAsAScalarOrMatrix() throws {
        let engine = MathEngine()
        for expression in ["histogram([1,2])+1", "matrix([[boxplot([1,2])]])", "sqrt(dotplot([1]))"] {
            XCTAssertThrowsError(try engine.evaluate(expression))
        }
        let value = try engine.evaluate("[histogram([1]),dotplot([2]),boxplot([3])]")
        XCTAssertEqual(try JSONDecoder().decode(MathValue.self, from: JSONEncoder().encode(value)), value)
    }

    func testWidthFamiliesHaveAnAggregateObservationBudget() throws {
        let data = MathValue.list(Array(repeating: .integer(1), count: 100_000))
        var engine = MathEngine()
        engine.setVariable(name: "L", value: data)
        engine.setVariable(name: "W", value: .list(Array(repeating: .integer(1), count: 11)))
        XCTAssertThrowsError(try engine.evaluate("histogram(L,W)")) {
            XCTAssertEqual(($0 as? MathError)?.code, "resource_limit")
        }
    }
}
