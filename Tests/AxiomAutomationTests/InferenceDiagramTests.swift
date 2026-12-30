import Foundation
import XCTest
import AxiomNumerics
@testable import AxiomAutomation
#if canImport(FoundationXML)
import FoundationXML
#endif

private final class InferenceSVGReader: NSObject, XMLParserDelegate {
    struct Element { let name: String; let attributes: [String: String] }
    var elements: [Element] = []
    var text = ""
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        elements.append(Element(name: elementName, attributes: attributeDict))
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
}

final class InferenceDiagramTests: XCTestCase {
    private func normalTest(_ score: Double, alternative: TestAlternative = .twoSided) throws -> HypothesisTestResult {
        try Statistics.zTest(count: 100, mean: score, populationMean: 0, populationStandardDeviation: 10, alternative: alternative)
    }

    private func readSVG(_ source: String) throws -> InferenceSVGReader {
        let reader = InferenceSVGReader(), parser = XMLParser(data: Data(source.utf8))
        parser.delegate = reader
        XCTAssertTrue(parser.parse(), parser.parserError?.localizedDescription ?? "Invalid SVG")
        return reader
    }

    func testNormalTwoTailsUseIndependentProbabilitiesAndExactThresholds() throws {
        let diagram = try InferenceDiagrams.make(test: normalTest(2), operation: "ztest", samples: 101)
        XCTAssertEqual(diagram.distribution, .standardNormal)
        XCTAssertEqual(diagram.thresholds, [-2, 2])
        XCTAssertEqual(diagram.pValue, 0.04550026389635842, accuracy: 2e-15)
        XCTAssertEqual(diagram.recomputedPValue, diagram.pValue, accuracy: 2e-15)
        XCTAssertEqual(diagram.tails.count, 2)
        let left = try XCTUnwrap(diagram.tails.first { $0.side == .left })
        let right = try XCTUnwrap(diagram.tails.first { $0.side == .right })
        XCTAssertNil(left.lower); XCTAssertEqual(left.upper, -2)
        XCTAssertEqual(right.lower, 2); XCTAssertNil(right.upper)
        XCTAssertEqual(left.points.last?.x, -2)
        XCTAssertEqual(right.points.first?.x, 2)
        XCTAssertTrue(left.points.allSatisfy { $0.x <= -2 })
        XCTAssertTrue(right.points.allSatisfy { $0.x >= 2 })
        // Independent standard-normal references. The viewport is [-4,4],
        // so both small omitted tails remain numeric parts of the p-value.
        let singleTail = 0.02275013194817921, outside = 0.00003167124183311998
        for tail in diagram.tails {
            XCTAssertEqual(tail.probability, singleTail, accuracy: 1e-15)
            XCTAssertEqual(tail.clippedProbability, outside, accuracy: 1e-18)
            XCTAssertEqual(tail.visibleProbability, singleTail - outside, accuracy: 1e-15)
        }
        XCTAssertEqual(diagram.omittedLeftProbability, outside, accuracy: 1e-18)
        XCTAssertEqual(diagram.omittedRightProbability, outside, accuracy: 1e-18)
        let mode = try XCTUnwrap(diagram.density.first { $0.x == 0 })
        XCTAssertEqual(mode.density, 1 / sqrt(2 * Double.pi), accuracy: 1e-15)
        let coarse = try InferenceDiagrams.make(test: normalTest(2), operation: "ztest", samples: 113)
        XCTAssertEqual(coarse.pValue, diagram.pValue)
        XCTAssertEqual(coarse.tails.map(\.probability), diagram.tails.map(\.probability))
    }

    func testOneSidedNegativeScorePreservesDirectionInsteadOfTakingAbsoluteValue() throws {
        let left = try InferenceDiagrams.make(test: normalTest(-2, alternative: .less), operation: "proportionZ")
        let right = try InferenceDiagrams.make(test: normalTest(-2, alternative: .greater), operation: "twoSampleZ")
        XCTAssertEqual(left.thresholds, [-2]); XCTAssertEqual(right.thresholds, [-2])
        XCTAssertEqual(left.pValue, 0.02275013194817921, accuracy: 1e-15)
        XCTAssertEqual(right.pValue, 0.9772498680518208, accuracy: 1e-15)
        XCTAssertEqual(left.tails.count, 1); XCTAssertEqual(right.tails.count, 1)
        XCTAssertEqual(left.tails[0].side, .left); XCTAssertEqual(right.tails[0].side, .right)
        XCTAssertTrue(left.tails[0].points.allSatisfy { $0.x <= -2 })
        XCTAssertTrue(right.tails[0].points.allSatisfy { $0.x >= -2 })
        XCTAssertEqual(right.tails[0].points.first?.x, -2)
    }

    func testStudentTUsesDegreesOfFreedomAndCauchyAnalyticTail() throws {
        let test = try Statistics.tTest(count: 2, mean: 1, sampleStandardDeviation: sqrt(2.0), populationMean: 0)
        let diagram = try InferenceDiagrams.make(test: test, operation: "ttest")
        XCTAssertEqual(diagram.distribution, .studentT)
        XCTAssertEqual(diagram.degreesOfFreedom, 1)
        XCTAssertEqual(diagram.statistic, 1, accuracy: 1e-15)
        XCTAssertEqual(diagram.pValue, 0.5, accuracy: 1e-15)
        XCTAssertEqual(diagram.omittedRightProbability, atan(1 / diagram.xMaximum) / .pi, accuracy: 1e-16)
        for tail in diagram.tails { XCTAssertEqual(tail.probability, 0.25, accuracy: 1e-15) }
        for point in diagram.density {
            XCTAssertEqual(point.density, 1 / (Double.pi * (1 + point.x * point.x)), accuracy: 4e-15)
        }
    }

    func testChiSquareRightTailMatchesExponentialClosedFormAtTwoDegrees() throws {
        let test = try Statistics.chiSquareGoodnessOfFit(observed: [15, 10, 5], expected: [10, 10, 10])
        let diagram = try InferenceDiagrams.make(test: test, operation: "chiSquareGoodnessOfFit")
        XCTAssertEqual(diagram.distribution, .chiSquared)
        XCTAssertEqual(diagram.degreesOfFreedom, 2)
        XCTAssertEqual(diagram.statistic, 5)
        XCTAssertEqual(diagram.pValue, Foundation.exp(-2.5), accuracy: 2e-15)
        XCTAssertEqual(diagram.tails.count, 1)
        XCTAssertEqual(diagram.tails[0].side, .right)
        XCTAssertEqual(diagram.tails[0].points.first?.x, 5)
        XCTAssertEqual(diagram.omittedLeftProbability, 0)
        XCTAssertEqual(diagram.omittedRightProbability, Foundation.exp(-diagram.xMaximum / 2), accuracy: 1e-17)
        for point in diagram.density {
            XCTAssertEqual(point.density, 0.5 * Foundation.exp(-point.x / 2), accuracy: 2e-15)
        }
    }

    func testChiSquareSingularityIsOmittedAndQuantifiedWithoutFabricatingZeroDensity() throws {
        let test = try Statistics.chiSquareGoodnessOfFit(observed: [10, 10], expected: [10, 10])
        let diagram = try InferenceDiagrams.make(test: test, operation: "chisqgof")
        XCTAssertEqual(diagram.statistic, 0); XCTAssertEqual(diagram.pValue, 1)
        XCTAssertGreaterThan(diagram.xMinimum, 0)
        XCTAssertFalse(diagram.statisticVisible)
        XCTAssertTrue(diagram.density.allSatisfy { $0.x > 0 && $0.density.isFinite })
        XCTAssertFalse(diagram.density.contains { $0.x == 0 })
        XCTAssertTrue(diagram.warnings.contains { $0.contains("unbounded at zero") })
        // Chi-square(1) = Z², independently giving its lower/upper probabilities.
        let left = Foundation.erf(sqrt(diagram.xMinimum / 2))
        let right = Foundation.erfc(sqrt(diagram.xMaximum / 2))
        XCTAssertEqual(diagram.omittedLeftProbability, left, accuracy: 1e-15)
        XCTAssertEqual(diagram.omittedRightProbability, right, accuracy: 1e-15)
        XCTAssertEqual(diagram.tails[0].visibleProbability, 1 - left - right, accuracy: 2e-15)
        XCTAssertEqual(diagram.tails[0].clippedProbability, left + right, accuracy: 2e-15)
        let source = try InferenceDiagrams.svg(diagram: diagram)
        XCTAssertTrue(source.contains("unbounded at zero"))
        XCTAssertFalse(source.contains("NaN")); XCTAssertFalse(source.contains("Infinity"))
    }

    func testExtremeNonzeroTailIsRetainedOutsideFiniteViewport() throws {
        let diagram = try InferenceDiagrams.make(test: normalTest(20), operation: "ztest")
        XCTAssertFalse(diagram.statisticVisible)
        XCTAssertEqual(diagram.statistic, 20)
        XCTAssertEqual(diagram.pValue / 5.507248237212311e-89, 1, accuracy: 5e-13)
        XCTAssertTrue(diagram.tails.allSatisfy { $0.points.isEmpty && $0.visibleProbability == 0 })
        XCTAssertTrue(diagram.tails.allSatisfy { $0.probability > 0 && $0.clippedProbability == $0.probability })
        let reader = try readSVG(InferenceDiagrams.svg(diagram: diagram, width: 640, height: 360))
        XCTAssertEqual(reader.elements.filter { $0.attributes["class"] == "inference-offscreen" }.count, 1)
        XCTAssertEqual(reader.elements.filter { $0.attributes["class"]?.hasPrefix("inference-tail ") == true }.count, 0)
        XCTAssertTrue(reader.text.contains("statistic 20"))
        XCTAssertTrue(reader.text.contains("not zero"))
    }

    func testSVGHasSeparateTailPolygonsAndSurvivesCodableRoundTrip() throws {
        let diagram = try InferenceDiagrams.make(test: normalTest(-2), operation: "ztest")
        let data = try JSONEncoder().encode(diagram)
        let decoded = try JSONDecoder().decode(InferenceDiagram.self, from: data)
        XCTAssertEqual(decoded, diagram)
        let reader = try readSVG(InferenceDiagrams.svg(diagram: decoded, width: 320, height: 240))
        let tails = reader.elements.filter { $0.name == "path" && $0.attributes["class"]?.hasPrefix("inference-tail ") == true }
        XCTAssertEqual(tails.count, 2)
        XCTAssertEqual(Set(tails.compactMap { $0.attributes["class"] }), ["inference-tail left", "inference-tail right"])
        XCTAssertEqual(Set(tails.compactMap { $0.attributes["data-threshold"] }.compactMap(Double.init)), [-2, 2])
        XCTAssertTrue(tails.allSatisfy { $0.attributes["d"]?.hasSuffix(" Z") == true })
        XCTAssertEqual(reader.elements.filter { $0.attributes["class"] == "inference-density" }.count, 1)
        XCTAssertEqual(reader.elements.filter { $0.attributes["class"] == "inference-statistic" }.count, 1)
        XCTAssertTrue(reader.text.contains("Statistic -2"))
        XCTAssertTrue(reader.elements.contains { $0.name == "desc" && $0.attributes["id"] == "inference-description" })
    }

    func testRejectsWrongFamiliesContradictoryPValuesAndInvalidRenderingSizes() throws {
        let normal = try normalTest(2)
        XCTAssertThrowsError(try InferenceDiagrams.make(test: normal, operation: "summary"))
        XCTAssertThrowsError(try InferenceDiagrams.make(test: normal, operation: "ttest"))
        XCTAssertThrowsError(try InferenceDiagrams.make(test: normal, operation: "ztest", samples: 100))
        let student = try Statistics.tTest(count: 2, mean: 1, sampleStandardDeviation: sqrt(2.0), populationMean: 0)
        XCTAssertThrowsError(try InferenceDiagrams.make(test: student, operation: "ztest"))
        let inconsistent = Data("{\"statistic\":8,\"pValue\":0,\"alternative\":\"twoSided\",\"method\":\"contradictory fixture\"}".utf8)
        let invalid = try JSONDecoder().decode(HypothesisTestResult.self, from: inconsistent)
        XCTAssertThrowsError(try InferenceDiagrams.make(test: invalid, operation: "ztest"))
        let diagram = try InferenceDiagrams.make(test: normal, operation: "ztest")
        XCTAssertThrowsError(try InferenceDiagrams.svg(diagram: diagram, width: 319))
        XCTAssertThrowsError(try InferenceDiagrams.svg(diagram: diagram, height: 239))
    }
}
