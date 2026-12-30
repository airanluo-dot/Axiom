import Foundation
import AxiomDocument
import AxiomNumerics
#if os(macOS)
import CoreGraphics
import CoreText
#endif

public extension PlotRendering {
    /// One saved statistical chart, evaluated by the same table adapter as the
    /// native UI and Agent API. SVG is a rendering; the table remains editable in
    /// the source document and its general-purpose data exports.
    static func svg(table: TableData, title: String = "", width: Int = 1200, height: Int = 900, style: BlockStyle = .init()) throws -> String {
        guard (100...16_384).contains(width), (100...16_384).contains(height) else { throw AutomationError.invalidArgument("Export dimensions must be 100...16384 pixels") }
        let result = try TableChartEvaluator.evaluate(table)
        let scene = try StatisticalChartScene(result: result, title: title, width: Double(width), height: Double(height))
        let color = try RenderColor(style)
        return try scene.svg(color: color, lineWidth: style.lineWidth)
    }
}

/// Layout-only primitives. Numerical values originate in TableChartEvaluator;
/// Core Graphics and SVG consume the identical scene, including axes and labels.
struct StatisticalChartScene {
    struct Point { let x: Double; let y: Double }
    struct Rectangle { let x: Double; let y: Double; let width: Double; let height: Double }
    enum Anchor: String { case start, middle, end }
    enum Mark {
        case rectangle(Rectangle, description: String)
        case line([Point], data: Bool)
        case dot(Point, radius: Double, description: String)
        case text(String, Point, size: Double, anchor: Anchor)
    }
    let width: Double
    let height: Double
    let title: String
    let description: String
    let marks: [Mark]

    init(result: TableChartResult, title: String, width: Double, height: Double) throws {
        guard width.isFinite, height.isFinite, width >= 100, height >= 100 else { throw AutomationError.invalidArgument("A statistical chart needs a finite area of at least 100 by 100 points") }
        self.width = width; self.height = height
        let kind = result.configuration.kind
        let kindTitle: String
        let yLabel: String
        switch kind {
        case .histogram:
            kindTitle = "Histogram"
            switch result.configuration.scale { case "relative": yLabel = "Relative frequency"; case "density": yLabel = "Density"; default: yLabel = "Count" }
        case .dotplot: kindTitle = "Dot plot"; yLabel = "Stack"
        case .boxplot: kindTitle = "Box plot"; yLabel = "Offset"
        }
        let chartTitle = title.isEmpty ? kindTitle + " — " + result.columnName : title
        self.title = chartTitle
        let subtitle: String
        let xRange: AxisRange, yRange: AxisRange
        switch kind {
        case .histogram:
            guard let plot = result.histogram, let first = plot.bins.first, let last = plot.bins.last,
                  let maximum = plot.bins.map(\.height).max(), maximum > 0 else { throw AutomationError.invalidArgument("Histogram result has no finite bars") }
            xRange = try AxisRange(first.lower, last.upper)
            yRange = try AxisRange(0, maximum)
            subtitle = "\(yLabel); bin width \(Self.number(plot.binWidth)); \(plot.alignment.rawValue) alignment; n=\(plot.sampleCount)"
            description = plot.boundaryRule
        case .dotplot:
            guard let plot = result.dotplot, let minimum = plot.points.map(\.x).min(), let maximum = plot.points.map(\.x).max(),
                  let stack = plot.points.map(\.stack).max() else { throw AutomationError.invalidArgument("Dot plot result has no observations") }
            xRange = try AxisRange(minimum, maximum, padding: plot.binWidth / 2)
            yRange = try AxisRange(0, Double(stack) + 1)
            subtitle = "\(plot.position.rawValue) positions; bin width \(Self.number(plot.binWidth)); \(plot.alignment.rawValue) alignment; n=\(plot.sampleCount)"
            description = plot.boundaryRule + "; " + plot.stackOrder
        case .boxplot:
            guard let plot = result.boxplot else { throw AutomationError.invalidArgument("Box plot result is missing") }
            xRange = try AxisRange(plot.minimum, plot.maximum)
            let lower = plot.verticalOffset - plot.boxHeight / 2, upper = plot.verticalOffset + plot.boxHeight / 2
            guard lower < upper else { throw AutomationError.notSupported("Box height cannot be resolved at this vertical offset in binary64") }
            yRange = try AxisRange(lower, upper, padding: plot.boxHeight / 2)
            subtitle = "Moore–McCabe quartiles; \(plot.excludeOutliers ? "outliers shown separately" : "whiskers include all data"); n=\(plot.sampleCount)"
            description = plot.quartileMethod + "; outliers are strictly beyond 1.5 interquartile ranges from the quartiles"
        }
        let left = min(82.0, width * 0.2), right = min(30.0, width * 0.06)
        let top = min(76.0, height * 0.22), bottom = min(66.0, height * 0.24)
        let plotWidth = width - left - right, plotHeight = height - top - bottom
        let font = min(15.0, max(8.0, width * 0.018))
        func point(_ x: Double, _ y: Double) throws -> Point {
            Point(x: left + plotWidth * (try xRange.fraction(x)), y: top + plotHeight * (1 - (try yRange.fraction(y))))
        }
        var marks: [Mark] = []
        marks.append(.text(chartTitle, Point(x: left, y: min(24, top * 0.4)), size: font * 1.25, anchor: .start))
        marks.append(.text(subtitle, Point(x: left, y: min(48, top * 0.72)), size: font * 0.85, anchor: .start))
        marks.append(.line([Point(x: left, y: top), Point(x: left, y: height - bottom), Point(x: width - right, y: height - bottom)], data: false))
        for step in 0...4 {
            let fraction = Double(step) / 4
            let x = left + plotWidth * fraction
            let y = height - bottom - plotHeight * fraction
            marks.append(.line([Point(x: x, y: height - bottom), Point(x: x, y: height - bottom + 5)], data: false))
            marks.append(.text(Self.number(xRange.value(at: fraction)), Point(x: x, y: height - bottom + font + 8), size: font * 0.85, anchor: .middle))
            marks.append(.line([Point(x: left - 5, y: y), Point(x: left, y: y)], data: false))
            marks.append(.text(Self.number(yRange.value(at: fraction)), Point(x: left - 9, y: y + font * 0.3), size: font * 0.85, anchor: .end))
        }
        marks.append(.text(result.columnName, Point(x: left + plotWidth / 2, y: height - 8), size: font, anchor: .middle))
        marks.append(.text(yLabel, Point(x: 6, y: top - 8), size: font * 0.8, anchor: .start))
        switch kind {
        case .histogram:
            guard let plot = result.histogram else { throw AutomationError.invalidArgument("Missing histogram data") }
            for (index, bin) in plot.bins.enumerated() {
                if index % 1024 == 0 { try Task.checkCancellation() }
                let upperLeft = try point(bin.lower, bin.height), lowerRight = try point(bin.upper, 0)
                let rect = Rectangle(x: upperLeft.x, y: upperLeft.y, width: lowerRight.x - upperLeft.x, height: lowerRight.y - upperLeft.y)
                let detail = "[\(bin.lower), \(bin.upper)): count=\(bin.count), relative=\(bin.relativeFrequency), density=\(bin.density), height=\(bin.height)"
                marks.append(.rectangle(rect, description: detail))
            }
        case .dotplot:
            guard let plot = result.dotplot else { throw AutomationError.invalidArgument("Missing dot plot data") }
            for (index, dot) in plot.points.enumerated() {
                if index % 1024 == 0 { try Task.checkCancellation() }
                let detail = "observation \(dot.sourceIndex + 1): value=\(dot.value), plotted x=\(dot.x), stack=\(dot.stack), bin=\(dot.binIndex)"
                marks.append(.dot(try point(dot.x, Double(dot.stack)), radius: 3.5, description: detail))
            }
        case .boxplot:
            guard let plot = result.boxplot else { throw AutomationError.invalidArgument("Missing box plot data") }
            let half = plot.boxHeight / 2, cap = plot.boxHeight / 4, offset = plot.verticalOffset
            let upperLeft = try point(plot.firstQuartile, offset + half)
            let lowerRight = try point(plot.thirdQuartile, offset - half)
            let rect = Rectangle(x: upperLeft.x, y: upperLeft.y, width: lowerRight.x - upperLeft.x, height: lowerRight.y - upperLeft.y)
            marks.append(.rectangle(rect, description: "Q1=\(plot.firstQuartile), median=\(plot.median), Q3=\(plot.thirdQuartile)"))
            marks.append(.line([try point(plot.lowerWhisker, offset), try point(plot.firstQuartile, offset)], data: true))
            marks.append(.line([try point(plot.thirdQuartile, offset), try point(plot.upperWhisker, offset)], data: true))
            marks.append(.line([try point(plot.lowerWhisker, offset - cap), try point(plot.lowerWhisker, offset + cap)], data: true))
            marks.append(.line([try point(plot.upperWhisker, offset - cap), try point(plot.upperWhisker, offset + cap)], data: true))
            marks.append(.line([try point(plot.median, offset - half), try point(plot.median, offset + half)], data: true))
            for (index, outlier) in plot.outliers.enumerated() {
                if index % 1024 == 0 { try Task.checkCancellation() }
                marks.append(.dot(try point(outlier, offset), radius: 3.5, description: "outlier=\(outlier)"))
            }
        }
        self.marks = marks
    }

    func svg(color: PlotRendering.RenderColor, lineWidth: Double) throws -> String {
        let escapedTitle = MathMarkup.escapeXML(title)
        var source = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(width)\" height=\"\(height)\" viewBox=\"0 0 \(width) \(height)\" role=\"img\"><title>\(escapedTitle)</title><desc>\(MathMarkup.escapeXML(description))</desc><rect width=\"100%\" height=\"100%\" fill=\"white\"/>"
        for (index, mark) in marks.enumerated() {
            if index % 1024 == 0 { try Task.checkCancellation() }
            switch mark {
            case .rectangle(let rect, let detail):
                source += "<rect x=\"\(rect.x)\" y=\"\(rect.y)\" width=\"\(rect.width)\" height=\"\(rect.height)\" fill=\"\(color.hex)\" fill-opacity=\"\(0.4 * color.alpha)\" stroke=\"\(color.hex)\" stroke-opacity=\"\(color.alpha)\" stroke-width=\"\(lineWidth)\"><title>\(MathMarkup.escapeXML(detail))</title></rect>"
            case .line(let points, let data):
                let coordinates = points.map { "\($0.x),\($0.y)" }.joined(separator: " ")
                source += "<polyline points=\"\(coordinates)\" fill=\"none\" stroke=\"\(data ? color.hex : "#8E8E93")\" stroke-opacity=\"\(data ? color.alpha : 1)\" stroke-width=\"\(data ? lineWidth : 1)\"/>"
            case .dot(let point, let radius, let detail):
                source += "<circle cx=\"\(point.x)\" cy=\"\(point.y)\" r=\"\(radius)\" fill=\"\(color.hex)\" fill-opacity=\"\(color.alpha)\"><title>\(MathMarkup.escapeXML(detail))</title></circle>"
            case .text(let text, let position, let size, let anchor):
                // Keep long names complete. SVG clients choose their own system
                // font, so use a conservative advance estimate when constraining
                // a label; native output uses Core Text's measured advance.
                let available = availableTextWidth(at: position, anchor: anchor)
                let constrained = Double(text.utf16.count) * size * 1.1 > available
                let fitting = constrained ? " textLength=\"\(available)\" lengthAdjust=\"spacingAndGlyphs\"" : ""
                source += "<text x=\"\(position.x)\" y=\"\(position.y)\" font-family=\"system-ui,sans-serif\" font-size=\"\(size)\" text-anchor=\"\(anchor.rawValue)\" fill=\"#202020\"\(fitting)>\(MathMarkup.escapeXML(text))</text>"
            }
        }
        return source + "</svg>"
    }

    #if os(macOS)
    func draw(in context: CGContext, frame: CGRect, color: PlotRendering.RenderColor, lineWidth: Double, pdfTaggedText: Bool = false) throws {
        func point(_ p: Point) -> CGPoint { CGPoint(x: frame.minX + CGFloat(p.x), y: frame.maxY - CGFloat(p.y)) }
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(frame)
        for (index, mark) in marks.enumerated() {
            if index % 1024 == 0 { try Task.checkCancellation() }
            switch mark {
            case .rectangle(let rect, _):
                let rectangle = CGRect(x: frame.minX + CGFloat(rect.x), y: frame.maxY - CGFloat(rect.y + rect.height), width: CGFloat(rect.width), height: CGFloat(rect.height))
                context.setFillColor(color.cgColor(alphaMultiplier: 0.4)); context.fill(rectangle)
                context.setStrokeColor(color.cgColor()); context.setLineWidth(CGFloat(lineWidth)); context.stroke(rectangle)
            case .line(let points, let data):
                context.setStrokeColor(data ? color.cgColor() : CGColor(gray: 0.56, alpha: 1))
                context.setLineWidth(data ? CGFloat(lineWidth) : 1)
                context.addLines(between: points.map(point)); context.strokePath()
            case .dot(let position, let radius, _):
                let center = point(position)
                context.setFillColor(color.cgColor())
                context.fillEllipse(in: CGRect(x: center.x - CGFloat(radius), y: center.y - CGFloat(radius), width: CGFloat(radius * 2), height: CGFloat(radius * 2)))
            case .text(let text, let position, let size, let anchor):
                let font = CTFontCreateUIFontForLanguage(.system, CGFloat(size), nil) ?? CTFontCreateWithName("Helvetica" as CFString, CGFloat(size), nil)
                let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: 0.12, alpha: 1)] as CFDictionary
                let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes)!)
                let textWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                let available = CGFloat(availableTextWidth(at: position, anchor: anchor))
                let horizontalScale = textWidth > 0 ? min(1, available / textWidth) : 1
                let renderedWidth = textWidth * horizontalScale
                var baseline = point(position)
                if anchor == .middle { baseline.x -= renderedWidth / 2 }
                if anchor == .end { baseline.x -= renderedWidth }
                context.saveGState()
                context.translateBy(x: baseline.x, y: baseline.y)
                context.scaleBy(x: horizontalScale, y: 1)
                MathTypesetting.drawTextLine(line, actualText: text, in: context, at: .zero, pdfTaggedText: pdfTaggedText)
                context.restoreGState()
            }
        }
    }
    #endif

    private static func number(_ value: Double) -> String { String(format: "%.6g", locale: Locale(identifier: "en_US_POSIX"), value) }

    private func availableTextWidth(at point: Point, anchor: Anchor) -> Double {
        switch anchor {
        case .start: return max(1, width - point.x - 6)
        case .middle: return max(1, 2 * min(point.x - 6, width - point.x - 6))
        case .end: return max(1, point.x - 6)
        }
    }

    private struct AxisRange {
        let lower: Double
        let upper: Double
        init(_ minimum: Double, _ maximum: Double, padding: Double = 0) throws {
            guard minimum.isFinite, maximum.isFinite, minimum <= maximum, padding.isFinite, padding >= 0 else { throw AutomationError.invalidArgument("Invalid statistical chart extent") }
            var lower = minimum, upper = maximum
            if padding > 0 {
                let a = minimum - padding, b = maximum + padding
                if a.isFinite { lower = a }
                if b.isFinite { upper = b }
            }
            if lower == upper {
                let extent = max(0.5, abs(minimum) * 0.05)
                let a = minimum - extent, b = maximum + extent
                if a.isFinite { lower = a }
                if b.isFinite { upper = b }
            }
            guard lower < upper else { throw AutomationError.notSupported("The statistical chart axis cannot be resolved at binary64 precision") }
            self.lower = lower; self.upper = upper
        }
        func fraction(_ value: Double) throws -> Double {
            let span = upper - lower, difference = value - lower
            let result: Double
            if span.isFinite, difference.isFinite { result = difference / span }
            else {
                let scale = max(abs(lower), abs(upper))
                result = (value / scale - lower / scale) / (upper / scale - lower / scale)
            }
            guard result.isFinite, result >= -1e-12, result <= 1 + 1e-12 else { throw AutomationError.invalidArgument("Statistical mark lies outside its computed chart extent") }
            return min(1, max(0, result))
        }
        func value(at fraction: Double) -> Double { lower * (1 - fraction) + upper * fraction }
    }
}
