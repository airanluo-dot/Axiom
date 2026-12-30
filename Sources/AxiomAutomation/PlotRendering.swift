import Foundation
import AxiomDocument
import AxiomPlot
#if os(macOS)
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
#endif

public enum PlotRendering {
    public static func svg(expression: String, document: WorkspaceDocument, bounds: PlotBounds2D, width: Int = 1200, height: Int = 900) throws -> String {
        try bounds.validate()
        guard width >= 100, height >= 100 else { throw AutomationError.invalidArgument("Export dimensions must be at least 100 pixels") }
        let w = Double(width), h = Double(height)
        func point(_ p: Point2D) -> String { "\((p.x - bounds.xMin) / (bounds.xMax - bounds.xMin) * w),\((bounds.yMax - p.y) / (bounds.yMax - bounds.yMin) * h)" }
        let relation = WorkspacePlotter.relation(expression)
        let inequality = relation.map { ["<", "<=", ">", ">="].contains($0.op) } ?? false
        var content = "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>"
        if bounds.xMin <= 0 && bounds.xMax >= 0 { content += "<line x1=\"\(-bounds.xMin / (bounds.xMax - bounds.xMin) * w)\" y1=\"0\" x2=\"\(-bounds.xMin / (bounds.xMax - bounds.xMin) * w)\" y2=\"\(h)\" stroke=\"#8e8e93\"/>" }
        if bounds.yMin <= 0 && bounds.yMax >= 0 { content += "<line x1=\"0\" y1=\"\(bounds.yMax / (bounds.yMax - bounds.yMin) * h)\" x2=\"\(w)\" y2=\"\(bounds.yMax / (bounds.yMax - bounds.yMin) * h)\" stroke=\"#8e8e93\"/>" }
        let curve: Curve2D
        if inequality {
            let region = try WorkspacePlotter.region2D(source: expression, document: document, bounds: bounds)
            curve = region.boundary
            content += region.polygons.map { "<polygon points=\"" + $0.map(point).joined(separator: " ") + "\" fill=\"#0a84ff\" fill-opacity=\"0.18\"/>" }.joined()
        } else { curve = try WorkspacePlotter.curve2D(source: expression, document: document, bounds: bounds, samples: 1024) }
        let dash = relation?.op == "<" || relation?.op == ">" ? " stroke-dasharray=\"7 5\"" : ""
        content += curve.segments.map { "<polyline points=\"" + $0.map(point).joined(separator: " ") + "\" fill=\"none\" stroke=\"#0a84ff\" stroke-width=\"2\"\(dash)/>" }.joined()
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(width)\" height=\"\(height)\" viewBox=\"0 0 \(width) \(height)\" role=\"img\"><title>\(MathMarkup.escapeXML(expression))</title><desc>Axiom rendered graph; editable source remains in the .axiom document.</desc><defs><clipPath id=\"viewport\"><rect width=\"\(width)\" height=\"\(height)\"/></clipPath></defs><g clip-path=\"url(#viewport)\">\(content)</g></svg>"
    }

    public static func rasterOrPDF(format: String, document: WorkspaceDocument, expression: String?, bounds: PlotBounds2D) throws -> Data {
        #if os(macOS)
        let width = 1200, height = 900
        let output = NSMutableData()
        let context: CGContext
        if format == "pdf" {
            var mediaBox = CGRect(x: 0, y: 0, width: width, height: height)
            guard let consumer = CGDataConsumer(data: output), let c = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { throw AutomationError.invalidArgument("Cannot create PDF context") }
            context = c; context.beginPDFPage(nil)
        } else {
            guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw AutomationError.invalidArgument("Cannot create image context") }
            context = c
        }
        let page = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(page)
        drawText(document.title, in: context, at: CGPoint(x: 48, y: 844), size: 26)
        if let source = expression ?? document.blocks.first(where: { $0.kind == .plot2D })?.source {
            drawText(source, in: context, at: CGPoint(x: 48, y: 802), size: 18)
            try drawGraph(source, document: document, bounds: bounds, context: context, frame: CGRect(x: 60, y: 70, width: 1080, height: 690))
        } else {
            var y = 800.0
            for block in document.blocks {
                let lines: [String]
                if let table = block.table { lines = [table.columns.joined(separator: "   │   ")] + table.rows.map { $0.joined(separator: "   │   ") } }
                else { lines = (block.title.isEmpty ? "" : block.title + "\n").appending(block.source).components(separatedBy: .newlines) }
                for line in lines {
                    if y < 60 {
                        if format == "pdf" { context.endPDFPage(); context.beginPDFPage(nil); context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(page); y = 830 }
                        else { throw AutomationError.invalidArgument("Document is too long for one PNG. Export PDF or a selected graph.") }
                    }
                    drawText(line, in: context, at: CGPoint(x: 48, y: y), size: 18); y -= 28
                }
                if let asset = block.asset, let source = CGImageSourceCreateWithData(asset.data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                    let renderedHeight = min(260, Double(image.height) * 1000 / Double(image.width))
                    if y - renderedHeight < 60 && format == "pdf" { context.endPDFPage(); context.beginPDFPage(nil); y = 830 }
                    if y - renderedHeight < 60 { throw AutomationError.invalidArgument("Image does not fit this PNG page") }
                    context.draw(image, in: CGRect(x: 48, y: y - renderedHeight, width: renderedHeight * Double(image.width) / Double(image.height), height: renderedHeight)); y -= renderedHeight + 20
                }
                y -= 16
            }
        }
        if format == "pdf" { context.endPDFPage(); context.closePDF(); return output as Data }
        guard let image = context.makeImage(), let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { throw AutomationError.invalidArgument("Cannot encode PNG") }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw AutomationError.invalidArgument("PNG encoding failed") }
        return output as Data
        #else
        throw AutomationError.notSupported("PNG/PDF rendering uses the native macOS Core Graphics runtime. SVG and editable exports are available in the portable core.")
        #endif
    }

    #if os(macOS)
    private static func drawText(_ text: String, in context: CGContext, at point: CGPoint, size: CGFloat) {
        let font = CTFontCreateUIFontForLanguage(.system, size, "zh-Hans" as CFString)!
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: 0.12, alpha: 1)] as CFDictionary
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes))
        context.textPosition = point; CTLineDraw(line, context)
    }
    private static func drawGraph(_ expression: String, document: WorkspaceDocument, bounds: PlotBounds2D, context: CGContext, frame: CGRect) throws {
        func map(_ p: Point2D) -> CGPoint { CGPoint(x: frame.minX + (p.x - bounds.xMin) / (bounds.xMax - bounds.xMin) * frame.width, y: frame.minY + (p.y - bounds.yMin) / (bounds.yMax - bounds.yMin) * frame.height) }
        context.saveGState(); defer { context.restoreGState() }; context.clip(to: frame)
        context.setStrokeColor(CGColor(gray: 0.7, alpha: 1)); context.setLineWidth(1)
        context.move(to: map(Point2D(x: bounds.xMin, y: 0))); context.addLine(to: map(Point2D(x: bounds.xMax, y: 0)))
        context.move(to: map(Point2D(x: 0, y: bounds.yMin))); context.addLine(to: map(Point2D(x: 0, y: bounds.yMax))); context.strokePath()
        let relation = WorkspacePlotter.relation(expression)
        let curve: Curve2D
        if let r = relation, ["<", "<=", ">", ">="].contains(r.op) {
            let region = try WorkspacePlotter.region2D(source: expression, document: document, bounds: bounds); curve = region.boundary
            context.setFillColor(CGColor(red: 0.04, green: 0.52, blue: 1, alpha: 0.18))
            for polygon in region.polygons { context.addLines(between: polygon.map(map)); context.closePath(); context.fillPath() }
            if r.op == "<" || r.op == ">" { context.setLineDash(phase: 0, lengths: [7, 5]) }
        } else { curve = try WorkspacePlotter.curve2D(source: expression, document: document, bounds: bounds, samples: 1024) }
        context.setStrokeColor(CGColor(red: 0.04, green: 0.52, blue: 1, alpha: 1)); context.setLineWidth(2)
        for segment in curve.segments { context.addLines(between: segment.map(map)); context.strokePath() }
    }
    #endif
}
