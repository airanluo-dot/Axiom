import XCTest
@testable import AxiomDocument

final class MarkdownCodeRangeTests: XCTestCase {
    func testMultilineInlineCodeClosesBeforeALineStartRunCanOpenAFence() {
        let source = "`$x$` 与 ```\n{{a}}\n```"
        let tokens = MathNoteTokenizer.tokens(in: source)
        XCTAssertTrue(tokens.allSatisfy { $0.kind == nil })
        XCTAssertEqual(tokens.map(\.original).joined(), source)
        XCTAssertEqual(MathNoteTokenizer.codeRanges(in: source).map { (source as NSString).substring(with: $0) },
                       ["`$x$`", "```\n{{a}}\n```"])

        let continued = source + "，可显示 $x^2$"
        XCTAssertEqual(MathNoteTokenizer.tokens(in: continued).filter { $0.kind == .inlineFormula }.map(\.expression), ["x^2"])

        // A genuine line-start fence encountered first still owns its body;
        // a backtick inside it cannot pair with a later outside backtick.
        let fenced = "```text\n` $$1$$\n```\n` unmatched $$2$$"
        XCTAssertEqual(MathNoteTokenizer.tokens(in: fenced).filter { $0.kind == .displayedFormula }.map(\.expression), ["2"])
    }

    func testSharedNoteTokensIgnoreVariableLengthAndUnclosedFences() {
        let source = "😀 start\n````text\n```\n$$1+2$$\n````\n$$3+4$$\n~~~text\n$$5+6$$"
        let tokens = MathNoteTokenizer.tokens(in: source)
        XCTAssertEqual(tokens.map(\.original).joined(), source)
        XCTAssertEqual(tokens.filter { $0.kind == .displayedFormula }.map(\.expression), ["3+4"])
        let ranges = MathNoteTokenizer.codeRanges(in: source)
        XCTAssertEqual(ranges.map { (source as NSString).substring(with: $0) },
            ["````text\n```\n$$1+2$$\n````\n", "~~~text\n$$5+6$$"])
    }

    func testCodeSpanLengthsAndFenceClosingRulesPreserveUTF16Ranges() {
        let source = "😀 ``one ` $$1$$ two`` and $$2$$\n  ~~~~info\n~~~\n$$3$$\n  ~~~~\n$$4$$"
        let tokens = MathNoteTokenizer.tokens(in: source)
        XCTAssertEqual(tokens.map(\.original).joined(), source)
        XCTAssertEqual(tokens.filter { $0.kind == .displayedFormula }.map(\.expression), ["2", "4"])
        for token in tokens { XCTAssertEqual((source as NSString).substring(with: token.range), token.original) }
        let escaped = #"\`not code $$5$$"#
        XCTAssertEqual(MathNoteTokenizer.tokens(in: escaped).filter { $0.kind == .displayedFormula }.map(\.expression), ["5"])
    }
}
