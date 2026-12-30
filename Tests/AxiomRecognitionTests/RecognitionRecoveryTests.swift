import Foundation
import Testing
@testable import AxiomRecognition

@Test func recognitionRecoveryUsesAtMostTwoActuallySupportedEarlierRevisions() {
    #expect(RecognitionRecoveryPolicy.alternativeRevisions(supported: [3, 1, 2, 2, 0, -1], failedRevision: 3) == [2, 1])
    #expect(RecognitionRecoveryPolicy.alternativeRevisions(supported: [1, 9, 3, 7, 6, 5], failedRevision: 8) == [7, 6])
    #expect(RecognitionRecoveryPolicy.alternativeRevisions(supported: [3, 4], failedRevision: 3).isEmpty)
    #expect(RecognitionRecoveryPolicy.alternativeRevisions(supported: [], failedRevision: 3).isEmpty)
}

@Test func recognitionRecoveryPreservesExplicitLanguageScriptsAndPriority() throws {
    let supported = ["en-US", "zh-Hans", "zh-Hant", "fr-FR"]
    let actual = try RecognitionRecoveryPolicy.selectedLanguages(["zh_Hant", "en-US", "zh_Hant"], supported: supported)
    #expect(actual == ["zh-Hant", "en-US"])
    #expect(try RecognitionRecoveryPolicy.selectedLanguages([], supported: supported).isEmpty)
    #expect(throws: (any Error).self) {
        try RecognitionRecoveryPolicy.selectedLanguages(["zh-Hant"], supported: ["zh-Hans", "en-US"])
    }
    #expect(throws: (any Error).self) {
        try RecognitionRecoveryPolicy.selectedLanguages(["ja-JP"], supported: supported)
    }
}

@Test func olderAccurateModelsCannotPretendToAutoDetectOrMixIncompatibleLanguages() throws {
    try RecognitionRecoveryPolicy.validateLegacyLanguageGroup(["zh-Hant", "en-US"], revision: 2)
    try RecognitionRecoveryPolicy.validateLegacyLanguageGroup(["en-US", "fr-FR"], revision: 2)
    try RecognitionRecoveryPolicy.validateLegacyLanguageGroup([], revision: 3)
    #expect(throws: (any Error).self) { try RecognitionRecoveryPolicy.validateLegacyLanguageGroup([], revision: 2) }
    #expect(throws: (any Error).self) {
        try RecognitionRecoveryPolicy.validateLegacyLanguageGroup(["zh-Hans", "fr-FR"], revision: 2)
    }
}

@Test func recognitionConfigurationAndRecoveryHistoryStayMachineReadableAndBackwardCompatible() throws {
    let configuration = RecognitionRequestConfiguration(recognitionLevel: "accurate", supportedRevisions: ["1", "2", "3"],
        languageHints: ["zh_Hant", "en-US"], recognitionLanguages: ["zh-Hant", "en-US"],
        supportedRecognitionLanguages: ["en-US", "zh-Hans", "zh-Hant"], automaticallyDetectsLanguage: false,
        usesLanguageCorrection: false)
    var previous = RecognitionFailure(stage: "swift.accurate.perform", engineVersion: "fixture revision3",
        error: NSError(domain: "fixture.model", code: 11))
    previous.requestConfiguration = configuration
    previous.recoveryNotes = ["No alternate language was selected."]
    let result = RecognitionResult(text: "", lines: [], source: "fixture", engineVersion: "fixture revision 2", languageHints: ["zh-Hant", "en-US"],
        nativeFailures: [previous], recognitionLevel: "accurate", requestConfiguration: configuration)
    let encoder = JSONEncoder(), decoder = JSONDecoder()
    let encoded = try encoder.encode(result)
    let decoded = try decoder.decode(RecognitionResult.self, from: encoded)
    #expect(decoded == result)
    #expect(decoded.nativeFailures?.first?.requestConfiguration == configuration)
    #expect(previous.summary.contains("No alternate language was selected."))
    var old = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    old.removeValue(forKey: "requestConfiguration")
    old.removeValue(forKey: "nativeFailures")
    let legacy = try decoder.decode(RecognitionResult.self, from: JSONSerialization.data(withJSONObject: old))
    #expect(legacy.requestConfiguration == nil && legacy.recognitionLevel == "accurate")
    var oldFailure = try #require(JSONSerialization.jsonObject(with: encoder.encode(previous)) as? [String: Any])
    oldFailure.removeValue(forKey: "requestConfiguration")
    let legacyFailure = try decoder.decode(RecognitionFailure.self, from: JSONSerialization.data(withJSONObject: oldFailure))
    #expect(legacyFailure.requestConfiguration == nil && legacyFailure.domain == "fixture.model")
}
