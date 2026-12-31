import Foundation
import CoreGraphics
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Darwin

private struct InspectionFailure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

private struct PixelGroup {
    var count = 0
    var sumX = 0.0
    var sumY = 0.0
    var minX = Int.max
    var minY = Int.max
    var maxX = Int.min
    var maxY = Int.min

    mutating func add(x: Int, y: Int) {
        count += 1
        sumX += Double(x); sumY += Double(y)
        minX = min(minX, x); minY = min(minY, y)
        maxX = max(maxX, x); maxY = max(maxY, y)
    }

    var json: [String: Any] {
        guard count > 0 else { return ["count": 0] }
        return ["count": count, "centroidX": sumX / Double(count),
                "centroidY": sumY / Double(count),
                "minX": minX, "minY": minY, "maxX": maxX, "maxY": maxY]
    }
}

@main
private struct NativeFormatInspector {
    static func bitmap(width: Int, height: Int) throws -> CGContext {
        guard width > 0, height > 0, width <= 4096, height <= 4096,
              width <= 16_777_216 / height,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw InspectionFailure("Image dimensions exceed the inspection budget")
        }
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: info) else {
            throw InspectionFailure("Cannot allocate the RGBA inspection context")
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        return context
    }

    static func savePNG(_ image: CGImage, to url: URL) throws {
        guard let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw InspectionFailure("Cannot create a PNG inspection attachment")
        }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else {
            throw InspectionFailure("Cannot finish the PNG inspection attachment")
        }
    }

    static func statistics(_ image: CGImage, output: URL) throws -> [String: Any] {
        let width = image.width, height = image.height
        let context = try bitmap(width: width, height: height)
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        guard let memory = context.data, let normalized = context.makeImage() else {
            throw InspectionFailure("Cannot read actual decoded image pixels")
        }
        try savePNG(normalized, to: output)
        let pixels = memory.assumingMemoryBound(to: UInt8.self)
        let names = ["red", "green", "blue", "yellow", "graph"]
        let references = [[220, 30, 40], [20, 160, 70], [30, 70, 220], [240, 190, 10], [50, 100, 200]]
        var groups = Array(repeating: PixelGroup(), count: names.count)
        var bins = Array(repeating: PixelGroup(), count: 32)
        var nonWhite = 0
        for y in 0..<height {
            for x in 0..<width {
                let offset = y * context.bytesPerRow + x * 4
                let components = [Int(pixels[offset]), Int(pixels[offset + 1]), Int(pixels[offset + 2])]
                if components.min()! < 245 { nonWhite += 1 }
                var selected: Int?, distance = Int.max
                for index in references.indices {
                    let difference = zip(components, references[index]).map { abs($0.0 - $0.1) }.max()!
                    if difference < distance { selected = index; distance = difference }
                }
                if let index = selected, distance <= 24 {
                    groups[index].add(x: x, y: y)
                    if index == 4 { bins[min(31, x * 32 / width)].add(x: x, y: y) }
                }
            }
        }
        return ["width": width, "height": height, "nonWhitePixelCount": nonWhite,
                "pixelEncoding": "opaque sRGB RGBA8; coordinates in the same decoded bitmap convention for source and output",
                "paletteMaximumChannelDistance": 24,
                "colors": Dictionary(uniqueKeysWithValues: names.enumerated().map { ($0.element, groups[$0.offset].json) }),
                "graphColumns": bins.map(\.json), "preview": output.path]
    }

    @MainActor
    static func inspect(_ input: URL, output: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: input)
        guard !data.isEmpty, data.count <= 64_000_000 else {
            throw InspectionFailure("Input is empty or exceeds the inspection byte budget")
        }
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        if input.pathExtension.lowercased() == "pdf" {
            guard let document = PDFDocument(data: data), !document.isLocked,
                  (1...32).contains(document.pageCount) else {
                throw InspectionFailure("PDF is unreadable, locked, empty, or exceeds 32 pages")
            }
            var pages: [[String: Any]] = []
            for index in 0..<document.pageCount {
                guard let page = document.page(at: index), let reference = page.pageRef else {
                    throw InspectionFailure("A real PDF page cannot be read")
                }
                let media = reference.getBoxRect(.mediaBox)
                guard media.width.isFinite, media.height.isFinite, media.width > 0, media.height > 0 else {
                    throw InspectionFailure("PDF page has invalid media bounds")
                }
                let width = 1200
                let scaledHeight = ceil(Double(width) * Double(media.height) / Double(media.width))
                guard scaledHeight.isFinite, (1...4096).contains(scaledHeight) else {
                    throw InspectionFailure("PDF page aspect ratio exceeds the inspection budget")
                }
                let height = Int(scaledHeight)
                let context = try bitmap(width: width, height: height)
                let frame = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
                context.concatenate(reference.getDrawingTransform(.mediaBox, rect: frame, rotate: 0, preserveAspectRatio: true))
                context.drawPDFPage(reference)
                guard let image = context.makeImage() else { throw InspectionFailure("PDF rasterization produced no pixels") }
                pages.append(["index": index, "text": page.string ?? "",
                              "mediaBox": [Double(media.minX), Double(media.minY), Double(media.width), Double(media.height)],
                              "image": try statistics(image, output: output.appendingPathComponent("page-\(index + 1).png"))])
            }
            return ["schemaVersion": 1, "kind": "pdf", "input": input.path, "inputBytes": data.count,
                    "pageCount": document.pageCount, "text": document.string ?? "", "pages": pages]
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) == 1,
              let type = CGImageSourceGetType(source),
              (type as String) == UTType.png.identifier,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw InspectionFailure("Input is not a decodable single-frame PNG")
        }
        return ["schemaVersion": 1, "kind": "png", "input": input.path, "inputBytes": data.count,
                "frameCount": 1, "image": try statistics(image, output: output.appendingPathComponent("decoded.png"))]
    }

    @MainActor
    static func main() {
        do {
            guard CommandLine.arguments.count == 3 else {
                throw InspectionFailure("Usage: NativeFormatInspector INPUT.png|INPUT.pdf OUTPUT_DIRECTORY")
            }
            let input = URL(fileURLWithPath: CommandLine.arguments[1])
            let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
            let result = try inspect(input, output: output)
            let encoded = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            try encoded.write(to: output.appendingPathComponent("Inspection.json"), options: .atomic)
            FileHandle.standardOutput.write(encoded)
            FileHandle.standardOutput.write(Data([10]))
        } catch {
            FileHandle.standardError.write(Data(("Native format inspection failed: \(error)\n").utf8))
            exit(1)
        }
    }
}
