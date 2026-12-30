import Foundation
import Testing
@testable import AxiomRecognition

@Test func formulaByteDecodingPreservesCharactersAcrossTokenBoundaries() throws {
    // Actual locked-vocabulary token strings: IDs 181/253/271, 185/132/254,
    // and 161/132. Individual-token UTF-8 decoding corrupts these characters.
    let radical = try FormulaByteTokenizer.decodeByteTokens(["â", "Ī", "ļ"])
    #expect(radical.text == "√" && radical.validUTF8 && Array(radical.bytes) == [226, 136, 154])
    let chinese = try FormulaByteTokenizer.decodeByteTokens(["æ", "±", "ī"])
    #expect(chinese.text == "汉" && chinese.validUTF8 && Array(chinese.bytes) == [230, 177, 137])
    let alpha = try FormulaByteTokenizer.decodeByteTokens(["Î", "±"])
    #expect(alpha.text == "α" && alpha.validUTF8)
    let partial = try FormulaByteTokenizer.decodeByteTokens(["â"])
    #expect(!partial.validUTF8 && partial.bytes == Data([226]))
    #expect(throws: (any Error).self) { try FormulaByteTokenizer.decodeByteTokens(["√"]) }
}

@Test func formulaRegionSeparatorsAreNeverImplicitMultiplication() {
    let actualMultiRegionOutput = #"\frac { x + 1 } { 2 } \quad x ^ { 2 } \quad \sqrt { x + 1 }"#
    #expect(FormulaImageReviewPolicy.regionSelectionReasons(in: actualMultiRegionOutput) == ["top-level-spacing-or-region-separator"])
    #expect(!FormulaImageReviewPolicy.regionSelectionReasons(in: #"x^2 \\ y^2"#).isEmpty)
    #expect(!FormulaImageReviewPolicy.regionSelectionReasons(in: #"\begin{aligned}x&=1\\y&=2\end{aligned}"#).isEmpty)
    #expect(FormulaImageReviewPolicy.regionSelectionReasons(in: #"\begin{bmatrix}1&2\\3&4\end{bmatrix}"#).isEmpty)
    let actualCases = #"\left\{ \begin{array} { l l } { - \left( x \right) } & { \left( x < 0 \right) } \\ { x } & { \left( x \geq 0 \right) } \end{array} \right."#
    #expect(FormulaImageReviewPolicy.regionSelectionReasons(in: actualCases).isEmpty)
    #expect(FormulaImageReviewPolicy.regionSelectionReasons(in: #"\sqrt [3]{8}"#).isEmpty)
}

@Test func formulaDecoderBoundsDoNotPretendTruncationIsAnEndToken() throws {
    #expect(try FormulaRecognitionOptions().validated().maxSteps == 1024)
    for options in [FormulaRecognitionOptions(maxSteps: 0), FormulaRecognitionOptions(maxSteps: 1025),
                    FormulaRecognitionOptions(timeoutSeconds: 0), FormulaRecognitionOptions(timeoutSeconds: .infinity),
                    FormulaRecognitionOptions(timeoutSeconds: 120.1)] {
        #expect(throws: (any Error).self) { try options.validated() }
    }
    let repeated = Array(repeating: [47, 81, 62], count: 8).flatMap { $0 }
    #expect(formulaRepeatedSuffix(repeated) == 3)
    #expect(formulaRepeatedSuffix(Array(repeated.dropLast())) == nil)
    #expect(formulaRepeatedSuffix([1, 2, 3, 4]) == nil)
    #expect(FormulaRecognitionTermination.maximumSteps.rawValue != FormulaRecognitionTermination.endToken.rawValue)
}

@Test func formulaExtensionDoesNotChangeLegacyTextOCRJSON() throws {
    let legacy = #"{"text":"Axiom 12345","lines":[{"text":"Axiom 12345","confidence":0.95,"alternatives":[]}],"source":"vision-image","engineVersion":"legacy-fixture","languageHints":["en-US"],"requiresCorrection":true,"notes":[]}"#
    let decoded = try JSONDecoder().decode(RecognitionResult.self, from: Data(legacy.utf8))
    #expect(decoded.formula == nil && decoded.source == "vision-image")
    #expect(decoded.text == "Axiom 12345" && decoded.lines.first?.confidence == 0.95)
    #expect(decoded.requiresCorrection && decoded.languageHints == ["en-US"])
}
