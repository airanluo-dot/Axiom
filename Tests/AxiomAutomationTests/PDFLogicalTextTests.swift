import XCTest
@testable import AxiomAutomation
#if os(macOS)
import CoreGraphics
import CoreText
import PDFKit
#endif

final class PDFLogicalTextTests: XCTestCase {
    func testActualTextIsInsertedOnlyForRealMarkedContentOperators() throws {
        let stream = """
        % /P << /MCID 7 >> BDC (comment decoy) EMC
        BT (/P << /MCID 7 >> BDC \\(string decoy\\)) Tj ET
        [(/P << /MCID 7 >> BDC) 12 <2f4d4349442037>] TJ
        /P << /MC#49D 7 /Other << /MCID 500 >> >> BDC
        BT (a) Tj (_) Tj (b) Tj ET
        /Span << /ActualText <FEFF6587> >> BDC (glyph) Tj EMC
        EMC
        /Span << /ActualText <FEFF4E2D> >> BDC (outside) Tj EMC
        """
        let original = Data(stream.utf8)
        let result = try PDFLogicalText.inlineActualText(in: original, replacements: [7: Data("a_b".utf8)])
        let output = String(decoding: result.data, as: UTF8.self)
        XCTAssertEqual(result.markedContentIDs, [7])
        XCTAssertTrue(output.contains("/Span << /MC#49D 7 /Other << /MCID 500 >>  /ActualText <615F62> >> BDC"))
        XCTAssertTrue(output.contains("% /P << /MCID 7 >> BDC (comment decoy) EMC"))
        XCTAssertTrue(output.contains("(/P << /MCID 7 >> BDC \\(string decoy\\))"))
        XCTAssertTrue(output.contains("[(/P << /MCID 7 >> BDC) 12 <2f4d4349442037>] TJ"))
        XCTAssertTrue(output.contains("/Span <<  >> BDC (glyph) Tj EMC"), "The outer exact source replaces nested ActualText without removing its glyph")
        XCTAssertFalse(output.contains("/ActualText <FEFF6587>"))
        XCTAssertTrue(output.contains("/Span << /ActualText <FEFF4E2D> >> BDC (outside) Tj EMC"))
        XCTAssertTrue(output.contains("BT (a) Tj (_) Tj (b) Tj ET"), "Real glyph operators must remain unchanged")
    }

    func testExistingInlineTextIsReplacedWithoutDuplicatesAndUnicodeBytesStayExact() throws {
        let source = Data("/P << /MCID 3 /ActualText (old\\(text\\)) >> BDC (visible) Tj EMC".utf8)
        let text = Data([0xfe, 0xff, 0x03, 0x93, 0x00, 0x5f, 0x00, 0x32])
        let result = try PDFLogicalText.inlineActualText(in: source, replacements: [3: text])
        let output = String(decoding: result.data, as: UTF8.self)
        XCTAssertEqual(output, "/Span << /MCID 3 /ActualText <FEFF0393005F0032> >> BDC (visible) Tj EMC")
        XCTAssertEqual(output.components(separatedBy: "/ActualText").count - 1, 1)
    }

    func testAmbiguousOrBinaryGeneratedContentFailsWithoutChangingDrawingData() throws {
        let duplicate = Data("/P << /MCID 1 >> BDC (a) Tj EMC /P << /MCID 1 >> BDC (b) Tj EMC".utf8)
        XCTAssertThrowsError(try PDFLogicalText.inlineActualText(in: duplicate, replacements: [1: Data("source".utf8)]))
        let binary = Data("BI /W 1 /H 1 /BPC 8 /CS /RGB ID xyz EI".utf8)
        XCTAssertThrowsError(try PDFLogicalText.inlineActualText(in: binary, replacements: [1: Data("source".utf8)]))
        // No source-text annotations means there is no need to parse/modify it.
        XCTAssertEqual(try PDFLogicalText.inlineActualText(in: binary, replacements: [:]).data, binary)
        XCTAssertThrowsError(try PDFLogicalText.inlineActualText(in: Data("(unterminated".utf8), replacements: [1: Data()]))
    }

    func testPDFNumberSerializationPreservesBinary64WithoutExponentSyntax() throws {
        for value in [1.25e-12, -8.75e30, Double.leastNonzeroMagnitude, Double.greatestFiniteMagnitude, -0.0] {
            let source = try PDFLogicalText.number(value)
            XCTAssertFalse(source.lowercased().contains("e"))
            XCTAssertEqual(Double(source), value)
        }
        XCTAssertThrowsError(try PDFLogicalText.number(.nan))
        XCTAssertThrowsError(try PDFLogicalText.number(.infinity))
    }

    #if os(macOS)
    func testNativeRewritePreservesEveryPixelImageAndPageWhileMakingUnicodeSearchable() throws {
        let original = try originalPDF()
        let rewritten = try PDFLogicalText.preserveGeneratedPDF(original)
        try NativePDFTestEvidence.record(rewritten, name: #function)
        let originalProvider = try XCTUnwrap(CGDataProvider(data: original as CFData))
        let rewrittenProvider = try XCTUnwrap(CGDataProvider(data: rewritten as CFData))
        let first = try XCTUnwrap(CGPDFDocument(originalProvider))
        let second = try XCTUnwrap(CGPDFDocument(rewrittenProvider))
        XCTAssertEqual(first.numberOfPages, 2)
        XCTAssertEqual(second.numberOfPages, first.numberOfPages)
        for index in 1...first.numberOfPages {
            XCTAssertEqual(try pixels(first, page: index), try pixels(second, page: index), "Logical text annotations must not change a rendered pixel on page \(index)")
        }
        let searchable = try XCTUnwrap(PDFDocument(data: rewritten))
        for text in ["alpha_beta Γ_2 中文_公式 A_B_C", "SECOND_PAGE_Ω"] {
            XCTAssertTrue(searchable.string?.contains(text) ?? false)
            XCTAssertEqual(searchable.findString(text, withOptions: []).count, 1)
        }
        // Object references can be traversed and written again without cycles,
        // duplicate tags, lost fonts, or a growing hidden copy of the text.
        let twice = try PDFLogicalText.preserveGeneratedPDF(rewritten)
        let repeated = try XCTUnwrap(PDFDocument(data: twice))
        XCTAssertEqual(repeated.string, searchable.string)
        XCTAssertEqual(repeated.pageCount, 2)
    }

    private func originalPDF() throws -> Data {
        let output = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: output as CFMutableData))
        var mediaBox = CGRect(x: 0, y: 0, width: 320, height: 240)
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &mediaBox, nil))
        let pixelBytes: [UInt8] = [255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 200, 100, 30, 128]
        let imageProvider = try XCTUnwrap(CGDataProvider(data: Data(pixelBytes) as CFData))
        let image = try XCTUnwrap(CGImage(width: 2, height: 2, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 8,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: .init(rawValue: CGImageAlphaInfo.last.rawValue),
                                         provider: imageProvider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
        for (index, text) in ["alpha_beta Γ_2 中文_公式 A_B_C", "SECOND_PAGE_Ω"].enumerated() {
            context.beginPDFPage(nil)
            context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(mediaBox)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            let attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            MathTypesetting.drawTextLine(line, actualText: text, in: context, at: CGPoint(x: 12, y: 205), pdfTaggedText: true)
            context.draw(image, in: CGRect(x: CGFloat(24 + index * 10), y: 30, width: 90, height: 80))
            context.setStrokeColor(CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1))
            context.setLineWidth(2.75)
            context.strokeEllipse(in: CGRect(x: 170, y: 40, width: 100, height: 80))
            context.endPDFPage()
        }
        context.closePDF()
        return output as Data
    }

    private func pixels(_ document: CGPDFDocument, page: Int) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 320, height: 240, bitsPerComponent: 8, bytesPerRow: 320 * 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let page = try XCTUnwrap(document.page(at: page))
        context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
        context.drawPDFPage(page)
        return Data(bytes: try XCTUnwrap(context.data), count: 320 * 240 * 4)
    }
    #endif
}
