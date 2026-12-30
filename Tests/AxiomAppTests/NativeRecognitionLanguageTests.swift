import Testing
@testable import AxiomApp

@Test func nativeRecognitionLanguageControlsKeepAutomaticAndExplicitScriptsDistinct() throws {
    #expect(try NativeRecognitionLanguageChoice.automatic.hints(custom: "ignored").isEmpty)
    #expect(try NativeRecognitionLanguageChoice.simplifiedChinese.hints(custom: "") == ["zh-Hans"])
    #expect(try NativeRecognitionLanguageChoice.traditionalChinese.hints(custom: "") == ["zh-Hant"])
    #expect(try NativeRecognitionLanguageChoice.english.hints(custom: "") == ["en-US"])
    let custom = try NativeRecognitionLanguageChoice.custom.hints(custom: " zh-Hant，en-US ; zh-Hant ")
    #expect(custom == ["zh-Hant", "en-US"])
    #expect(throws: (any Error).self) { try NativeRecognitionLanguageChoice.custom.hints(custom: " ,； ") }
    #expect(throws: (any Error).self) {
        try NativeRecognitionLanguageChoice.custom.hints(custom: String(repeating: "en-US,", count: 17))
    }
}
