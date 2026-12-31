import XCTest
import AxiomMath
@testable import AxiomAutomation

final class GraphContactTests: XCTestCase {
    private func report(_ expression: String, interval: ClosedRange<Double> = -3...3) throws -> FunctionFeatureAnalysis {
        try FunctionFeatureAnalyzer.analyze(expression, engine: MathEngine(), interval: interval)
    }

    func testPolesAndHolesAreNotRoundedFiniteBoundarySamples() throws {
        let expression = "1/(x^2-2)"
        let analysis = try report(expression)
        let poles = try XCTUnwrap(analysis.rational?.verticalAsymptotes)
        XCTAssertEqual(poles.map(\.leftLimit), [.positiveInfinity, .negativeInfinity])
        XCTAssertEqual(poles.map(\.rightLimit), [.negativeInfinity, .positiveInfinity])
        XCTAssertEqual(poles.map(\.poleOrder), [1,1])
        XCTAssertEqual(analysis.keyPoints.filter { $0.kind == .localMaximum }.map(\.x), [0])
        XCTAssertTrue(analysis.keyPoints.allSatisfy { $0.x == 0 })
        let removed = try report("(x^2-2)/(x^2-2)")
        XCTAssertEqual(removed.rational?.realPoleCount, 0)
        XCTAssertEqual(removed.rational?.realExclusionCount, 2)
        XCTAssertEqual(removed.rational?.holes.count, 2)
        XCTAssertEqual(removed.keyPoints.map(\.kind), [.verticalIntercept])
        let once = try report("(x^2-2)^2/(x^2-2)^3")
        XCTAssertEqual(once.rational?.verticalAsymptotes, poles)
        let outside = try report(expression, interval: 2...3)
        XCTAssertEqual(outside.rational?.realPoleCount, 2)
        XCTAssertTrue(try XCTUnwrap(outside.rational?.verticalAsymptotes).isEmpty)
    }

    func testOneCoordinateCanHaveTwoProvedExtremaSeparatedByAPole() throws {
        let r = try report("(x-1)^2/(x-1+1e-20)")
        let pair = r.keyPoints.filter { $0.kind == .localMinimum || $0.kind == .localMaximum }
        XCTAssertEqual(pair.count, 2)
        XCTAssertEqual(pair.map(\.x), [1,1])
        XCTAssertEqual(Set(pair.map(\.y)), Set([0, -4e-20]))
        let min = try XCTUnwrap(pair.first { $0.kind == .localMinimum })
        let max = try XCTUnwrap(pair.first { $0.kind == .localMaximum })
        XCTAssertEqual(min.exactX, "1")
        XCTAssertEqual(min.exactY, "0")
        XCTAssertFalse(min.locationIsApproximate)
        XCTAssertTrue(max.locationIsApproximate)
        XCTAssertEqual(max.exactX, "49999999999999999999/50000000000000000000")
        let singularity = try XCTUnwrap(r.rational?.verticalAsymptotes?.first)
        XCTAssertEqual(singularity.x, 1)
        XCTAssertEqual(singularity.exactX, "99999999999999999999/100000000000000000000")
        XCTAssertTrue(pair.allSatisfy { $0.isProven && $0.contactOrder == 2 })
    }

    func testExactTranslatedContactsAndHighOrderInflections() throws {
        let example = try report("(3*x-1)^2+2/7")
        let min = try XCTUnwrap(example.keyPoints.first { $0.kind == .localMinimum })
        XCTAssertEqual(min.exactX, "1/3")
        XCTAssertEqual(min.exactY, "2/7")
        XCTAssertTrue(min.isProven && min.locationIsApproximate)
        let high = try report("-(x-1)^12")
        XCTAssertEqual(high.keyPoints.first { $0.kind == .localMaximum }?.contactOrder, 12)
        let odd = try report("x^17+1")
        XCTAssertEqual(odd.keyPoints.first { $0.kind == .stationaryInflection }?.contactOrder, 17)
        let missing = try report("(x^3-6*x)*(x^2-2)/(x^2-2)")
        XCTAssertEqual(missing.rational?.holes.count, 2)
        XCTAssertTrue(missing.keyPoints.allSatisfy { $0.kind == .zero || $0.kind == .verticalIntercept })
        let numerical = try report("x^6+3*x")
        let candidate = try XCTUnwrap(numerical.keyPoints.first { $0.kind == .localMinimum })
        XCTAssertFalse(candidate.isProven)
        XCTAssertNil(candidate.contactOrder)
    }

    func testReportContinuesToReadOldFieldsAndRespectsBindings() throws {
        let current = try report("1/(x-1)^2")
        let data = try JSONEncoder().encode(current)
        XCTAssertEqual(try JSONDecoder().decode(FunctionFeatureAnalysis.self, from: data), current)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String:Any])
        object.removeValue(forKey: "unboundSymbols")
        var rational = try XCTUnwrap(object["rational"] as? [String:Any])
        for field in ["realExclusionCount", "realPoleCount", "verticalAsymptotes", "numeratorDegree", "denominatorDegree"] {
            rational.removeValue(forKey: field)
        }
        object["rational"] = rational
        let old = try JSONDecoder().decode(FunctionFeatureAnalysis.self,
            from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(old.rational?.verticalAsymptotes)
        XCTAssertEqual(old.rational?.poles?.roots, [1])
        XCTAssertEqual(try report("a+1").unboundSymbols, ["a"])
        XCTAssertEqual(try report("a*x+b").unboundSymbols, ["a","b"])
        var bound = MathEngine()
        bound.setVariable(name: "a", value: .integer(3))
        let r = try FunctionFeatureAnalyzer.analyze("a*x+pi", engine: bound)
        XCTAssertEqual(r.unboundSymbols, [])
        XCTAssertEqual(r.classification, "function")
    }
}
