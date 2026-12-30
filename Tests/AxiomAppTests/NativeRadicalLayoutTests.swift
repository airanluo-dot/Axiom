#if os(macOS)
import AppKit
import CoreGraphics
import CoreText
import XCTest
import AxiomMath
import AxiomAutomation
@testable import AxiomApp
@testable import SwiftMath

final class NativeRadicalLayoutTests: XCTestCase {
    @MainActor func testDegreeUsesActualScriptFontInDisplayInlineAndNestedStyles() throws {
        _ = NSApplication.shared
        // The pinned version intentionally chooses script, not scriptscript, for
        // a radical's degree. Inspect the actual Core Text run, not a style flag.
        for (style, size) in [(MTLineStyle.display, CGFloat(30)), (.text, 30),
                              (.script, 21), (.scriptOfScript, 15)] {
            let font = try makeFont(size)
            let display = try makeDisplay("\\sqrt[3]{8}", font: font, style: style)
            let root = try radical(display)
            let degree = try XCTUnwrap(root.degree)
            let line = try XCTUnwrap(degree.subDisplays.first as? MTCTLineDisplay)
            let runs = CTLineGetGlyphRuns(line.line) as NSArray
            XCTAssertEqual(runs.count, 1)
            let run = try XCTUnwrap(runs.firstObject) as! CTRun
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = try XCTUnwrap(attributes[kCTFontAttributeName]) as! CTFont
            XCTAssertEqual(CTFontGetSize(runFont), 21, accuracy: 1e-9)
            XCTAssertEqual(CTFontCopyPostScriptName(runFont) as String, "LatinModernMath-Regular")
        }
    }

    @MainActor func testRaisedDegreeInkFitsMetricsAndProductionImageWithoutExtraPadding() throws {
        let fixtures = [
            ("simple", "root(8,3)"),
            ("wide", "root(8,123)"),
            ("fraction", "root(8,(n+1)/(n-1))"),
            ("high", "root(8,n^(n^n))"),
            ("nested", "root(8,root(27,3))")
        ]
        for size in [CGFloat(30), 48] {
            for inline in [false, true] {
                let style: MTLineStyle = inline ? .text : .display
                for (name, source) in fixtures {
                    let expression = try MathParser().parse(source)
                    let font = try makeFont(size)
                    let display = try makeDisplay(MathMarkup.latex(expression, purpose: .presentation),
                                                  font: font, style: style)
                    let raster = try Overscan(display: display)
                    let label = "\(name)-\(Int(size))-\(inline ? "inline" : "display")"
                    XCTAssertGreaterThan(raster.inkCount, 40, label)
                    // The oversized context is deliberately not clipped to the
                    // reported metrics. A clipped NSImage alone cannot detect
                    // glyphs that were lost before this test inspected it.
                    XCTAssertEqual(raster.inkOutsideVerticalMetrics, 0, label)
                    XCTAssertEqual(raster.inkOutsideProductionFrame, 0, label)
                    let image = try NativeFormulaTypesetter.image(expression, fontSize: size,
                                                                  textColor: .black, inline: inline)
                    XCTAssertEqual(image.size.width, display.width + 4, accuracy: 1e-8, label)
                    XCTAssertEqual(image.size.height, display.ascent + display.descent + 4,
                                   accuracy: 1e-8, label)
                    try raster.record(name: "radical-overscan-" + label)
                }
            }
        }
    }

    @MainActor func testTallDegreeDoesNotMoveRadicalRuleOrAccumulateHeight() throws {
        let font = try makeFont(30)
        let plain = try radical(makeDisplay("\\sqrt{8}", font: font))
        let indexed = try radical(makeDisplay("\\sqrt[\\frac{1}{\\frac{1}{n}}]{8}", font: font))
        XCTAssertGreaterThan(indexed.ascent, plain.ascent)
        let plainColumn = try bodyColumn(plain)
        let indexedColumn = try bodyColumn(indexed)
        XCTAssertTrue(plainColumn.contains(true))
        XCTAssertEqual(plainColumn, indexedColumn,
                       "Adding a tall index must not raise the bar above the unchanged radicand")

        let ascent = indexed.ascent, descent = indexed.descent, width = indexed.width
        let degreePosition = try XCTUnwrap(indexed.degree).position
        for _ in 0..<3 {
            indexed.setDegree(indexed.degree, fontMetrics: font.mathTable)
            XCTAssertEqual(indexed.ascent, ascent, accuracy: 1e-10)
            XCTAssertEqual(indexed.descent, descent, accuracy: 1e-10)
            XCTAssertEqual(indexed.width, width, accuracy: 1e-10)
            XCTAssertEqual(indexed.degree?.position, degreePosition)
        }
        indexed.position = CGPoint(x: 31.5, y: -12.25)
        XCTAssertEqual(indexed.degree?.position,
                       CGPoint(x: degreePosition.x + 31.5, y: degreePosition.y - 12.25))
        XCTAssertEqual(indexed.ascent, ascent, accuracy: 1e-10)
        XCTAssertEqual(indexed.descent, descent, accuracy: 1e-10)
    }

    @MainActor func testPackagedResourceLookupFindsRealFontsWithoutRootOrHelperSymlinks() throws {
        let manager = FileManager.default
        let temporary = manager.temporaryDirectory.appendingPathComponent("AxiomFontBundle-" + UUID().uuidString)
        defer { try? manager.removeItem(at: temporary) }
        let contents = temporary.appendingPathComponent("Axiom.app/Contents", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        try manager.createDirectory(at: resources, withIntermediateDirectories: true)
        let destination = resources.appendingPathComponent("SwiftMath_SwiftMath.bundle", isDirectory: true)
        try manager.copyItem(at: MTResourceBundle.bundle.bundleURL, to: destination)

        let inputs: [(URL?, URL?)] = [
            (resources, contents.appendingPathComponent("MacOS/Axiom")),
            (nil, contents.appendingPathComponent("MacOS/Axiom")),
            (nil, contents.appendingPathComponent("Helpers/axiom")),
            (nil, contents.appendingPathComponent("Helpers/axiom-mcp"))
        ]
        for (resourceURL, executableURL) in inputs {
            let bundle = try XCTUnwrap(MTResourceBundle.packagedBundle(resourceURL: resourceURL,
                                                                     executableURL: executableURL))
            XCTAssertEqual(bundle.bundleURL.standardizedFileURL, destination.standardizedFileURL)
            let fontBundle = try XCTUnwrap(bundle.url(forResource: "mathFonts", withExtension: "bundle"))
            let fontURL = try XCTUnwrap(Bundle(url: fontBundle)?.url(forResource: "latinmodern-math", withExtension: "otf"))
            let provider = try XCTUnwrap(CGDataProvider(url: fontURL as CFURL))
            let font = try XCTUnwrap(CGFont(provider))
            XCTAssertEqual(font.postScriptName as String?, "LatinModernMath-Regular")
        }
        XCTAssertFalse(manager.fileExists(atPath: temporary.appendingPathComponent("Axiom.app/SwiftMath_SwiftMath.bundle").path))
        XCTAssertFalse(manager.fileExists(atPath: contents.appendingPathComponent("Helpers/SwiftMath_SwiftMath.bundle").path))
        XCTAssertTrue(MTResourceBundle.isPackagedApplication(bundleURL: contents.deletingLastPathComponent(), executableURL: nil))
        for name in ["MacOS/Axiom", "Helpers/axiom", "Helpers/axiom-mcp"] {
            XCTAssertTrue(MTResourceBundle.isPackagedApplication(bundleURL: nil,
                                                                 executableURL: contents.appendingPathComponent(name)))
        }
        // A SwiftPM XCTest binary has a Contents/MacOS path too. It must retain
        // the development fallback rather than being mistaken for an app.
        let testHost = temporary.appendingPathComponent("AxiomPackageTests.xctest/Contents/MacOS/AxiomPackageTests")
        XCTAssertFalse(MTResourceBundle.isPackagedApplication(bundleURL: testHost.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent(), executableURL: testHost))
        XCTAssertFalse(MTResourceBundle.isPackagedApplication(bundleURL: nil,
            executableURL: temporary.appendingPathComponent(".build/debug/axiom")))
    }

    @MainActor private func makeFont(_ size: CGFloat) throws -> MTFont {
        MTLayoutConventions.current = .tex
        return try XCTUnwrap(MTFontManager.manager.latinModernFont(withSize: size)?.copy(withSize: size))
    }

    @MainActor private func makeDisplay(_ latex: String, font: MTFont,
                                       style: MTLineStyle = .display) throws -> MTMathListDisplay {
        var error: NSError?
        let list = try XCTUnwrap(MTMathListBuilder.build(fromString: latex, error: &error))
        if let error { throw error }
        let display = try XCTUnwrap(MTTypesetter.createLineForMathList(list, font: font, style: style))
        display.textColor = .black
        return display
    }

    @MainActor private func radical(_ display: MTMathListDisplay) throws -> MTRadicalDisplay {
        try XCTUnwrap(display.subDisplays.first as? MTRadicalDisplay)
    }

    @MainActor private func bodyColumn(_ radical: MTRadicalDisplay) throws -> [Bool] {
        let radicand = try XCTUnwrap(radical.radicand)
        let context = try makeContext(width: 768, height: 768)
        context.scaleBy(x: 3, y: 3)
        context.translateBy(x: 128 - radicand.position.x - radicand.width / 2, y: 128)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        radical.draw(context)
        NSGraphicsContext.restoreGraphicsState()
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return (0..<768).map { bytes[($0 * 768 + 384) * 4 + 3] > 128 }
    }
}

@MainActor private func makeContext(width: Int, height: Int) throws -> CGContext {
    try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                           bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
}

@MainActor private struct Overscan {
    let image: CGImage
    let inkCount: Int
    let inkOutsideVerticalMetrics: Int
    let inkOutsideProductionFrame: Int

    init(display: MTMathListDisplay) throws {
        // This is a test-only observation canvas, never production padding.
        let scale: CGFloat = 3, margin: CGFloat = 96
        let marginPixels = Int(margin * scale)
        let width = Int(ceil(display.width * scale)) + 2 * marginPixels
        let height = Int(ceil((display.ascent + display.descent) * scale)) + 2 * marginPixels
        let context = try makeContext(width: width, height: height)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: margin, y: margin + display.descent)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        display.draw(context)
        NSGraphicsContext.restoreGraphicsState()
        image = try XCTUnwrap(context.makeImage())
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        var count = 0, outsideMetrics = 0, outsideFrame = 0
        for y in 0..<height {
            for x in 0..<width where bytes[(y * width + x) * 4 + 3] > 32 {
                count += 1
                // One device pixel allows edge antialiasing, not missing glyph
                // height. The product's existing inset remains exactly 2 pt.
                if y < marginPixels - 1 || y >= height - marginPixels + 1 { outsideMetrics += 1 }
                if x < marginPixels - 6 || x >= width - marginPixels + 6 ||
                   y < marginPixels - 6 || y >= height - marginPixels + 6 { outsideFrame += 1 }
            }
        }
        inkCount = count
        inkOutsideVerticalMetrics = outsideMetrics
        inkOutsideProductionFrame = outsideFrame
    }

    func record(name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["AXIOM_RENDER_FIXTURE_OUTPUT"] else { return }
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: folder.appendingPathComponent(name + ".png"))
    }
}
#endif
