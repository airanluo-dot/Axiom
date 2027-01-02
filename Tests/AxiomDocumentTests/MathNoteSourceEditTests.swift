import Foundation
import XCTest
import AxiomDocument

final class MathNoteSourceEditTests: XCTestCase {
    func testEmptyInsertionOnlyAppliesToTheCapturedSource() {
        let edit = MathNoteSourceEdit(source: "abcd", range: NSRange(location: 2, length: 0), original: "")
        XCTAssertEqual(edit.applying(MathNoteTokenKind.inlineFormula.encode("x"), to: "abcd"), "ab$x$cd")
        XCTAssertNil(edit.applying(MathNoteTokenKind.inlineFormula.encode("x"), to: "WXYZ"))
        XCTAssertNil(edit.applying(MathNoteTokenKind.value.encode("a"), to: "ab new cd"))
    }

    func testMatchingFormulaAtOldOffsetDoesNotRetargetTheEdit() {
        let source = "A $x$ B $x$"
        let current = "B $x$ A $x$"
        let range = (source as NSString).range(of: "$x$")
        let edit = MathNoteSourceEdit(source: source, range: range, original: "$x$")
        XCTAssertEqual((current as NSString).substring(with: range), edit.original)
        XCTAssertNil(edit.applying("$y$", to: current))
        XCTAssertEqual(edit.applying("$y$", to: source), "A $y$ B $x$")
    }

    func testFormulaReplacementPreservesUnicodeAndSurroundingEditableNote() throws {
        let source = "😀面积 $x^2$；值 {{a}}"
        let formula = try XCTUnwrap(MathNoteTokenizer.tokens(in: source).first { $0.kind == .inlineFormula })
        let edit = MathNoteSourceEdit(source: source, range: formula.range, original: formula.original)
        XCTAssertEqual(edit.applying(MathNoteTokenKind.displayedFormula.encode("x^3"), to: source), "😀面积 $$x^3$$；值 {{a}}")
    }

    func testCanonicallyEquivalentSourceWithDifferentUTF16OffsetsIsRejected() {
        let source = "é$x$", current = "e\u{301}$x$"
        XCTAssertEqual(source, current)
        XCTAssertNotEqual((source as NSString).length, (current as NSString).length)
        let edit = MathNoteSourceEdit(source: source, range: NSRange(location: (source as NSString).length, length: 0), original: "")
        XCTAssertNil(edit.applying("{{a}}", to: current))
        XCTAssertEqual(edit.applying("{{a}}", to: source), "é$x${{a}}")
    }

    func testInvalidOrMismatchedUTF16SelectionsFailWithoutChangingSource() {
        let source = "😀x"
        let invalid = [NSRange(location: -1, length: 0), NSRange(location: 0, length: -1),
                       NSRange(location: Int.max, length: Int.max), NSRange(location: 0, length: Int.max),
                       NSRange(location: 1, length: 0), NSRange(location: 4, length: 0)]
        for range in invalid {
            XCTAssertNil(MathNoteSourceEdit(source: source, range: range, original: "").applying("$a$", to: source),
                         "Invalid UTF-16 range: \(range)")
        }
        XCTAssertNil(MathNoteSourceEdit(source: source, range: NSRange(location: 2, length: 1), original: "y").applying("$a$", to: source),
                     "Mismatched original text at UTF-16 range: \(NSRange(location: 2, length: 1))")
    }

    func testSelectionsCannotSplitSurrogatePairsAtEitherEndpoint() {
        let source = "😀𝑥"
        let text = source as NSString
        let invalid = [NSRange(location: 1, length: 0), NSRange(location: 3, length: 0),
                       NSRange(location: 0, length: 1), NSRange(location: 1, length: 1),
                       NSRange(location: 2, length: 1), NSRange(location: 3, length: 1),
                       NSRange(location: 1, length: 2)]
        for range in invalid {
            let edit = MathNoteSourceEdit(source: source, range: range, original: text.substring(with: range))
            XCTAssertNil(edit.applying("$a$", to: source), "A UTF-16 endpoint splits a surrogate pair: \(range)")
        }
    }

    func testCompleteUnicodeCharacterSelectionsAndInsertionsPreserveNeighbors() {
        let source = "😀e\u{301}𝑥"
        let selections: [(NSRange, String, String)] = [
            (NSRange(location: 0, length: 2), "😀", "$a$e\u{301}𝑥"),
            (NSRange(location: 2, length: 2), "e\u{301}", "😀$a$𝑥"),
            (NSRange(location: 4, length: 2), "𝑥", "😀e\u{301}$a$"),
            (NSRange(location: 0, length: 0), "", "$a$😀e\u{301}𝑥"),
            (NSRange(location: 2, length: 0), "", "😀$a$e\u{301}𝑥"),
            (NSRange(location: 4, length: 0), "", "😀e\u{301}$a$𝑥"),
            (NSRange(location: 6, length: 0), "", "😀e\u{301}𝑥$a$")
        ]
        for (range, original, expected) in selections {
            let edit = MathNoteSourceEdit(source: source, range: range, original: original)
            XCTAssertEqual(edit.applying("$a$", to: source), expected, "Valid complete-character range: \(range)")
        }
    }
}
