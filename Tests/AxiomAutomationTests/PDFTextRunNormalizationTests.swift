import XCTest
@testable import AxiomAutomation

final class PDFTextRunNormalizationTests: XCTestCase {
    func testSeparatedUnderscoreUsesOneGlyphRunWithOriginalAnalyticPositions() throws {
        // A, _, B begin at x = 10, 16.25, 21.5 pt. With this toy font
        // their unadjusted widths are respectively 6, 4.8, 7.2 pt.
        let input = """
        /P << /MCID 4 >> BDC
        q 1 0 0 1 10 20 cm BT 12 0 0 12 0 0 Tm /F 1 Tf (A) Tj ET Q
        q 1 0 0 1 10 20 cm BT 12 0 0 12 6.25 0 Tm /F 1 Tf (_) Tj ET Q
        q 1 0 0 1 10 20 cm BT 12 0 0 12 11.5 0 Tm /F 1 Tf (B) Tj ET Q
        EMC
        """
        let output = try normalize(input)
        let array = try firstShowingArray(output)
        XCTAssertEqual(array.strings, [Data("A".utf8), Data("_".utf8), Data("B".utf8)])
        XCTAssertEqual(array.adjustments.count, 2)
        // PDF TJ numbers are subtractive, in thousandths of the font size.
        XCTAssertEqual(array.adjustments[0], -1000.0 / 48, accuracy: 1e-10)
        XCTAssertEqual(array.adjustments[1], -37.5, accuracy: 1e-10)
        let underscoreX = 10 + 6 - array.adjustments[0] * 12 / 1000
        let bX = underscoreX + 4.8 - array.adjustments[1] * 12 / 1000
        XCTAssertEqual(underscoreX, 16.25, accuracy: 1e-12)
        XCTAssertEqual(bX, 21.5, accuracy: 1e-12)
        XCTAssertEqual(countOperator("TJ", in: output), 1)
        XCTAssertEqual(countOperator("Tj", in: output), 0)
        XCTAssertEqual(try PDFLogicalText.normalizeTextRuns(in: output, sourceIDs: [4], fonts: fonts), output, "Repeating the rewrite must not add glyphs or change spacing")
    }

    func testCharacterAndWordSpacingChangesAreCompensatedWithoutLosingSpaces() throws {
        let input = """
        /P << /MCID 4 >> BDC
        q BT /F 1 Tf 0.1 Tc 0.2 Tw 10 0 0 10 0 0 Tm (A ) Tj ET Q
        q BT /F 1 Tf 10 0 0 10 11.5 0 Tm (_B) Tj ET Q
        EMC
        """
        let array = try firstShowingArray(normalize(input))
        XCTAssertEqual(array.strings.reduce(Data(), +), Data("A _B".utf8))
        XCTAssertEqual(array.adjustments.reduce(0, +), 100, accuracy: 1e-10)
        // The original word-spacing puts '_' at 11.5 pt. Applying the new TJ
        // correction after its glyph puts B at the original 15.5 pt.
        XCTAssertEqual(11.5 + (4 + 1) - array.adjustments.reduce(0, +) / 100, 15.5, accuracy: 1e-10)
    }

    func testNativeUnicodeBoundariesDifferentBaselinesAndClippingRemainUnchanged() throws {
        for input in [
            "/P << /MCID 4 >> BDC BT /F 1 Tf 10 0 0 10 0 0 Tm (A) Tj /Span << /ActualText <FEFF6587> >> BDC (_) Tj EMC (B) Tj ET EMC",
            "/P << /MCID 4 >> BDC BT /F 1 Tf 10 0 0 10 0 0 Tm (A) Tj 10 0 0 10 5 -3 Tm (_) Tj ET EMC",
            "/P << /MCID 4 >> BDC BT /F 1 Tf 4 Tr 10 0 0 10 0 0 Tm (A) Tj (_) Tj ET EMC",
            "/P << /MCID 4 >> BDC BT /F 1 Tf 0 0 0 0 0 0 Tm (A) Tj (_) Tj ET EMC",
            "/P << /MCID 4 >> BDC BT /F 1 Tf 10 0 0 10 0 0 Tm (A) Tj 1 0 0 rg (_) Tj ET EMC"
        ] {
            XCTAssertEqual(try normalize(input), Data(input.utf8), input)
        }
    }

    func testRelativeTextLinePositioningDisablesRewritingForTheEntireObject() throws {
        // A late Td reads Tlm, even if earlier glyphs look safe to coalesce.
        let input = "/P << /MCID 4 >> BDC BT /F 1 Tf 10 0 0 10 0 0 Tm (A) Tj (_) Tj 0 -2 Td (B) Tj ET EMC"
        XCTAssertEqual(try normalize(input), Data(input.utf8))
        // Composite/missing font metrics are kept as their original operators.
        XCTAssertEqual(try PDFLogicalText.normalizeTextRuns(in: Data(input.utf8), sourceIDs: [4], fonts: [:]), Data(input.utf8))
    }

    func testPDFStringDecodingPreservesEscapesOctalAndOddHexDigits() throws {
        let raw = Data(#"(A\137B\(x\)\n\376\377) <41 5f 4> [(\101) -2 <42>]"#.utf8)
        var parser = PDFLogicalText.ContentParser(bytes: Array(raw))
        guard case .string(let literal) = try XCTUnwrap(try parser.next()).kind,
              case .string(let hexadecimal) = try XCTUnwrap(try parser.next()).kind,
              case .array(let parts) = try XCTUnwrap(try parser.next()).kind else { return XCTFail("Expected PDF strings") }
        XCTAssertEqual(literal, Data([65, 95, 66, 40, 120, 41, 10, 254, 255]))
        XCTAssertEqual(hexadecimal, Data([65, 95, 64]))
        XCTAssertEqual(parts.count, 3)
        XCTAssertNil(try parser.next())
    }

    private var fonts: [String: PDFLogicalText.FontMetrics] {
        var widths = [Double](repeating: 0, count: 128)
        widths[32] = 250; widths[65] = 500; widths[95] = 400; widths[66] = 600
        return ["F": .init(firstCharacter: 0, widths: widths)]
    }

    private func normalize(_ source: String) throws -> Data {
        try PDFLogicalText.normalizeTextRuns(in: Data(source.utf8), sourceIDs: [4], fonts: fonts)
    }

    private func firstShowingArray(_ data: Data) throws -> (strings: [Data], adjustments: [Double]) {
        var parser = PDFLogicalText.ContentParser(bytes: Array(data))
        var previous: PDFLogicalText.ContentToken?
        while let token = try parser.next() {
            if case .word("TJ") = token.kind, let previous, case .array(let items) = previous.kind {
                var strings: [Data] = [], adjustments: [Double] = []
                for item in items {
                    if case .string(let text) = item.kind { strings.append(text) }
                    else if case .word(let number) = item.kind { adjustments.append(try XCTUnwrap(Double(number))) }
                    else { XCTFail("Unexpected TJ operand") }
                }
                return (strings, adjustments)
            }
            previous = token
        }
        XCTFail("A merged TJ operation was not emitted")
        return ([], [])
    }

    private func countOperator(_ name: String, in data: Data) -> Int {
        var parser = PDFLogicalText.ContentParser(bytes: Array(data))
        var count = 0
        do {
            while let token = try parser.next() { if case .word(let value) = token.kind, value == name { count += 1 } }
        } catch { XCTFail("Invalid generated PDF tokens: \(error)") }
        return count
    }
}
