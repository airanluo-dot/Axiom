#if os(macOS)
import AppKit
import CoreGraphics
import SwiftUI
import Testing
import AxiomMath
@testable import AxiomApp

@Test @MainActor func nativeFormulaTypesetterLoadsBundledFontAndDrawsStructuredFormulas() throws {
    _ = NSApplication.shared
    let fixtures = [
        "fraction": "1/2",
        "indexed-root": "root(8,3)",
        "scripts": "x_n^2",
        "matrix": "matrix([[1,2],[3,4]])",
        "cases": "{x<0:-x,x>=0:x}",
        "unicode": "高度_初始+2"
    ]
    for (name, source) in fixtures {
        let expression = try MathParser().parse(source)
        let image = try NativeFormulaTypesetter.image(expression, fontSize: 30, textColor: .black)
        let bitmap = try FormulaRaster(image, scale: 2)
        #expect(bitmap.inkPixels > 40, "SwiftMath produced no visible glyphs for \(name)")
        #expect(bitmap.width > 12 && bitmap.height > 20)
        #expect(image.accessibilityDescription?.contains(expression.description) == true)
        try bitmap.record(name: "swiftmath-\(name)")
    }
}

@Test @MainActor func nativeFormulaFractionHasSeparatedNumeratorBarAndDenominator() throws {
    let image = try NativeFormulaTypesetter.image(MathParser().parse("1/2"), fontSize: 36, textColor: .black)
    let bitmap = try FormulaRaster(image, scale: 2)
    let occupied = bitmap.rowInkCounts.map { $0 > 0 }
    let bands = occupied.enumerated().filter { index, value in value && (index == 0 || !occupied[index - 1]) }.count
    #expect(bands >= 3, "A fraction must contain separated numerator, rule and denominator ink")
    let plain = try NativeFormulaTypesetter.image(MathParser().parse("12"), fontSize: 36, textColor: .black)
    #expect(image.size.height > plain.size.height * 1.4)
}

@Test @MainActor func nativeFormulaRenderingSurvivesSwiftUIImageRendererForNotes() throws {
    let expression = try MathParser().parse("sqrt(1/2)+x_n^2")
    let renderer = ImageRenderer(content: MathFormulaDisplay(expression: expression, size: 24)
        .environment(\.colorScheme, .light))
    renderer.scale = 2
    let image = try #require(renderer.nsImage)
    let bitmap = try FormulaRaster(image, scale: 2)
    #expect(bitmap.inkPixels > 100, "An embedded NSView would be omitted from a note image")
    try bitmap.record(name: "swiftmath-note-attachment")
}

@Test @MainActor func nativeFormulaColorsAndInlineStyleArePreserved() throws {
    let expression = try MathParser().parse("1/2")
    let darkImage = try NativeFormulaTypesetter.image(expression, fontSize: 30, textColor: .white)
    let lightImage = try NativeFormulaTypesetter.image(expression, fontSize: 30, textColor: .black)
    let dark = try FormulaRaster(darkImage, scale: 2)
    let light = try FormulaRaster(lightImage, scale: 2)
    #expect(dark.inkPixels > 40 && light.inkPixels > 40)
    #expect(dark.meanInkBrightness > 0.9)
    #expect(light.meanInkBrightness < 0.1)
    let inline = try NativeFormulaTypesetter.image(expression, fontSize: 30, textColor: .black, inline: true)
    #expect(inline.size.height < lightImage.size.height)
}

@MainActor private struct FormulaRaster {
    let image: CGImage
    let width: Int
    let height: Int
    let inkPixels: Int
    let meanInkBrightness: Double
    let rowInkCounts: [Int]

    init(_ source: NSImage, scale: CGFloat) throws {
        width = Int(ceil(source.size.width * scale))
        height = Int(ceil(source.size.height * scale))
        let context = try #require(CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        source.draw(in: CGRect(origin: .zero, size: source.size))
        NSGraphicsContext.restoreGraphicsState()
        image = try #require(context.makeImage())
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        var pixels = 0, brightness = 0.0, rows = [Int](repeating: 0, count: height)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                if bytes[offset + 3] > 220 {
                    pixels += 1; rows[y] += 1
                    brightness += Double(bytes[offset]) / Double(bytes[offset + 3])
                }
            }
        }
        inkPixels = pixels
        meanInkBrightness = pixels > 0 ? brightness / Double(pixels) : 0
        rowInkCounts = rows
    }

    func record(name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["AXIOM_RENDER_FIXTURE_OUTPUT"] else { return }
        let url = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let representation = NSBitmapImageRep(cgImage: image)
        let data = try #require(representation.representation(using: .png, properties: [:]))
        try data.write(to: url.appendingPathComponent(name + ".png"))
    }
}
#endif
