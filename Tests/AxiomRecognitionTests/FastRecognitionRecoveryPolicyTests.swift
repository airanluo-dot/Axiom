import Testing
@testable import AxiomRecognition

// These exercise capability selection only. They are not native execution
// receipts and provide no supplied transcript or candidate to the recognizer.
@Test func fastRecoveryKeepsExplicitLanguagePriorityAndScripts() throws {
    let supported = ["en-US", "fr-FR", "zh-Hans", "zh-Hant"]
    #expect(try RecognitionRecoveryPolicy.selectedFastLanguages(["fr-FR", "en-US"], supported: supported,
        systemDefaults: ["zh-Hans"]) == ["fr-FR", "en-US"])
    #expect(try RecognitionRecoveryPolicy.selectedFastLanguages(["zh_Hant", "en-US"], supported: supported,
        systemDefaults: ["zh-Hans"]) == ["zh-Hant", "en-US"])
    #expect(throws: (any Error).self) {
        try RecognitionRecoveryPolicy.selectedFastLanguages(["zh-Hant"], supported: ["en-US", "zh-Hans"],
            systemDefaults: ["en-US"])
    }
}

@Test func fastRecoveryUsesOnlySupportedRuntimeDefaultsWhenHintsAreAbsent() throws {
    #expect(try RecognitionRecoveryPolicy.selectedFastLanguages([], supported: ["fr-FR", "en-US"],
        systemDefaults: ["en-US"]) == ["en-US"])
    #expect(throws: (any Error).self) {
        try RecognitionRecoveryPolicy.selectedFastLanguages([], supported: ["en-US"], systemDefaults: [])
    }
    #expect(throws: (any Error).self) {
        try RecognitionRecoveryPolicy.selectedFastLanguages([], supported: ["en-US"], systemDefaults: ["ja-JP"])
    }
}
