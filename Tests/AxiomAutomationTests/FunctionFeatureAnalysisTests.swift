import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class FunctionFeatureAnalysisTests: XCTestCase {
    func testCollidingDisplayCoordinatesRetainAllZerosAndIntersections() throws {
        let expression = "(x-1)*((x-1)^2-2e-40)"
        let result = try FunctionFeatureAnalyzer.analyze(expression, engine: MathEngine(), interval: 0.5...1.5, comparisons: ["0"])
        XCTAssertEqual(result.zeros?.roots, [1, 1, 1])
        let compared = try XCTUnwrap(result.comparisons.first)
        XCTAssertEqual(compared.solution?.roots, [1, 1, 1])
        for points in [result.keyPoints.filter { $0.kind == .zero }, compared.points] {
            XCTAssertEqual(points.count, 3)
            XCTAssertEqual(points.map(\.x), [1, 1, 1])
            XCTAssertEqual(points.compactMap(\.exactX), ["1"])
            XCTAssertEqual(points.filter(\.isProven).count, 1,
                           "The rational root's exact substitution cannot certify either rounded neighbor")
        }
    }

    func testNearOneFeatureCoordinatesUseTheCertifiedRationalProjection() throws {
        let result = try FunctionFeatureAnalyzer.analyze("x-0.9999999999999999", engine: MathEngine(),
                                                         interval: -1...2, comparisons: ["0"])
        let x = Double(1).nextDown
        XCTAssertEqual(result.keyPoints.filter { $0.kind == .zero }.map(\.x), [x])
        XCTAssertEqual(result.comparisons.first?.points.map(\.x), [x])
        XCTAssertEqual(result.keyPoints.first { $0.kind == .verticalIntercept }?.y, -x)
    }

    func testPolynomialExtremaAndStationaryInflectionHaveDistinctProofs() throws {
        let cases: [(String, FunctionFeaturePoint.Kind)] = [
            ("x^2", .localMinimum), ("-x^2", .localMaximum), ("x^4", .localMinimum), ("x^3", .stationaryInflection)
        ]
        for (source, kind) in cases {
            let report = try FunctionFeatureAnalyzer.analyze(source, engine: MathEngine(), interval: -2...2)
            let point = try XCTUnwrap(report.keyPoints.first { $0.kind == kind && $0.x == 0 }, source)
            XCTAssertTrue(point.isProven, source)
            XCTAssertEqual(report.classification, "function")
            XCTAssertTrue(report.domainConditionsComplete)
        }
    }

    func testNumericalExtremumDoesNotBecomeAProof() throws {
        let report = try FunctionFeatureAnalyzer.analyze("abs(x)", engine: MathEngine(), interval: -2...2)
        let minimum = try XCTUnwrap(report.keyPoints.first { $0.kind == .localMinimum && abs($0.x) < 1e-8 })
        XCTAssertFalse(minimum.isProven)
        XCTAssertFalse(report.domainConditionsComplete)
    }

    func testCancelledPrecalculusFractionKeepsHoleAndOriginalIntersections() throws {
        let source = "(x^2-2*x-35)/(x-7)"
        let report = try FunctionFeatureAnalyzer.analyze(source, engine: MathEngine(), interval: -10...10,
            comparisons: ["x+5", "12", "0"])
        XCTAssertEqual(report.rational?.holes.first?.exactX, "7")
        XCTAssertEqual(report.rational?.holes.first?.exactLimit, "12")
        XCTAssertEqual(report.zeros?.roots, [-5])
        XCTAssertEqual(report.comparisons[0].solution?.status, .identity)
        XCTAssertTrue(report.comparisons[0].points.isEmpty)
        XCTAssertEqual(report.comparisons[1].solution?.status, EquationSolution.Status.none)
        XCTAssertTrue(report.comparisons[1].points.isEmpty)
        XCTAssertEqual(report.comparisons[2].points.first?.exactX, "-5")
        XCTAssertFalse(report.keyPoints.contains { $0.x == 7 })
    }

    func testEmptyOriginalDomainNeverClaimsIdentityIntersections() throws {
        for (source, comparison) in [("1/(1/0)", "0"), ("0", "1/(1/0)")] {
            let report = try FunctionFeatureAnalyzer.analyze(source, engine: MathEngine(), comparisons: [comparison])
            let solution = try XCTUnwrap(report.comparisons.first?.solution)
            XCTAssertEqual(solution.status, .none)
            XCTAssertTrue(solution.isComplete)
            XCTAssertTrue(report.comparisons[0].points.isEmpty)
        }
    }

    func testNearPoleExactZeroAndIntersectionUseTheExactRoot() throws {
        let source = "(3*x-1)/(3*x-1+0.00000000000000000001)"
        let report = try FunctionFeatureAnalyzer.analyze(source, engine: MathEngine(), interval: 0...1, comparisons: ["0"])
        XCTAssertEqual(report.zeros?.status, .finite)
        XCTAssertEqual(report.zeros?.exactRoots, ["1/3"])
        let zero = try XCTUnwrap(report.keyPoints.first { $0.kind == .zero })
        XCTAssertEqual(zero.exactX, "1/3"); XCTAssertEqual(zero.exactY, "0")
        XCTAssertTrue(zero.isProven); XCTAssertTrue(zero.locationIsApproximate)
        let intersection = try XCTUnwrap(report.comparisons.first?.points.first)
        XCTAssertEqual(intersection.exactX, "1/3"); XCTAssertEqual(intersection.y, 0)
        XCTAssertTrue(intersection.isProven)
    }

    func testInactivePiecewiseDenominatorDoesNotCreateAFakeBoundary() throws {
        let source = "if(x>10,1/(x-2),x^2)"
        let report = try FunctionFeatureAnalyzer.analyze(source, engine: MathEngine(), interval: -5...5)
        XCTAssertFalse(report.keyPoints.contains { $0.kind == .boundaryCandidate && abs($0.x - 2) < 1e-7 })
        XCTAssertTrue(report.domain.conditions.contains { $0.when?.contains("10") == true && $0.condition.contains("2") })
    }

    func testHiddenFunctionGlobalDependencyIsNotClassifiedConstant() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["t"], expression: "x^2+t")
        let report = try FunctionFeatureAnalyzer.analyze("f(0)", engine: engine)
        XCTAssertEqual(report.classification, "function")
        XCTAssertTrue(report.freeSymbols.contains("x"))
    }

    func testExplicitPlotVariableUsesSameDocumentDefinitionsAndAngleMode() throws {
        var document = WorkspaceDocument(blocks: [MathBlock(source: "a=2"), MathBlock(source: "f(t)=a*t")], variables: ["x": 99])
        document.settings.angleMode = "degrees"
        let arguments: [String: JSONValue] = ["document": try .from(document), "expression": .string("y=f(x)"),
            "compareExpressions": .array([.string("2")]), "lower": .number(-2), "upper": .number(2)]
        let report = try AutomationService().execute(.init(operation: "analyze", arguments: arguments)).decode(FunctionFeatureAnalysis.self)
        XCTAssertEqual(report.expression, "f(x)")
        XCTAssertEqual(try XCTUnwrap(report.comparisons.first?.points.first?.x), 1, accuracy: 1e-9)
        XCTAssertEqual(report.keyPoints.first { $0.kind == .verticalIntercept }?.y, 0)
    }

    func testUnprovenNumericalSearchRemainsUndetermined() throws {
        let report = try FunctionFeatureAnalyzer.analyze("exp(x)", engine: MathEngine(), interval: -2...2)
        XCTAssertEqual(report.zeros?.status, .undetermined)
        XCTAssertEqual(report.zeros?.isComplete, false)
        XCTAssertFalse(report.keyPoints.contains { $0.kind == .zero })
    }

    func testExhaustedEvaluationAndPointBudgetsAreNotNoSolutionReports() throws {
        var engine = MathEngine(); engine.options.maximumSteps = 1
        XCTAssertThrowsError(try FunctionFeatureAnalyzer.analyze("x-3", engine: engine, interval: 2...4)) { error in
            guard case MathError.resourceLimit = error else { return XCTFail("Expected resourceLimit, got \(error)") }
        }
        XCTAssertThrowsError(try FunctionFeatureAnalyzer.analyze("x^2-1", engine: MathEngine(), interval: -2...2, maximumPoints: 1))
        XCTAssertThrowsError(try FunctionFeatureAnalyzer.analyze("x", engine: MathEngine(), comparisons: Array(repeating: "0", count: 33)))
    }

    func testTypedReportRoundTripsAndUnsupportedRelationsRemainExplicit() throws {
        let report = try FunctionFeatureAnalyzer.analyze("(x^2+1)/(x-1)", engine: MathEngine(), comparisons: ["x", "x^2"])
        XCTAssertEqual(try JSONValue.from(report).decode(FunctionFeatureAnalysis.self), report)
        XCTAssertThrowsError(try FunctionFeatureAnalyzer.analyze("x^2+y^2=1", engine: MathEngine()))
        XCTAssertThrowsError(try FunctionFeatureAnalyzer.analyze("y<x", engine: MathEngine()))
    }
}
