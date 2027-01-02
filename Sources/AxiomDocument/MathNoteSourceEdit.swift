import Foundation

/// A pending native note edit is anchored to the entire source shown when its
/// selection was captured. An empty insertion range cannot identify that source
/// on its own, and an identical formula can occur at a different logical place.
public struct MathNoteSourceEdit: Equatable, Sendable {
    public let source: String
    public let range: NSRange
    public let original: String

    public init(source: String, range: NSRange, original: String) {
        self.source = source; self.range = range; self.original = original
    }

    public func applying(_ replacement: String, to currentSource: String) -> String? {
        // Swift String equality accepts canonically equivalent spellings, but
        // their UTF-16 offsets can differ. NSTextView selections require an
        // exact source match, including those spellings.
        guard currentSource.utf16.elementsEqual(source.utf16) else { return nil }
        let text = currentSource as NSString
        guard range.location >= 0, range.length >= 0,
              range.location <= text.length, range.length <= text.length - range.location,
              Range(range, in: currentSource) != nil,
              text.substring(with: range).utf16.elementsEqual(original.utf16) else { return nil }
        return text.replacingCharacters(in: range, with: replacement)
    }
}
