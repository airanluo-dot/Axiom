import Foundation
import XCTest
@testable import AxiomMath

final class ExpressionDomainAnalysisTests: XCTestCase {
    private func permits(_ report: ExpressionDomainAnalysis, engine: MathEngine = .init(),
                         bindings: [String: Double]) throws -> Bool {
        for item in report.conditions {
            if let guardSource = item.when {
                let guardValue = try engine.evaluate(guardSource, variables: bindings)
                if guardValue == .boolean(false) { continue }
                XCTAssertEqual(guardValue, .boolean(true), guardSource)
            }
            let value = try engine.evaluate(item.condition, variables: bindings)
            if value == .boolean(false) { return false }
            XCTAssertEqual(value, .boolean(true), item.condition)
        }
        return true
    }

    func testWithOverridesTheGlobalsSeenByAUserFunction() throws {
        var engine = MathEngine()
        engine.setVariable(name: "a", value: .exact(7))
        try engine.define(name: "f", parameters: ["t"], expression: "1/a")
        let source = "with(f(0),a,x)"
        let report = try engine.inspectRealDomain(source)
        XCTAssertEqual(try engine.evaluateReal(source, variables: ["x": 2]), 0.5)
        XCTAssertTrue(try permits(report, engine: engine, bindings: ["x": 2]))
        XCTAssertFalse(try permits(report, engine: engine, bindings: ["x": 0]))
        XCTAssertThrowsError(try engine.evaluateReal(source, variables: ["x": 0]))
        XCTAssertEqual(report.freeSymbols, ["x"])
    }

    func testSimultaneousAndNestedWithDoNotCaptureAnOuterArgument() throws {
        let engine = MathEngine()
        for source in ["with(1/y,x,0,y,x)", "with(with(1/y,x,0),y,x)"] {
            let report = try engine.inspectRealDomain(source)
            XCTAssertEqual(try engine.evaluateReal(source, variables: ["x": 2]), 0.5, source)
            XCTAssertTrue(try permits(report, bindings: ["x": 2]), source)
            XCTAssertFalse(try permits(report, bindings: ["x": 0]), source)
            XCTAssertEqual(report.freeSymbols, ["x"], source)
        }
    }

    func testFunctionParameterCapturesItsValueBeforeAnInnerWith() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["t"], expression: "with(1/t,x,0)")
        let report = try engine.inspectRealDomain("f(x)")
        XCTAssertEqual(try engine.evaluateReal("f(x)", variables: ["x": 2]), 0.5)
        XCTAssertTrue(try permits(report, engine: engine, bindings: ["x": 2]))
        XCTAssertFalse(try permits(report, engine: engine, bindings: ["x": 0]))
        XCTAssertEqual(report.freeSymbols, ["x"])
    }

    func testCallerParameterDoesNotBecomeAnotherFunctionsGlobal() throws {
        var engine = MathEngine()
        try engine.defineAll([
            .init(name: "g", parameters: ["t"], expression: "1/x"),
            .init(name: "f", parameters: ["x"], expression: "g(0)")
        ])
        let report = try engine.inspectRealDomain("f(0)")
        XCTAssertEqual(try engine.evaluateReal("f(0)", variables: ["x": 4]), 0.25)
        XCTAssertTrue(try permits(report, engine: engine, bindings: ["x": 4]))
        XCTAssertFalse(try permits(report, engine: engine, bindings: ["x": 0]))
        XCTAssertEqual(report.freeSymbols, ["x"])
    }

    func testNativeOverrideAndSpecialFormPrecedenceMatchEvaluation() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["t"], expression: "1/t")
        engine.registerFunction(name: "f") { _ in .exact(1) }
        let nativeReport = try engine.inspectRealDomain("f(0)")
        XCTAssertEqual(try engine.evaluate("f(0)"), .exact(1))
        XCTAssertTrue(nativeReport.conditions.isEmpty)
        XCTAssertNil(nativeReport.freeSymbols)
        XCTAssertTrue(nativeReport.diagnostics.contains { $0.contains("native function f") })

        try engine.define(name: "if", parameters: ["c", "a", "b"], expression: "1/(a-b)")
        let source = "if(true,1,1)"
        let special = try engine.inspectRealDomain(source)
        XCTAssertEqual(try engine.evaluate(source), .exact(1))
        XCTAssertTrue(try permits(special, engine: engine, bindings: [:]))
        XCTAssertFalse(special.conditions.contains { $0.reason == "division" })

        engine.registerFunction(name: "opaquePredicate") { _ in
            throw MathError.domain("Structural inspection must not execute this callback")
        }
        let opaqueBranch = try engine.inspectRealDomain("if(opaquePredicate(x),1/0,1)")
        XCTAssertNil(opaqueBranch.freeSymbols)
        XCTAssertFalse(opaqueBranch.conditions.contains { $0.reason == "division" })
        XCTAssertTrue(opaqueBranch.diagnostics.contains { $0.contains("opaque branch condition") })
    }

    func testLazyIfAndPiecewiseConditionsApplyOnlyToSelectedBranches() throws {
        let engine = MathEngine()
        for source in ["if(x=0,0,1/x)", "{x=0:1,1/x>0:2,3}", "{x<0:sqrt(-x),sqrt(x)}"] {
            let report = try engine.inspectRealDomain(source)
            for x in [-2.0, 0, 2] {
                XCTAssertNoThrow(try engine.evaluateReal(source, variables: ["x": x]))
                XCTAssertTrue(try permits(report, bindings: ["x": x]), source)
            }
        }
        let incomplete = try engine.inspectRealDomain("if(x>0,1/x)")
        XCTAssertTrue(try permits(incomplete, bindings: ["x": 2]))
        XCTAssertFalse(try permits(incomplete, bindings: ["x": -2]))
    }

    func testShortCircuitAndBuiltinArgumentsHaveTheirActualEvaluationRules() throws {
        let engine = MathEngine()
        for source in ["x=0 or 1/x>0", "x!=0 and 1/x>0"] {
            let report = try engine.inspectRealDomain(source)
            XCTAssertNoThrow(try engine.evaluate(source, variables: ["x": 0]))
            XCTAssertTrue(try permits(report, bindings: ["x": 0]))
        }
        // builtin passes arguments eagerly, even if its name descriptor is if.
        let eager = try engine.inspectRealDomain("builtin(if,false,1/0,1)")
        XCTAssertFalse(try permits(eager, bindings: [:]))
        XCTAssertTrue(eager.conditions.contains { $0.reason == "division" && $0.when == nil })
    }

    func testClosedSignedAndFractionalExponentsKeepTheirOriginalDomain() throws {
        let engine = MathEngine()
        for source in ["x^(-1)", "x^(1-2)", "with(x^p,p,-1)", "x^(1-1)"] {
            let report = try engine.inspectRealDomain(source)
            XCTAssertFalse(try permits(report, bindings: ["x": 0]), source)
            XCTAssertTrue(try permits(report, bindings: ["x": 2]), source)
            XCTAssertThrowsError(try engine.evaluateReal(source, variables: ["x": 0]))
        }
        let squareRoot = try engine.inspectRealDomain("x^(1/2)")
        XCTAssertFalse(try permits(squareRoot, bindings: ["x": -1]))
        XCTAssertTrue(try permits(squareRoot, bindings: ["x": 0]))
        let undefinedExponent = try engine.inspectRealDomain("x^(1/0)")
        XCTAssertFalse(try permits(undefinedExponent, bindings: ["x": 2]))
    }

    func testBoundaryCandidatesRetainCapturedBranchGuardsAndTrueEndpoints() throws {
        let engine = MathEngine()
        let report = try engine.inspectRealDomain("with(if(t>10,1/(t-2),t^2),t,x)")
        let candidate = try XCTUnwrap(report.boundaryCandidates?.first { $0.reason == "division" })
        XCTAssertEqual(try engine.evaluateReal(candidate.expression, variables: ["x": 2]), 0)
        let guardSource = try XCTUnwrap(candidate.when)
        XCTAssertEqual(try engine.evaluate(guardSource, variables: ["x": 2]), .boolean(false))
        XCTAssertEqual(try engine.evaluate(guardSource, variables: ["x": 11]), .boolean(true))
        XCTAssertFalse(try engine.parse(guardSource).symbols.contains("t"))
        let endpoint = try engine.inspectRealDomain("if(x>0,1/x,0)")
        let division = try XCTUnwrap(endpoint.boundaryCandidates?.first { $0.reason == "division" })
        XCTAssertEqual(try engine.evaluateReal(division.expression, variables: ["x": 0]), 0)
        let endpointGuard = try XCTUnwrap(division.when)
        XCTAssertEqual(try engine.evaluate(endpointGuard, variables: ["x": 0]), .boolean(false))
        XCTAssertEqual(try engine.evaluate(endpointGuard, variables: ["x": 0.001]), .boolean(true))
    }

    func testOpaqueBindersScanEagerBoundsButDoNotLeakLocalNames() throws {
        let engine = MathEngine()
        let report = try engine.inspectRealDomain("integral(1/t,t,0,1/x)")
        XCTAssertFalse(try permits(report, bindings: ["x": 0]))
        XCTAssertTrue(try permits(report, bindings: ["x": 2]))
        XCTAssertNil(report.freeSymbols)
        for item in report.conditions { XCTAssertFalse(try engine.parse(item.condition).symbols.contains("t")) }
        let eagerSum = try engine.inspectRealDomain("sum(1/x)")
        XCTAssertFalse(try permits(eagerSum, bindings: ["x": 0]))
    }

    func testHiddenFunctionGlobalsAreDependenciesAndRecursionIsUnknown() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["t"], expression: "x^2+t")
        XCTAssertEqual(try engine.inspectRealDomain("f(0)").freeSymbols, ["x"])
        try engine.define(name: "f", parameters: ["t"], expression: "if(t<=0,1,f(t-1))")
        let recursive = try engine.inspectRealDomain("f(x)")
        XCTAssertNil(recursive.freeSymbols)
        XCTAssertTrue(recursive.diagnostics.contains { $0.contains("Recursive function f") })
        try engine.define(name: "f", parameters: ["t"], expression: "t+t")
        var large = "x"
        for _ in 0..<24 { large = "f(\(large))" }
        XCTAssertThrowsError(try engine.inspectRealDomain(large)) { error in
            guard case MathError.resourceLimit = error else { return XCTFail("Unexpected expansion error: \(error)") }
        }
    }

    func testDomainReportsPreserveNewMetadataAndReadOlderEncoding() throws {
        let report = try MathEngine().inspectRealDomain("if(x>0,1/x,0)")
        let data = try JSONEncoder().encode(report)
        XCTAssertEqual(try JSONDecoder().decode(ExpressionDomainAnalysis.self, from: data), report)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old.removeValue(forKey: "boundaryCandidates")
        old.removeValue(forKey: "freeSymbols")
        let restored = try JSONDecoder().decode(ExpressionDomainAnalysis.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(restored.boundaryCandidates)
        XCTAssertNil(restored.freeSymbols)
        XCTAssertEqual(restored.conditions, report.conditions)
    }
}
