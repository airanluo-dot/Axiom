import Foundation
import Testing
import AxiomRecognition
import AxiomMath

private struct GlyphFixture {
    var text: String
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    init(_ text: String, _ x: Double, _ y: Double, _ width: Double, _ height: Double) {
        self.text = text; self.x = x; self.y = y; self.width = width; self.height = height
    }
}

/// These fixtures test geometry and provenance deterministically. They do not
/// claim that Vision recognizes every corresponding image or handwriting.
private func source(_ glyphs: [GlyphFixture]) -> RecognitionLayoutSource {
    let observations = glyphs.map { RecognitionLine(text: $0.text) }
    let tokens = glyphs.enumerated().map { index, value in
        RecognitionLayoutToken(id: "fixture-\(index)", text: value.text, observationIndex: index,
            rangeLocation: 0, rangeLength: (value.text as NSString).length,
            bounds: RecognitionBounds(x: value.x, y: value.y, width: value.width, height: value.height, unit: "normalized", origin: "bottomLeft"))
    }
    return RecognitionLayoutSource(engineVersion: "geometry-test-fixture", recognitionLevel: "fixture", observations: observations, tokens: tokens)
}

@Test func fractionProposalRequiresAnObservedRuleAndBothRows() throws {
    let fixture = source([GlyphFixture("x", 0.35, 0.7, 0.08, 0.1), GlyphFixture("+", 0.45, 0.7, 0.08, 0.1),
        GlyphFixture("1", 0.55, 0.7, 0.06, 0.1), GlyphFixture("−", 0.33, 0.59, 0.30, 0.01), GlyphFixture("2", 0.46, 0.45, 0.06, 0.1)])
    let proposal = try #require(MathLayoutRecognition.candidates(from: fixture).first { $0.kind == "fraction" })
    #expect(proposal.expression == "(x+1)/(2)")
    #expect(proposal.requiresCorrection)
    #expect(Set(proposal.sourceTokenIDs) == Set(fixture.tokens.map(\.id)))
    #expect(proposal.sourceObservationIndices == [0, 1, 2, 3, 4])
    #expect(!proposal.evidence.isEmpty && !proposal.limitations.isEmpty)
    var missingRule = fixture
    missingRule.tokens.removeAll { $0.text == "−" }
    #expect(try !MathLayoutRecognition.candidates(from: missingRule).contains { $0.kind == "fraction" })
    var missingDenominator = fixture
    missingDenominator.tokens.removeAll { $0.text == "2" }
    #expect(try !MathLayoutRecognition.candidates(from: missingDenominator).contains { $0.kind == "fraction" })
}

@Test func scriptsRetainTheCompleteAdjacentIdentifierAndDoNotPromoteBaselineDigits() throws {
    let fixture = source([GlyphFixture("1", 0.12, 0.4, 0.055, 0.12), GlyphFixture("2", 0.18, 0.4, 0.055, 0.12), GlyphFixture("3", 0.25, 0.52, 0.04, 0.06)])
    let powers = try MathLayoutRecognition.candidates(from: fixture).filter { $0.kind == "superscript" }
    #expect(powers.map(\.expression) == ["(12)^(3)"])
    let baseline = source([GlyphFixture("x", 0.2, 0.4, 0.08, 0.12), GlyphFixture("2", 0.29, 0.4, 0.06, 0.12)])
    #expect(try !MathLayoutRecognition.candidates(from: baseline).contains { $0.kind == "superscript" || $0.kind == "subscript" })
    let subscripted = source([GlyphFixture("a", 0.2, 0.4, 0.08, 0.12), GlyphFixture("n", 0.29, 0.34, 0.05, 0.06)])
    #expect(try MathLayoutRecognition.candidates(from: subscripted).contains { $0.kind == "subscript" && $0.expression == "a_{n}" })
}

@Test func radicalExtentRemainsExplicitlyAmbiguous() throws {
    let fixture = source([GlyphFixture("√", 0.15, 0.4, 0.08, 0.14), GlyphFixture("x", 0.24, 0.42, 0.07, 0.1),
        GlyphFixture("+", 0.32, 0.42, 0.07, 0.1), GlyphFixture("1", 0.40, 0.42, 0.05, 0.1)])
    let candidates = try MathLayoutRecognition.candidates(from: fixture).filter { $0.kind == "radical" }
    #expect(Set(candidates.map(\.expression)) == ["sqrt(x)", "sqrt(x+1)"])
    #expect(candidates.allSatisfy { $0.requiresCorrection && $0.limitations.contains { $0.contains("overbar") } })
}

@Test func matricesNeedObservedBracketsAndRectangularAlignedCells() throws {
    let fixture = source([GlyphFixture("[", 0.1, 0.3, 0.03, 0.4), GlyphFixture("]", 0.5, 0.3, 0.03, 0.4),
        GlyphFixture("1", 0.2, 0.55, 0.04, 0.07), GlyphFixture("2", 0.36, 0.55, 0.04, 0.07),
        GlyphFixture("3", 0.2, 0.38, 0.04, 0.07), GlyphFixture("4", 0.36, 0.38, 0.04, 0.07)])
    let candidate = try #require(MathLayoutRecognition.candidates(from: fixture).first { $0.kind == "matrix" })
    #expect(candidate.expression == "matrix([[1,2],[3,4]])")
    var noBrackets = fixture
    noBrackets.tokens.removeAll { $0.text == "[" || $0.text == "]" }
    #expect(try !MathLayoutRecognition.candidates(from: noBrackets).contains { $0.kind == "matrix" })
    var irregular = fixture
    irregular.tokens.removeAll { $0.text == "4" }
    #expect(try !MathLayoutRecognition.candidates(from: irregular).contains { $0.kind == "matrix" })
}

@Test func layoutProvenanceRejectsInventedTextRangesAndInvalidCoordinates() throws {
    var fixture = source([GlyphFixture("x", 0.2, 0.4, 0.08, 0.12)])
    fixture.tokens[0].text = "y"
    #expect(throws: (any Error).self) { try MathLayoutRecognition.candidates(from: fixture) }
    fixture.tokens[0].text = "x"
    fixture.tokens[0].bounds.x = .nan
    #expect(throws: (any Error).self) { try MathLayoutRecognition.candidates(from: fixture) }
    fixture.tokens[0].bounds.x = 0.2
    fixture.tokens[0].bounds.origin = "topLeft"
    #expect(throws: (any Error).self) { try MathLayoutRecognition.candidates(from: fixture) }
    fixture.tokens[0].bounds.origin = "bottomLeft"
    fixture.observations[0].text = "😀α"
    fixture.tokens[0].text = "α"
    fixture.tokens[0].rangeLocation = 2
    #expect(try MathLayoutRecognition.candidates(from: fixture).isEmpty)
    fixture.tokens[0].rangeLocation = 1
    #expect(throws: (any Error).self) { try MathLayoutRecognition.candidates(from: fixture) }
}

@Test func piecewiseProposalsRequireARecognizedBraceAndActualConditions() throws {
    let fixture = source([GlyphFixture("{", 0.08, 0.25, 0.04, 0.5),
        GlyphFixture("1", 0.20, 0.57, 0.04, 0.08), GlyphFixture("x≥0", 0.39, 0.57, 0.18, 0.08),
        GlyphFixture("-1", 0.20, 0.34, 0.06, 0.08), GlyphFixture("x<0", 0.39, 0.34, 0.18, 0.08)])
    let candidate = try #require(MathLayoutRecognition.candidates(from: fixture).first { $0.kind == "piecewise" })
    #expect(candidate.expression == "{x≥0:1,x<0:-1}" && candidate.requiresCorrection)
    let engine = MathEngine()
    #expect(try engine.evaluateReal(candidate.expression, variables: ["x": 0]) == 1)
    #expect(try engine.evaluateReal(candidate.expression, variables: ["x": -1]) == -1)
    var noBrace = fixture
    noBrace.tokens.removeFirst()
    #expect(try !MathLayoutRecognition.candidates(from: noBrace).contains { $0.kind == "piecewise" })
    var noConditions = fixture
    noConditions.tokens[2].text = "123"
    noConditions.observations[2].text = "123"
    noConditions.tokens[2].rangeLength = 3
    #expect(try !MathLayoutRecognition.candidates(from: noConditions).contains { $0.kind == "piecewise" })
}

@Test func optionalLayoutFieldsPreserveLegacyRecognitionJSON() throws {
    let old = #"{"text":"x","lines":[],"source":"vision-image","engineVersion":"legacy-fixture","languageHints":[],"requiresCorrection":true,"notes":[]}"#
    let decoded = try JSONDecoder().decode(RecognitionResult.self, from: Data(old.utf8))
    #expect(decoded.layoutSource == nil && decoded.layoutCandidates == nil)
    let layout = source([GlyphFixture("x", 0.2, 0.4, 0.08, 0.12), GlyphFixture("2", 0.29, 0.52, 0.05, 0.06)])
    let result = RecognitionResult(text: "primary", lines: [], source: "fixture", engineVersion: "fixture", languageHints: [],
        layoutSource: layout, layoutCandidates: try MathLayoutRecognition.candidates(from: layout))
    #expect(try JSONDecoder().decode(RecognitionResult.self, from: JSONEncoder().encode(result)) == result)
    #expect(result.text == "primary")
}
