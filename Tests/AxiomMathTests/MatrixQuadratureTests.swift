import Foundation
import XCTest
@testable import AxiomMath

private final class MatrixQuadratureLog: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Double] = []
    @discardableResult func append(_ value: Double) -> Int {
        lock.lock()
        defer { lock.unlock() }
        values.append(value)
        return values.count
    }
    var samples: [Double] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

final class MatrixQuadratureTests: XCTestCase {
    private func report(_ result: FiniteIntegralResult) throws -> MatrixIntegralResult {
        guard case .matrix(let report) = result else { throw MathError.notReal("Expected a typed matrix integral") }
        return report
    }

    private func scalar(_ result: MatrixIntegralResult, _ i: Int, _ j: Int) throws -> Double {
        let matrix = try XCTUnwrap(result.value?.matrixValue)
        return try matrix[i, j].requireReal()
    }

    func testEveryMatrixEntrySharesOneAdaptiveGridAndNoExtraTypeProbe() throws {
        let log = MatrixQuadratureLog()
        var engine = MathEngine()
        engine.registerFunction(name: "measured") { arguments in
            let t = try arguments[0].requireReal()
            log.append(t)
            return .matrix(try MathMatrix([[.real(t), .real(2 * t)], [.real(0), .real(t * t)]]))
        }
        let result = try report(engine.integrateFinite("measured(t)", variable: "t", lower: 0, upper: 1))
        XCTAssertTrue(result.converged)
        XCTAssertEqual(result.expression, "measured(t)")
        XCTAssertEqual(result.variable, "t")
        XCTAssertFalse(result.isProven)
        XCTAssertEqual(result.evaluations, 5 * (16 + 17))
        XCTAssertEqual(log.samples.count, result.evaluations)
        XCTAssertEqual(log.samples.prefix(5).map { $0 }, [0, 1.0/32, 1.0/16, 1.0/64, 3.0/64])
        XCTAssertEqual(result.entryEvaluations, result.evaluations * 4)
        XCTAssertEqual(try scalar(result, 0, 0), 0.5, accuracy: 1e-14)
        XCTAssertEqual(try scalar(result, 0, 1), 1, accuracy: 1e-14)
        XCTAssertEqual(try scalar(result, 1, 0), 0)
        XCTAssertEqual(try scalar(result, 1, 1), 1.0/3, accuracy: 1e-14)
        let errors = try XCTUnwrap(result.estimatedError)
        XCTAssertEqual(errors.map(\.count), [2, 2])
        XCTAssertEqual(errors.joined().max(), result.maximumEstimatedError)
        XCTAssertTrue(errors.joined().allSatisfy { (0...result.tolerance).contains($0) })
        XCTAssertEqual(try JSONDecoder().decode(MatrixIntegralResult.self, from: JSONEncoder().encode(result)), result)
    }

    func testAnAdaptiveEntryRefinesTheWholeMatrixAndReversesAllSigns() throws {
        let engine = MathEngine()
        let source = "matrix([[t,exp(t)],[t^4,1/(1+t)]])"
        let forward = try report(engine.integrateFinite(source, variable: "t", lower: 0, upper: 1))
        let reverse = try report(engine.integrateFinite(source, variable: "t", lower: 1, upper: 0))
        XCTAssertGreaterThan(forward.evaluations, 165)
        XCTAssertEqual(forward.evaluations, reverse.evaluations)
        XCTAssertEqual(forward.estimatedError, reverse.estimatedError)
        let references = [[0.5, exp(1.0)-1], [0.2, log(2.0)]]
        for i in 0..<2 {
            for j in 0..<2 {
                let value = try scalar(forward, i, j)
                XCTAssertEqual(value, references[i][j], accuracy: 1e-10)
                XCTAssertEqual(try scalar(reverse, i, j), -value)
            }
        }
        XCTAssertEqual(try engine.evaluate("integral(\(source),t,0,1)"), forward.value)
    }

    func testShapeChangesNonRealCellsAndSingularitiesCannotYieldPartialMatrices() throws {
        let engine = MathEngine()
        for (source, code) in [
            ("if(t<0.5,matrix([[1,2]]),matrix([[1],[2]]))", "dimension_mismatch"),
            ("if(t<0.5,matrix([[1]]),1)", "dimension_mismatch"),
            ("if(t<0.5,1,matrix([[1]]))", "dimension_mismatch"),
            ("matrix([[i,2]])", "non_real_result"),
            ("matrix([[2,1/(t-0.5)]])", "division_by_zero"),
            ("matrix([[2,1/t]])", "division_by_zero")
        ] {
            XCTAssertThrowsError(try engine.integrateFinite(source, variable: "t", lower: 0, upper: 1)) { error in
                XCTAssertEqual((error as? MathError)?.code, code, source)
            }
            XCTAssertThrowsError(try engine.evaluate("integral(\(source),t,0,1)")) { error in
                XCTAssertEqual((error as? MathError)?.code, code, source)
            }
        }
    }

    func testSharedLimitsAndResolutionStopsRemainDistinct() throws {
        let engine = MathEngine()
        let exhausted = try engine.integrateFinite("matrix([[t,1,t^2]])", variable: "t", lower: 0, upper: 1, maximumEvaluations: 4)
        let short = try report(exhausted)
        XCTAssertEqual(short.status, .evaluationBudgetExhausted)
        XCTAssertEqual(short.evaluations, 4)
        XCTAssertEqual(short.entryEvaluations, 12)
        XCTAssertFalse(short.converged)
        XCTAssertNil(short.value)
        XCTAssertNil(short.estimatedError)
        XCTAssertNil(short.maximumEstimatedError)
        XCTAssertThrowsError(try exhausted.resolvedValue())
        let precise = try report(engine.integrateFinite("matrix([[1]])", lower: 0, upper: 1,
                                                        tolerance: 1e-28, maximumEvaluations: 165))
        XCTAssertEqual(precise.evaluations, 165)
        XCTAssertEqual(precise.status, .nonConvergence)
        XCTAssertNil(precise.value)
        let unresolved = try report(engine.integrateFinite("matrix([[if(t<0.314159265,0,1),1]])",
                                                            variable: "t", lower: 0, upper: 1))
        XCTAssertEqual(unresolved.status, .nonConvergence)
        XCTAssertNil(unresolved.value)
        XCTAssertThrowsError(try engine.integrateFinite("matrix([[1]])", lower: 0, upper: 1, maximumEvaluations: 0))
    }

    func testGridKeepsTheOriginalEndpointAndReportsRoundoffAlongTheReductionTree() throws {
        let engine = MathEngine()
        // Binary64 -1e16 + (1 - (-1e16)) is zero. Computing the last
        // endpoint from that expression would skip the pole at 1.
        for source in ["1/(t-1)", "matrix([[1/(t-1)]])"] {
            XCTAssertThrowsError(try engine.integrateFinite(source, variable: "t", lower: -1e16, upper: 1)) { error in
                XCTAssertEqual((error as? MathError)?.code, "division_by_zero")
            }
        }
        let result = try report(engine.integrateFinite("matrix([[-1-3/4*t+2*t^3-t^4-4*t^5]])",
                                                        variable: "t", lower: -3, upper: 0))
        let error = try XCTUnwrap(result.maximumEstimatedError)
        XCTAssertLessThanOrEqual(error, 1e-9)
        XCTAssertEqual(try scalar(result, 0, 0), 15_891.0/40, accuracy: error)
    }

    func testZeroLengthUsesStructureWithoutSamplingOrChoosingAnOpaqueDimension() throws {
        var engine = MathEngine()
        engine.setVariable(name: "A", value: try engine.evaluate("matrix([[1,2,3],[4,5,6]])"))
        let log = MatrixQuadratureLog()
        engine.registerFunction(name: "opaque") { values in
            log.append(try values[0].requireReal())
            return .matrix(try MathMatrix.identity(2))
        }
        for source in ["t*A", "matrix([[1/t,t,t],[1,2,3]])", "if(false,opaque(t),A)",
                       "if(not false,A,transpose(A))", "zeros(2,3)"] {
            let result = try report(engine.integrateFinite(source, variable: "t", lower: 0, upper: 0))
            XCTAssertEqual(result.evaluations, 0)
            XCTAssertEqual(result.maximumEstimatedError, 0)
            XCTAssertEqual(result.rows, 2)
            XCTAssertEqual(result.columns, 3)
            let cells = try XCTUnwrap(result.value?.matrixValue?.values)
            XCTAssertTrue(cells.joined().allSatisfy { $0 == .real(0) })
        }
        XCTAssertThrowsError(try engine.evaluate("integral(opaque(t),t,0,0)"))
        XCTAssertThrowsError(try engine.evaluate("integral(if(t>0,A,transpose(A)),t,0,0)"))
        XCTAssertTrue(log.samples.isEmpty)
        XCTAssertEqual(try engine.evaluate("integral(1/t,t,0,0)"), .real(0))
        XCTAssertEqual(try engine.integrateNumerically("1/t", variable: "t", lower: 0, upper: 0).evaluations, 0)
    }

    func testAggregateEntryBudgetStopsAnOversizedGridBeforePublishingAnyCells() throws {
        let row = Array(repeating: MathValue.real(0), count: 250)
        let matrix = try MathMatrix(Array(repeating: row, count: 250))
        var engine = MathEngine()
        engine.setVariable(name: "A", value: .matrix(matrix))
        let bound = try report(engine.integrateFinite("A", lower: 0, upper: 1))
        XCTAssertEqual(bound.status, .evaluationBudgetExhausted)
        XCTAssertEqual(bound.maximumEvaluations, 500_000)
        XCTAssertEqual(bound.evaluations, 80)
        XCTAssertEqual(bound.entryEvaluations, 5_000_000)
        XCTAssertEqual(bound.entryEvaluations, bound.maximumEntryEvaluations)
        XCTAssertNil(bound.value)
        XCTAssertNil(bound.estimatedError)
    }

    func testDyadicWorkingUnitsPreserveSubnormalAndOpposingScales() throws {
        let engine = MathEngine()
        let tiny = try XCTUnwrap(Double("1e-320"))
        let low = try report(engine.integrateFinite("matrix([[1]])", lower: 0, upper: tiny))
        XCTAssertEqual(try scalar(low, 0, 0), tiny)
        let constant = try report(engine.integrateFinite("matrix([[5e-324,-5e-324]])", lower: 0, upper: 1))
        XCTAssertEqual(try scalar(constant, 0, 0), Double.leastNonzeroMagnitude)
        XCTAssertEqual(try scalar(constant, 0, 1), -Double.leastNonzeroMagnitude)
        for (source, width) in [("matrix([[1e-308]])", 1e308), ("matrix([[1e308]])", 1e-308)] {
            let direct = try report(engine.integrateFinite(source, lower: 0, upper: width))
            let reverse = try report(engine.integrateFinite(source, lower: width, upper: 0))
            XCTAssertEqual(try scalar(direct, 0, 0), 1, accuracy: 4e-15)
            XCTAssertEqual(try scalar(reverse, 0, 0), -(try scalar(direct, 0, 0)))
        }
        let collapsed = try report(engine.integrateFinite("matrix([[1]])", lower: 0, upper: .leastNonzeroMagnitude))
        XCTAssertEqual(collapsed.status, .nonConvergence)
        XCTAssertNil(collapsed.value)
    }

    func testLexicalBindingsAreSharedByFormulaFiniteAndImproperIntegrals() throws {
        var engine = MathEngine()
        engine.setVariable(name: "t", value: .integer(10))
        try engine.define(name: "f", parameters: ["s"], expression: "t+s")
        try engine.define(name: "g", parameters: ["s"], expression: "matrix([[t+s]])")
        XCTAssertEqual(try engine.evaluateReal("integral(f(t),t,0,1)"), 10.5, accuracy: 1e-12)
        XCTAssertEqual(try engine.integrateNumerically("f(t)", variable: "t", lower: 0, upper: 1).value, 10.5, accuracy: 1e-12)
        let improper = try engine.integrateImproperly("f(t)", variable: "t", lower: .finite(0), upper: .finite(1))
        XCTAssertEqual(try XCTUnwrap(improper.value), 10.5, accuracy: 1e-12)
        let matrix = try report(engine.integrateFinite("g(t)", variable: "t", lower: 0, upper: 1))
        XCTAssertEqual(try scalar(matrix, 0, 0), 10.5, accuracy: 1e-12)
        XCTAssertEqual(try engine.evaluate("integral(g(t),t,0,1)"), matrix.value)
        XCTAssertEqual(try engine.evaluateReal("t"), 10)
    }

    func testComponentPlanningDoesNotProbeOpaqueShapesOrLeakOneCallIntoAnother() throws {
        var engine = MathEngine()
        let log = MatrixQuadratureLog()
        engine.registerFunction(name: "sampleMatrix") { args in
            let x = try args[0].requireReal(), t = try args[1].requireReal()
            log.append(t)
            return .matrix(try MathMatrix(x < 0 ? [[.real(t)]] : [[.real(t), .real(2*t)]]))
        }
        let plan = try engine.componentPlan("integral(sampleMatrix(x,t),t,0,1)", independentVariables: ["x", "t"])
        XCTAssertTrue(log.samples.isEmpty)
        XCTAssertEqual(plan.components.map(\.valueKind), [.unknown])
        XCTAssertEqual(plan.independentSymbols, ["x"])
        let session = try plan.makeSession()
        for x in [-1.0, 2, -1] {
            let matrix = try session.evaluate(path: .init(), variables: ["x": x]).requireMatrix()
            XCTAssertEqual(matrix.columnCount, x < 0 ? 1 : 2)
            XCTAssertEqual(try matrix[0, 0].requireReal(), 0.5, accuracy: 1e-14)
        }
        XCTAssertEqual(log.samples.count, 3 * 165)
        let trace = try engine.componentPlan("trace(integral(matrix([[t,x],[x,2*t]]),t,0,x))", independentVariables: ["x"])
        let traceSession = try trace.makeSession()
        for x in [0.0, 2, -2] {
            let value = try traceSession.evaluate(path: .init(), variables: ["x": x])
            XCTAssertEqual(try value.requireReal(), 1.5*x*x, accuracy: 1e-12)
        }
        let limited = try plan.makeSession(maximumSteps: 10)
        XCTAssertThrowsError(try limited.evaluate(path: .init(), variables: ["x": 1])) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
    }

    @MainActor func testCancellationDuringOneSharedSampleCannotBecomeAnUnresolvedResult() async throws {
        let task = Task.detached { () throws -> Int in
            let log = MatrixQuadratureLog()
            var engine = MathEngine()
            engine.registerFunction(name: "cancelSample") { values in
                if log.append(try values[0].requireReal()) == 13 { withUnsafeCurrentTask { $0?.cancel() } }
                return .matrix(try MathMatrix([[values[0], .integer(2)]]))
            }
            do {
                _ = try engine.integrateFinite("cancelSample(t)", variable: "t", lower: 0, upper: 1)
                return -1
            } catch is CancellationError { return log.samples.count }
        }
        let count = try await task.value
        XCTAssertEqual(count, 13)
    }
}
