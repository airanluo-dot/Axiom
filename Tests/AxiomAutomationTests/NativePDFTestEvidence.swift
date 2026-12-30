#if os(macOS)
import Foundation
import PDFKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Retains actual macOS output for investigating native rendering failures.
/// This records evidence only; it never changes a mathematical assertion.
enum NativePDFTestEvidence {
    static func record(_ data: Data, name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["AXIOM_RENDER_FIXTURE_OUTPUT"] else { return }
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fileName = name.map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
        try data.write(to: folder.appendingPathComponent(fileName + ".pdf"), options: .atomic)
        guard let document = PDFDocument(data: data) else { return }
        var pages: [[String: Any]] = []
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let characters = (0..<page.numberOfCharacters).map { position -> [String: Any] in
                let bounds = page.characterBounds(at: position)
                func number(_ value: CGFloat) -> Any { value.isFinite ? NSNumber(value: Double(value)) : NSNull() }
                return ["index": position, "x": number(bounds.minX), "y": number(bounds.minY), "width": number(bounds.width), "height": number(bounds.height)]
            }
            pages.append(["index": index, "text": page.string ?? "", "characters": characters])
            if index == 0, let pdf = page.pageRef {
                let media = pdf.getBoxRect(.mediaBox), width = 1200
                let height = Int(ceil(Double(width) * media.height / media.width))
                if let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    let frame = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
                    context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(frame)
                    context.concatenate(pdf.getDrawingTransform(.mediaBox, rect: frame, rotate: 0, preserveAspectRatio: true))
                    context.drawPDFPage(pdf)
                    if let image = context.makeImage(), let destination = CGImageDestinationCreateWithURL(folder.appendingPathComponent(fileName + ".png") as CFURL, UTType.png.identifier as CFString, 1, nil) {
                        CGImageDestinationAddImage(destination, image, nil)
                        _ = CGImageDestinationFinalize(destination)
                    }
                }
            }
        }
        let report = try JSONSerialization.data(withJSONObject: ["pages": pages], options: [.prettyPrinted, .sortedKeys])
        try report.write(to: folder.appendingPathComponent(fileName + ".json"), options: .atomic)
    }
}
#endif
