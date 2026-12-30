import Foundation
import XCTest
@testable import AxiomMath

private enum RegressionProbe: Error { case inspected, unexpectedBackend }

final class RegressionExpressionTests: XCTestCase {
    func testRelationParsingAndCodecPreserveUnicodeAndTeXInputs() throws {
        let engine = MathEngine()
        let expected = try engine.parse("y_1~m*x_1+b")
        XCTAssertEqual(try engine.parse("y_1∼m*x_1+b"), expected)
        XCTAssertEqual(try engine.parse(#"y_1\sim m*x_1+b"#), expected)
        guard case .binary("~", .symbol("y_1"), _) = expected else { return XCTFail("Expected a regression relation") }
        XCTAssertEqual(try JSONDecoder().decode(MathExpression.self, from: JSONEncoder().encode(expected)), expected)
        XCTAssertThrowsError(try engine.parse("y~")) { error in XCTAssertNotNil((error as? MathError)?.sourceSpan) }
        XCTAssertThrowsError(try engine.evaluate("[1,2]~m*[0,1]+b")) { error in
            guard case MathError.unsupported(let message) = error else { return XCTFail("Expected a missing-backend diagnostic, got \(error)") }
            XCTAssertTrue(message.contains("backend"))
        }
    }

    func testAffineDesignKeepsSmallCoefficientsBesideAHugeOffset() throws {
        var engine = MathEngine()
        engine.registerRegressionBackend { specification, _ in
            XCTAssertEqual(specification.parameterNames, ["m"])
            XCTAssertEqual(specification.design, [[0], [1], [2]])
            XCTAssertEqual(specification.offset, [1e20, 1e20, 1e20])
            throw RegressionProbe.inspected
        }
        XCTAssertThrowsError(try engine.regression("[1e20,1e20,1e20]~1e20+m*[0,1,2]")) { error in
            guard case RegressionProbe.inspected = error else { return XCTFail("\(error)") }
        }
    }

    func testAffineReductionPreservesBroadcastShapeInsideTotals() throws {
        var engine = MathEngine()
        engine.registerRegressionBackend { specification, predictor in
            XCTAssertEqual(specification.parameterNames, ["b", "m"])
            XCTAssertEqual(specification.design, [[3, 6], [3, 6], [3, 6]])
            XCTAssertEqual(specification.offset, [0, 0, 0])
            XCTAssertEqual(try predictor([2, 1]), [12, 12, 12])
            throw RegressionProbe.inspected
        }
        XCTAssertThrowsError(try engine.regression("[12,12,12]~total(m*[1,2,3]+b)")) { error in
            guard case RegressionProbe.inspected = error else { return XCTFail("\(error)") }
        }
    }

    func testFunctionGlobalsRemainLexicalInDependencyDiscoveryAndPrediction() throws {
        var engine = MathEngine()
        try engine.defineAll([
            .init(name: "f", parameters: ["m"], expression: "g(m)+m"),
            .init(name: "g", parameters: ["x"], expression: "m*x")
        ])
        XCTAssertEqual(try engine.regressionParameterNames("[8,8]~f(a)"), ["a", "m"])
        engine.registerRegressionBackend { specification, predictor in
            XCTAssertNil(specification.design) // m*a+a is nonlinear in {a,m}.
            XCTAssertEqual(try predictor([2, 3]), [8, 8])
            throw RegressionProbe.inspected
        }
        XCTAssertThrowsError(try engine.regression("[8,8]~f(a)")) { error in
            guard case RegressionProbe.inspected = error else { return XCTFail("\(error)") }
        }
        engine.setVariable(name: "m", value: .integer(3))
        engine.registerRegressionBackend { specification, predictor in
            XCTAssertEqual(specification.parameterNames, ["a"])
            XCTAssertEqual(specification.design, [[4], [4]])
            XCTAssertEqual(try predictor([2]), [8, 8])
            throw RegressionProbe.inspected
        }
        XCTAssertThrowsError(try engine.regression("[8,8]~f(a)")) { error in
            guard case RegressionProbe.inspected = error else { return XCTFail("\(error)") }
        }
    }

    func testNativeOverrideCannotAcquireAnUnprovedLinearDesign() throws {
        var engine = MathEngine()
        engine.registerFunction(name: "mean") { values in
            let list = try values[0].requireList().map { try $0.requireReal() }
            return .real(list.reduce(0) { $0 + $1 * $1 })
        }
        engine.registerRegressionBackend { specification, predictor in
            XCTAssertNil(specification.design)
            XCTAssertEqual(try predictor([2]), [56, 56, 56])
            throw RegressionProbe.inspected
        }
        XCTAssertThrowsError(try engine.regression("[1,4,9]~mean(m*[1,2,3])")) { error in
            guard case RegressionProbe.inspected = error else { return XCTFail("\(error)") }
        }
    }

    func testWithAndPrimeCallsRetainTheCorrectGlobalDependencies() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["t"], expression: "a*t")
        XCTAssertEqual(try engine.regressionParameterNames("[2,4]~(f([1,2]) with a=m)"), ["m"])
        engine.registerRegressionBackend { specification, predictor in
            XCTAssertEqual(specification.parameterNames, ["m"])
            XCTAssertNil(specification.design) // The binder is conservatively delegated.
            XCTAssertEqual(try predictor([3]), [3,6])
            throw RegressionProbe.inspected
        }
        XCTAssertThrowsError(try engine.regression("[2,4]~(f([1,2]) with a=m)")) { error in
            guard case RegressionProbe.inspected = error else { return XCTFail("\(error)") }
        }
        try engine.define(name: "f", parameters: ["t"], expression: "m*t+1")
        XCTAssertEqual(try engine.regressionParameterNames("[2,2]~f'([1,2])"), ["m"])
        engine.registerRegressionBackend { specification, predictor in
            XCTAssertNil(specification.design)
            XCTAssertEqual(try predictor([4]), [4,4])
            throw RegressionProbe.inspected
        }
        XCTAssertThrowsError(try engine.regression("[2,2]~f'([1,2])")) { error in
            guard case RegressionProbe.inspected = error else { return XCTFail("\(error)") }
        }
    }

    func testInvalidDomainsAndDataAreRejectedBeforeBackendInvocation() throws {
        var engine = MathEngine()
        engine.registerRegressionBackend { _, _ in throw RegressionProbe.unexpectedBackend }
        try engine.define(name: "f", parameters: ["unused"], expression: "1")
        for source in ["[2,2]~f(1/0)+m", "[1,2]~m*[0,1,2]", "[1]~m+b", "[1,2]~m*random(2)", "[1,2]~m*([1,2]~a)"] {
            XCTAssertThrowsError(try engine.regression(source)) { error in
                XCTAssertFalse(error is RegressionProbe, "Invalid input reached the regression backend: \(source)")
            }
        }
        engine.setVariable(name: "m", value: .integer(2))
        XCTAssertThrowsError(try engine.regression("[m,3]~m*[0,1]", parameters: ["m"])) { error in
            XCTAssertFalse(error is RegressionProbe)
        }
        XCTAssertThrowsError(try engine.regression("[1,2]~a", parameters: ["a", "a"]))
        try engine.define(name: "nested", parameters: ["t"], expression: "[1,2]~m*[0,1]+t")
        XCTAssertThrowsError(try engine.evaluate("nested(3)")) { error in XCTAssertFalse(error is RegressionProbe) }
    }

    func testTypedCoefficientSurvivesAliasesAndCodecButNotArithmetic() throws {
        let fit = try exactReferenceFit()
        var engine = MathEngine()
        for (name, value) in try fit.parameterBindings() { engine.setVariable(name: name, value: value) }
        let coefficient = try engine.evaluate("m")
        XCTAssertTrue(try XCTUnwrap(coefficient.regressionParameterValue).hasOLSProvenance)
        XCTAssertEqual(coefficient.realValue, 2)
        XCTAssertEqual(try JSONDecoder().decode(MathValue.self, from: JSONEncoder().encode(coefficient)), coefficient)
        XCTAssertNil(try engine.evaluate("m+0").regressionParameterValue)
        XCTAssertEqual(try engine.evaluateReal("m*3+b"), 7)
        XCTAssertEqual(try engine.evaluate("(m,3)").pointValue?.coordinates[0].realValue, 2)
        XCTAssertEqual(try engine.evaluate("matrix([[m,0],[0,1]])").matrixValue?.values[0][0].realValue, 2)
        let decimal = try engine.highPrecision("m", digits: 30)
        XCTAssertTrue(decimal.notes.contains { $0.contains("fitted coefficient") && $0.contains("binary64") })
        engine.setVariable(name: "R", value: .regression(fit))
        XCTAssertEqual(try engine.evaluate("R.residuals"), .list([.real(0), .real(0), .real(0)]))
        XCTAssertEqual(try engine.evaluateReal("m.df"), 1)
        XCTAssertEqual(try engine.evaluate("R.parameters").listValue?.count, 2)
    }

    func testUnsuccessfulOrUnidentifiedFitCannotPublishCoefficients() throws {
        let reference = try exactReferenceFit()
        for (rank, converged) in [(Optional(2), false), (Optional(1), true), (Optional<Int>.none, true)] {
            let fit = try MathRegressionFit(specification: reference.specification, estimates: reference.estimates,
                predicted: reference.predicted, residuals: reference.residuals, sumSquaredErrors: 0,
                rank: rank, iterations: 1, converged: converged, method: "validation fixture")
            XCTAssertFalse(fit.isPublishable)
            XCTAssertThrowsError(try fit.parameterBindings())
            XCTAssertThrowsError(try MathRegressionParameter(fit: fit, index: 0))
        }
        XCTAssertThrowsError(try MathRegressionParameter(fit: reference, index: 2))
        let nonlinear = try MathRegressionSpecification(source: "[1,3,5]~b+m^2*[0,1,2]", parameterNames: ["b", "m"], observed: [1,3,5], initial: [1,1])
        XCTAssertThrowsError(try MathRegressionFit(specification: nonlinear, estimates: [1,2], predicted: [1,3,5], residuals: [0,0,0],
            sumSquaredErrors: 0, standardErrors: [0,0], rank: 2, iterations: 1, converged: true, method: "invalid nonlinear OLS claim"))
    }
}

private func exactReferenceFit() throws -> MathRegressionFit {
    let specification = try MathRegressionSpecification(source: "[1,3,5]~b+m*[0,1,2]", parameterNames: ["b","m"],
        observed: [1,3,5], design: [[1,0],[1,1],[1,2]], offset: [0,0,0], initial: [1,1])
    return try MathRegressionFit(specification: specification, estimates: [1,2], predicted: [1,3,5], residuals: [0,0,0],
        sumSquaredErrors: 0, rSquared: 1, residualStandardError: 0, standardErrors: [0,0], rank: 2,
        iterations: 1, converged: true, method: "Exact straight-line reference for value/codec tests")
}
