#if os(macOS)
import AppKit
import CoreGraphics
import CryptoKit
import Testing

/// Exercises the actual AppKit decoder used by image blocks. A separately
/// encoded fixed PNG is an input reference, never a replacement SVG output.
@Test @MainActor
func nativeSVGImageDecoderPreservesTheOriginalAssetColorsAndOrientation() throws {
    _ = NSApplication.shared
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let fixture = try JSONSerialization.jsonObject(with:
        Data(contentsOf: root.appendingPathComponent("Docs/ValidationCases/FormatRoundtrip.json"))) as? [String: Any]
    let assets = try #require(fixture?["assets"] as? [String: Any])
    let svg = try #require(assets["svg"] as? String)
    let spec = try #require(assets["png"] as? [String: Any])
    let width = try #require(spec["width"] as? Int)
    let height = try #require(spec["height"] as? Int)
    let colors = try #require(spec["quadrants"] as? [[Int]])
    try #require(width == 8 && height == 6 && colors.count == 4)
    try #require(colors.allSatisfy { $0.count == 3 && $0.allSatisfy { (0...255).contains($0) } })
    let original = Data(svg.utf8)
    let decoded = try #require(NSImage(data: original),
        "The actual AppKit decoder used by the image block did not decode the original SVG")
    #expect(decoded.size.width == CGFloat(width))
    #expect(decoded.size.height == CGFloat(height))

    var pixels: [UInt8] = []
    for y in 0..<height {
        for x in 0..<width {
            let quadrant = (y >= height / 2 ? 2 : 0) + (x >= width / 2 ? 1 : 0)
            pixels.append(contentsOf: colors[quadrant].map(UInt8.init))
            pixels.append(255)
        }
    }
    let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let info = CGBitmapInfo.byteOrder32Big.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue))
    let referenceImage = try #require(CGImage(width: width, height: height,
        bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
        bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false,
        intent: .defaultIntent))
    let referencePNG = try #require(NSBitmapImageRep(cgImage: referenceImage)
        .representation(using: .png, properties: [:]))
    let reference = try #require(NSImage(data: referencePNG))
    var results: [[String: Any]] = []
    for scale: CGFloat in [1, 2] {
        let rendered = try SVGAssetRaster(decoded, size: CGSize(width: 320, height: 240), scale: scale)
        let control = try SVGAssetRaster(reference, size: CGSize(width: 320, height: 240), scale: scale)
        #expect(rendered.width == Int(320 * scale))
        #expect(rendered.height == Int(240 * scale))
        var maximumDifference = 0, observations = 0
        // Interior samples avoid antialiasing at original quadrant boundaries.
        // Compare the same native coordinate convention for SVG and PNG.
        for y in stride(from: 30, through: 210, by: 30) where y != 120 {
            for x in stride(from: 40, through: 280, by: 40) where x != 160 {
                let actual = rendered.rgba(x: Int(CGFloat(x) * scale), y: Int(CGFloat(y) * scale))
                let expected = control.rgba(x: Int(CGFloat(x) * scale), y: Int(CGFloat(y) * scale))
                #expect(actual[3] == 255 && expected[3] == 255)
                let difference = zip(actual, expected).map { abs(Int($0.0) - Int($0.1)) }.max() ?? 255
                maximumDifference = max(maximumDifference, difference)
                #expect(difference <= 3,
                    "Native SVG pixels lost source color, geometry or orientation at \(x),\(y), scale \(scale)")
                observations += 1
            }
        }
        #expect(observations == 36)
        try rendered.record(name: "native-svg-decoded-\(Int(scale))x")
        try control.record(name: "native-svg-reference-input-\(Int(scale))x")
        results.append(["scale": Double(scale), "width": rendered.width, "height": rendered.height,
                        "interiorSamples": observations, "maximumChannelDifference": maximumDifference])
    }
    if let directory = ProcessInfo.processInfo.environment["AXIOM_RENDER_FIXTURE_OUTPUT"] {
        let destination = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let receipt: [String: Any] = [
            "schemaVersion": 1, "source": "Docs/ValidationCases/FormatRoundtrip.json assets.svg",
            "sourceSHA256": SHA256.hash(data: original).map { String(format: "%02x", $0) }.joined(),
            "decoder": "AppKit NSImage(data:), also used by WorkspaceBlockCard",
            "results": results, "physicalMacAcceptance": false, "nativeUIImportExecuted": false,
            "scope": "Actual AppKit SVG decoding and raster comparison against an independently encoded original input PNG"
        ]
        try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
            .write(to: destination.appendingPathComponent("NativeSVGImageResults.json"))
    }
}

@MainActor private struct SVGAssetRaster {
    let image: CGImage
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init(_ source: NSImage, size: CGSize, scale: CGFloat) throws {
        width = Int(size.width * scale); height = Int(size.height * scale)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let context = try #require(CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        source.draw(in: CGRect(origin: .zero, size: size))
        image = try #require(context.makeImage())
        let memory = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        bytes = Array(UnsafeBufferPointer(start: memory, count: width * height * 4))
    }

    func rgba(x: Int, y: Int) -> [UInt8] {
        Array(bytes[(y * width + x) * 4..<(y * width + x) * 4 + 4])
    }

    func record(name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["AXIOM_RENDER_FIXTURE_OUTPUT"] else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoded = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try encoded.write(to: directory.appendingPathComponent(name + ".png"))
    }
}
#endif
