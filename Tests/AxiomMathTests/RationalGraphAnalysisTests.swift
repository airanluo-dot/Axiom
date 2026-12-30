import XCTest
@testable import AxiomMath

final class RationalGraphAnalysisTests: XCTestCase {
    func testNegativeAndComputedConstantExponentsRetainZeroExclusions() throws {
        let engine = MathEngine()
        for source in ["x^(-1)", "x^(0-1)", "x^(-(2/2))"] {
            let report = try XCTUnwrap(engine.analyzeRationalGraph(source), source)
            XCTAssertEqual(report.poles?.roots, [0], source)
            XCTAssertTrue(report.holes.isEmpty, source)
            XCTAssertEqual(report.asymptote?.expression, "0", source)
            XCTAssertEqual(try engine.solve("\(source)=1", interval: -2...2).roots, [1], source)
        }
        XCTAssertNil(try engine.analyzeRationalGraph("x^(x/x)"))
        XCTAssertTrue(try XCTUnwrap(engine.analyzeRationalGraph("0^(-1)")).domainIsEmpty)
    }

    func testPrecalculusCancellationRetainsTheOriginalHole() throws {
        let engine = MathEngine(), source = "(x^2-2*x-35)/(x-7)"
        let result = try XCTUnwrap(engine.analyzeRationalGraph(source, interval: -10...10))
        XCTAssertFalse(result.domainIsEmpty)
        XCTAssertEqual(result.holes.count, 1)
        XCTAssertEqual(result.holes[0].x, 7)
        XCTAssertEqual(result.holes[0].exactX, "7")
        XCTAssertEqual(result.holes[0].exactLimit, "12")
        XCTAssertNil(result.poles); XCTAssertNil(result.asymptote)
        XCTAssertThrowsError(try engine.evaluateReal(source, variables: ["x": 7]))
        XCTAssertEqual(try engine.evaluateReal(XCTUnwrap(result.reducedExpression), variables: ["x": 7]), 12)
        XCTAssertTrue(result.domainConditions.contains { $0.contains("7") })
    }

    func testRepeatedFactorsSeparatePolesWithoutRoundedRootComparisons() throws {
        let engine = MathEngine()
        let pole = try XCTUnwrap(engine.analyzeRationalGraph("(x-1)/(x-1)^2", interval: -3...3))
        XCTAssertEqual(pole.poles?.roots, [1])
        XCTAssertTrue(pole.holes.isEmpty)
        XCTAssertEqual(pole.asymptote?.expression, "0")
        let hole = try XCTUnwrap(engine.analyzeRationalGraph("(x-1)^3/(x-1)^2", interval: -3...3))
        XCTAssertNil(hole.poles)
        XCTAssertEqual(hole.holes.first?.exactLimit, "0")
        XCTAssertEqual(hole.holes.first?.exactX, "1")
    }

    func testIrrationalExcludedRootsAreClassifiedAlgebraically() throws {
        let result = try XCTUnwrap(MathEngine().analyzeRationalGraph("(x^2-2)/(x^2-2)", interval: -3...3))
        XCTAssertNil(result.poles)
        XCTAssertEqual(result.holes.count, 2)
        XCTAssertEqual(result.holeLocations?.isComplete, true)
        for hole in result.holes {
            XCTAssertEqual(hole.x * hole.x, 2, accuracy: 1e-12)
            XCTAssertNil(hole.exactX)
            XCTAssertTrue(hole.locationIsApproximate)
            XCTAssertEqual(hole.limit, 1)
        }
    }

    func testObliqueAndPolynomialAsymptotesUseExactDivision() throws {
        let engine = MathEngine()
        let oblique = try XCTUnwrap(engine.analyzeRationalGraph("(x^2+1)/(x-1)"))
        XCTAssertEqual(oblique.asymptote?.kind, .oblique)
        XCTAssertEqual(oblique.asymptote?.isProven, true)
        XCTAssertEqual(oblique.poles?.roots, [1])
        let expression = try XCTUnwrap(oblique.asymptote?.expression)
        XCTAssertEqual(try engine.evaluateReal(expression, variables: ["x": 100]), 101)
        let higher = try XCTUnwrap(engine.analyzeRationalGraph("(x^3+1)/(x-1)"))
        XCTAssertEqual(higher.asymptote?.kind, .polynomial)
        XCTAssertEqual(try engine.evaluateReal(XCTUnwrap(higher.asymptote?.expression), variables: ["x": 2]), 7)
        let horizontal = try XCTUnwrap(engine.analyzeRationalGraph("(3*x^2+1)/(2*x^2+4)"))
        XCTAssertEqual(horizontal.asymptote?.kind, .horizontal)
        XCTAssertEqual(try engine.evaluate(XCTUnwrap(horizontal.asymptote?.expression)), .exact(try Rational(3, 2)))
    }

    func testOriginalUndefinedSubexpressionsCannotBeCancelledIntoAValidGraph() throws {
        for source in ["1/(1/0)", "0*(1/0)", "0^0", "(x-x)^0", "1/(0*x)"] {
            let result = try XCTUnwrap(MathEngine().analyzeRationalGraph(source), source)
            XCTAssertTrue(result.domainIsEmpty, source)
            XCTAssertNil(result.reducedExpression, source)
            XCTAssertNil(result.asymptote, source)
            XCTAssertTrue(result.holes.isEmpty, source)
        }
        let zeroPower = try XCTUnwrap(MathEngine().analyzeRationalGraph("x^0"))
        XCTAssertFalse(zeroPower.domainIsEmpty)
        XCTAssertEqual(zeroPower.holes.first?.x, 0)
        XCTAssertEqual(zeroPower.holes.first?.exactLimit, "1")
    }

    func testExactFractionHoleAndUnsupportedGrammarStayExplicit() throws {
        let result = try XCTUnwrap(MathEngine().analyzeRationalGraph("(3*x-1)/(3*x-1)"))
        XCTAssertEqual(result.holes.first?.exactX, "1/3")
        XCTAssertEqual(result.holes.first?.exactLimit, "1")
        XCTAssertEqual(result.holes.first?.locationIsApproximate, true)
        XCTAssertNil(try MathEngine().analyzeRationalGraph("sin(x)/x"))
        XCTAssertNil(try MathEngine().analyzeRationalGraph("{x<0:-x,x}"))
        XCTAssertThrowsError(try MathEngine().analyzeRationalGraph("1/x", tolerance: 0))
        let two = try XCTUnwrap(MathEngine().analyzeRationalGraph("((3*x-1)*(3*x-2))/((3*x-1)*(3*x-2))"))
        XCTAssertEqual(Set(two.holes.compactMap(\.exactX)), ["1/3", "2/3"])
        XCTAssertTrue(two.holes.allSatisfy { $0.exactLimit == "1" && $0.locationIsApproximate })
    }

    func testExactHoleLimitIsNotRecomputedAtARoundedNearbyPole() throws {
        let source = "(3*x-1)/((3*x-1)*(x-(1/3+1/10000000000000000)))"
        let result = try XCTUnwrap(MathEngine().analyzeRationalGraph(source, interval: 0...1))
        let hole = try XCTUnwrap(result.holes.first)
        XCTAssertEqual(hole.exactX, "1/3")
        XCTAssertEqual(hole.exactLimit, "-10000000000000000")
        XCTAssertEqual(hole.limit, -1e16)
        XCTAssertNotNil(result.poles)
    }
}
