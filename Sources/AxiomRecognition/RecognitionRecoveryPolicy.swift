import Foundation

/// A bounded capability policy, not an OCR model. It never manufactures text,
/// relabels recognition quality, guesses an image's language or enables an
/// algorithm that the operating system did not advertise.
enum RecognitionRecoveryPolicy {
    static func alternativeRevisions(supported: [Int], failedRevision: Int) -> [Int] {
        Array(Set(supported.filter { $0 > 0 && $0 < failedRevision }).sorted(by: >).prefix(2))
    }

    /// An explicit script is preserved: Traditional Chinese cannot silently
    /// become Simplified Chinese merely because both identifiers start with zh.
    static func selectedLanguages(_ hints: [String], supported: [String]) throws -> [String] {
        var selected: [String] = []
        for hint in hints {
            let identifier = hint.replacingOccurrences(of: "_", with: "-")
            let language = Locale.Language(identifier: identifier)
            let match = supported.first {
                $0.replacingOccurrences(of: "_", with: "-").caseInsensitiveCompare(identifier) == .orderedSame
            } ?? supported.first {
                Locale.Language(identifier: $0).isEquivalent(to: language)
            } ?? supported.first {
                let candidate = Locale.Language(identifier: $0)
                return language.languageCode != nil && candidate.languageCode == language.languageCode
                    && (language.script == nil || candidate.script == language.script)
            }
            guard let match else { throw RecognitionError.unsupportedLanguage(hint) }
            if !selected.contains(match) { selected.append(match) }
        }
        return selected
    }

    /// Fast recognition cannot auto-detect the image language. Preserve all
    /// explicit hints, or validate the request's actual runtime defaults. Never
    /// choose the first supported language merely to make a request run.
    static func selectedFastLanguages(_ hints: [String], supported: [String], systemDefaults: [String]) throws -> [String] {
        let requested = hints.isEmpty ? systemDefaults : hints
        guard !requested.isEmpty else {
            throw RecognitionError.unsupportedLanguage("fast recognition without explicit hints or runtime-provided default languages")
        }
        return try selectedLanguages(requested, supported: supported)
    }

    /// Revision 3 introduced automatic language identification for accurate
    /// recognition. Older models require an explicit compatible language group.
    /// Chinese may be combined with English, not with other Latin models.
    static func validateLegacyLanguageGroup(_ languages: [String], revision: Int) throws {
        guard revision < 3 else { return }
        guard !languages.isEmpty else {
            throw RecognitionError.unsupportedLanguage("automatic language detection in Vision revision \(revision); choose an explicit language")
        }
        let codes = Set(languages.compactMap { Locale.Language(identifier: $0).languageCode?.identifier })
        if codes.contains("zh"), !codes.isSubset(of: ["zh", "en"]) {
            throw RecognitionError.unsupportedLanguage("the requested Chinese and non-English language combination in Vision revision \(revision)")
        }
    }
}
