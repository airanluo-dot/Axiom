import Foundation
import AxiomMath
import AxiomDocument
import AxiomPlot
import AxiomGeometry
#if os(macOS)
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
#endif

public struct ClippedPlotSegment: Sendable {
    public let start: Point2D
    public let end: Point2D
    public let startFraction: Double
    public let endFraction: Double
}

/// Display-only clipping is distinct from a function sample. An edge origin
/// identifies two actual samples and an attribute interpolation fraction; it
/// does not claim that evaluating the function at an interpolated t would
/// produce the straight chord's clipped position.
enum ClippedPlotVertexOrigin: Equatable, Sendable {
    case sample(segment: Int, vertex: Int)
    case edge(segment: Int, from: Int, to: Int, fraction: Double)
}

struct ClippedCurve2D: Sendable {
    let segments: [[Point2D]]
    let origins: [[ClippedPlotVertexOrigin]]
    let source: Curve2D
    var evaluationCount: Int { source.evaluationCount }
    var warnings: [String] { source.warnings }
}

public enum PlotRendering {
    /// Clip filled geometry before conversion to pixel coordinates. The caller
    /// keeps the original polygon's color and identity; these constructed
    /// vertices are presentation geometry, never new mathematical samples.
    public static func clipPolygon(_ vertices: [Point2D], bounds: PlotBounds2D) throws -> [Point2D] {
        try Task.checkCancellation(); try bounds.validate()
        guard vertices.allSatisfy(\.isFinite), vertices.count <= 1_000_000 else { throw PlotError.invalidArgument("Polygon clipping requires at most one million finite vertices") }
        guard vertices.count >= 3 else { return [] }
        if vertices.allSatisfy({ (bounds.xMin...bounds.xMax).contains($0.x) && (bounds.yMin...bounds.yMax).contains($0.y) }) { return vertices }
        var polygon = vertices
        let sides: [(axis: Int, boundary: Double, keepGreater: Bool)] = [
            (0, bounds.xMin, true), (0, bounds.xMax, false), (1, bounds.yMin, true), (1, bounds.yMax, false)
        ]
        for side in sides {
            guard let last = polygon.last else { return [] }
            func coordinate(_ point: Point2D) -> Double { side.axis == 0 ? point.x : point.y }
            func inside(_ point: Point2D) -> Bool { side.keepGreater ? coordinate(point) >= side.boundary : coordinate(point) <= side.boundary }
            func intersection(_ a: Point2D, _ b: Point2D) throws -> Point2D {
                let first = try Rational(exactBinary64: coordinate(a)), second = try Rational(exactBinary64: coordinate(b))
                let boundary = try Rational(exactBinary64: side.boundary)
                let fraction = try (boundary - first).divided(by: second - first)
                guard fraction >= 0, fraction <= 1 else { throw PlotError.invalidArgument("Polygon crossing lies outside its source edge") }
                let otherA = side.axis == 0 ? a.y : a.x, otherB = side.axis == 0 ? b.y : b.x
                let lower = min(otherA, otherB), upper = max(otherA, otherB)
                let exactA = try Rational(exactBinary64: otherA), exactB = try Rational(exactBinary64: otherB)
                let exact = exactA + (exactB - exactA) * fraction
                let approximate = try exact.binary64()
                guard approximate.isFinite, approximate != 0 || exact.isZero else { throw PlotError.invalidArgument("Polygon intersection is outside the numerical rendering range") }
                // Convex interpolation is provably between these endpoints;
                // range clamping only removes conversion roundoff at an endpoint.
                let other = min(upper, max(lower, approximate))
                return side.axis == 0 ? .init(x: side.boundary, y: other) : .init(x: other, y: side.boundary)
            }
            var result: [Point2D] = [], previous = last, previousInside = inside(last)
            for current in polygon {
                try Task.checkCancellation()
                let currentInside = inside(current)
                if currentInside != previousInside { result.append(try intersection(previous, current)) }
                if currentInside { result.append(current) }
                previous = current; previousInside = currentInside
            }
            polygon = []
            for point in result where polygon.last != point { polygon.append(point) }
            if polygon.count > 1, polygon.first == polygon.last { polygon.removeLast() }
        }
        guard polygon.count >= 3 else { return [] }
        guard polygon.allSatisfy({ (bounds.xMin...bounds.xMax).contains($0.x) && (bounds.yMin...bounds.yMax).contains($0.y) }) else { throw PlotError.invalidArgument("Clipped polygon cannot be represented inside the requested viewport") }
        return polygon
    }

    /// Clip real source geometry before native pixel conversion. Fractions
    /// interpolate source vertex attributes, including colors and opacity.
    public static func clipSegment(from first: Point2D, to last: Point2D, bounds: PlotBounds2D) throws -> ClippedPlotSegment? {
        try Task.checkCancellation()
        try bounds.validate()
        guard first.isFinite, last.isFinite else { throw AutomationError.invalidArgument("Clipping requires finite source points") }
        func code(_ point: Point2D) -> Int {
            (point.x < bounds.xMin ? 1 : 0) | (point.x > bounds.xMax ? 2 : 0)
                | (point.y < bounds.yMin ? 4 : 0) | (point.y > bounds.yMax ? 8 : 0)
        }
        let firstCode = code(first), lastCode = code(last)
        if (firstCode | lastCode) == 0 {
            return .init(start: first, end: last, startFraction: 0, endFraction: first == last ? 0 : 1)
        }
        if (firstCode & lastCode) != 0 { return nil }

        // Only boundary-crossing segments need exact constructions. Interpret
        // every input as its actual binary64 value, not its shortest decimal
        // spelling. A rounded t can lose hundreds of orders of magnitude of
        // boundary displacement, even when the intersection itself is small.
        var powers: [Int: BigInteger] = [0: .one]
        func powerOfTwo(_ exponent: Int) throws -> BigInteger {
            if let cached = powers[exponent] { return cached }
            let value = try BigInteger(2).power(exponent)
            powers[exponent] = value
            return value
        }
        func exact(_ value: Double) throws -> Rational {
            let bits = value.bitPattern
            let storedExponent = Int((bits >> 52) & 0x7ff)
            var significand = bits & 0x000f_ffff_ffff_ffff
            if storedExponent != 0 { significand |= 0x0010_0000_0000_0000 }
            if significand == 0 { return Rational(0) }
            var exponent = storedExponent == 0 ? -1074 : storedExponent - 1075
            let trailing = significand.trailingZeroBitCount
            significand >>= trailing; exponent += trailing
            let magnitude = BigInteger(Int64(significand))
            let numerator = bits >> 63 == 0 ? magnitude : -magnitude
            if exponent >= 0 { return Rational(try numerator * powerOfTwo(exponent)) }
            return try Rational(numerator, powerOfTwo(-exponent))
        }

        // Convert once, with an exact quotient/remainder and nearest-even
        // rounding. This also covers subnormals without a decimal conversion
        // or an overflowing intermediate numerator/denominator in Double.
        func rounded(_ value: Rational) throws -> Double {
            if value.isZero { return 0 }
            let numerator = value.numerator.magnitude, denominator = value.denominator
            var exponent = Int(floor(Double(numerator.decimalDigitCount - denominator.decimalDigitCount) * 3.321928094887362))
            func belowPower(_ candidate: Int) throws -> Bool {
                if candidate >= 0 {
                    let boundary = try denominator * powerOfTwo(candidate)
                    return numerator < boundary
                }
                let scaled = try numerator * powerOfTwo(-candidate)
                return scaled < denominator
            }
            // The decimal-length estimate is only a starting bracket; all
            // exponent decisions are checked with exact integer comparisons.
            while try belowPower(exponent) { exponent -= 1 }
            while !(try belowPower(exponent + 1)) { exponent += 1 }
            let subnormal = exponent < -1022
            let shift = subnormal ? 1074 : 52 - exponent
            let scaledNumerator: BigInteger, scaledDenominator: BigInteger
            if shift >= 0 {
                scaledNumerator = try numerator * powerOfTwo(shift); scaledDenominator = denominator
            } else {
                scaledNumerator = numerator; scaledDenominator = try denominator * powerOfTwo(-shift)
            }
            let division = try scaledNumerator.quotientAndRemainder(dividingBy: scaledDenominator)
            guard let integer = division.quotient.int64Value, integer >= 0, integer <= 9_007_199_254_740_992 else {
                throw AutomationError.invalidArgument("Clipped coordinates exceed binary64 significand resolution")
            }
            var significand = UInt64(integer)
            let twiceRemainder = division.remainder * BigInteger(2)
            if twiceRemainder > scaledDenominator || (twiceRemainder == scaledDenominator && significand & 1 == 1) {
                significand += 1
            }
            var bits: UInt64
            if subnormal { bits = significand }
            else {
                if significand == 0x0020_0000_0000_0000 { significand >>= 1; exponent += 1 }
                guard exponent <= 1023, significand >= 0x0010_0000_0000_0000 else {
                    throw AutomationError.invalidArgument("Clipped coordinates exceed the finite binary64 range")
                }
                bits = (UInt64(exponent + 1023) << 52) | (significand - 0x0010_0000_0000_0000)
            }
            if value.numerator.isNegative { bits |= 0x8000_0000_0000_0000 }
            return Double(bitPattern: bits)
        }

        let ax = try exact(first.x), ay = try exact(first.y)
        let dx = try exact(last.x) - ax, dy = try exact(last.y) - ay
        var enter = Rational(0), exit = Rational(1)
        func constrain(origin: Rational, delta: Rational, lower: Double, upper: Double) throws -> Bool {
            let low = try exact(lower), high = try exact(upper)
            if delta.isZero { return low <= origin && origin <= high }
            let firstCrossing = try (low - origin).divided(by: delta)
            let lastCrossing = try (high - origin).divided(by: delta)
            enter = max(enter, min(firstCrossing, lastCrossing))
            exit = min(exit, max(firstCrossing, lastCrossing))
            return enter <= exit
        }
        guard try constrain(origin: ax, delta: dx, lower: bounds.xMin, upper: bounds.xMax),
              try constrain(origin: ay, delta: dy, lower: bounds.yMin, upper: bounds.yMax) else { return nil }
        func point(at fraction: Rational) throws -> Point2D {
            if fraction == Rational(0) { return first }
            if fraction == Rational(1) { return last }
            return try Point2D(x: rounded(ax + dx * fraction), y: rounded(ay + dy * fraction))
        }
        let start = try point(at: enter), end = try point(at: exit)
        guard start.isFinite, end.isFinite, code(start) == 0, code(end) == 0 else {
            throw AutomationError.invalidArgument("Clipped coordinates cannot be represented inside this viewport")
        }
        guard start != end || enter == exit else {
            throw AutomationError.invalidArgument("The visible segment is smaller than binary64 coordinate resolution; adjust the viewport or source coordinates")
        }
        // Fractions are approximate vertex-attribute coordinates. At extreme
        // scales both may round to the same Double; geometry was constructed
        // independently and must never be reconstructed from these fractions.
        return try .init(start: start, end: end, startFraction: rounded(enter), endFraction: rounded(exit))
    }
    public static func svg(expression: String, document: WorkspaceDocument, bounds: PlotBounds2D, width: Int = 1200, height: Int = 900, style: BlockStyle = .init(), mathModules: [any MathFunctionModule] = [], primitiveMode: Bool = false, statisticalConfiguration: StatisticalPlotConfiguration? = nil) throws -> String {
        try bounds.validate()
        let prepared = try WorkspaceStatisticalPlotter.prepare(source: expression, document: document, mathModules: mathModules)
        let primitive = prepared.statisticalPlan != nil ? false : primitiveMode ? true :
            try WorkspacePrimitivePlotter.matches(source: expression, document: document, mathModules: mathModules, preparedEngine: prepared.engine)
        if prepared.statisticalPlan != nil || primitive || !(style.colorExpression ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return try ColorPlotRendering.svg(expression: expression, document: document, bounds: bounds, width: width, height: height, style: style, mathModules: mathModules, primitiveMode: primitive, statisticalConfiguration: statisticalConfiguration, prepared: prepared)
        }
        try bounds.validate()
        guard (100...16_384).contains(width), (100...16_384).contains(height) else { throw AutomationError.invalidArgument("Export dimensions must be 100...16384 pixels") }
        let color = try RenderColor(style)
        let w = Double(width), h = Double(height)
        func point(_ p: Point2D) throws -> String {
            let n = try normalized(p, bounds: bounds)
            return "\(n.x * w),\((1 - n.y) * h)"
        }
        let relation = WorkspacePlotter.relation(expression)
        let inequality = relation.map { ["<", "<=", ">", ">="].contains($0.op) } ?? false
        var content = "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>"
        if bounds.xMin <= 0 && bounds.xMax >= 0 {
            let x = try normalized(Point2D(x: 0, y: bounds.yMin), bounds: bounds).x * w
            content += "<line x1=\"\(x)\" y1=\"0\" x2=\"\(x)\" y2=\"\(h)\" stroke=\"#8e8e93\"/>"
        }
        if bounds.yMin <= 0 && bounds.yMax >= 0 {
            let y = (1 - (try normalized(Point2D(x: bounds.xMin, y: 0), bounds: bounds)).y) * h
            content += "<line x1=\"0\" y1=\"\(y)\" x2=\"\(w)\" y2=\"\(y)\" stroke=\"#8e8e93\"/>"
        }
        var curves: [Curve2D] = [], diagnostics: [String] = []
        if inequality {
            let family = try WorkspacePlotter.regionSeries2D(source: expression, document: document, bounds: bounds, mathModules: mathModules, preparedEngine: prepared.engine)
            diagnostics += family.diagnostics
            for member in family.members {
                diagnostics += member.diagnostics
                if let error = member.componentError { diagnostics.append("Component \(member.path): " + error.message) }
                guard let region = member.geometry else { continue }
                curves.append(region.boundary); diagnostics += region.warnings
                for polygon in region.polygons { content += "<polygon points=\"" + (try polygon.map(point)).joined(separator: " ") + "\" fill=\"\(color.hex)\" fill-opacity=\"\(0.18 * color.alpha)\"/>" }
            }
        } else {
            let family = try WorkspacePlotter.curveSeries2D(source: expression, document: document, bounds: bounds, samples: 1024, mathModules: mathModules, preparedEngine: prepared.engine)
            diagnostics += family.diagnostics
            for member in family.members {
                diagnostics += member.diagnostics
                if let error = member.componentError { diagnostics.append("Component \(member.path): " + error.message) }
                if let curve = member.geometry { curves.append(curve); diagnostics += curve.warnings }
            }
        }
        let dash = relation?.op == "<" || relation?.op == ">" ? " stroke-dasharray=\"7 5\"" : ""
        for curve in curves {
            for segment in try clipped(curve, bounds: bounds).segments where !segment.isEmpty {
                if let first = segment.first, segment.allSatisfy({ $0 == first }) {
                    let p = try normalized(first, bounds: bounds)
                    content += "<circle cx=\"\(p.x * w)\" cy=\"\((1 - p.y) * h)\" r=\"\(max(3, style.lineWidth * 1.8))\" fill=\"\(color.hex)\" fill-opacity=\"\(color.alpha)\"/>"
                } else {
                    content += "<polyline points=\"" + (try segment.map(point)).joined(separator: " ") + "\" fill=\"none\" stroke=\"\(color.hex)\" stroke-width=\"\(style.lineWidth)\" stroke-opacity=\"\(color.alpha)\"\(dash)/>"
                }
            }
        }
        let description = "Axiom sampled graph; editable source and viewport remain in the .axiom document. Finite sampling is an approximation. " + diagnostics.joined(separator: " ")
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(width)\" height=\"\(height)\" viewBox=\"0 0 \(width) \(height)\" role=\"img\"><title>\(MathMarkup.escapeXML(expression))</title><desc>\(MathMarkup.escapeXML(description))</desc><defs><clipPath id=\"viewport\"><rect width=\"\(width)\" height=\"\(height)\"/></clipPath></defs><g clip-path=\"url(#viewport)\">\(content)</g></svg>"
    }

    public static func rasterOrPDF(format: String, document: WorkspaceDocument, expression: String?, bounds: PlotBounds2D, blockID: UUID? = nil, mathModules: [any MathFunctionModule] = []) throws -> Data {
        guard format == "pdf" || format == "png" else { throw AutomationError.invalidArgument("Native rendering format must be png or pdf") }
        _ = try document.validated(); try bounds.validate()
        let selected = blockID.flatMap { id in document.blocks.first { $0.id == id } }
        guard blockID == nil || selected != nil else { throw AutomationError.invalidArgument("Selected render block does not exist") }
        #if os(macOS)
        let width = 1200, height = 900
        let output = NSMutableData(), context: CGContext
        if format == "pdf" {
            var mediaBox = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
            guard let consumer = CGDataConsumer(data: output as CFMutableData), let c = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { throw AutomationError.invalidArgument("Cannot create PDF context") }
            context = c; context.beginPDFPage(nil)
        } else {
            guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw AutomationError.invalidArgument("Cannot create image context") }
            context = c
        }
        let layout = PageLayout(context: context, isPDF: format == "pdf", page: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        let mathematics = MathTypesettingContext(document: document, mathModules: mathModules)
        try layout.text(document.title, size: 26)
        layout.y -= 12
        if let expression {
            try layout.formula(expression, mathematics: mathematics, size: 22)
            let style = selected?.style ?? document.blocks.first(where: { $0.source == expression && [.expression, .plot2D].contains($0.kind) })?.style ?? .init()
            let frame = try layout.frame(height: 600)
            try drawGraph(expression, document: document, bounds: bounds, style: style, context: context, frame: frame, mathModules: mathModules, primitiveMode: selected?.plotKind == "primitive", statisticalConfiguration: selected?.statisticalPlot)
        } else {
            for block in selected.map({ [$0] }) ?? document.blocks {
                try Task.checkCancellation()
                if !block.title.isEmpty { try layout.text(block.title, size: 20) }
                if !block.enabled { try layout.text("[disabled]", size: 12) }
                switch block.kind {
                case .table:
                    guard let table = block.table else { throw AutomationError.invalidArgument("A table block has no table data") }
                    if table.columns.isEmpty { try layout.text("[empty table]", size: 16) }
                    else {
                        try layout.text(table.columns.joined(separator: "  │  "), size: 17)
                        for (index, row) in table.rows.enumerated() {
                            // Repeated column names keep wrapped and multipage rows unambiguous.
                            let values = zip(table.columns, row).map { "\($0.0): \($0.1)" }.joined(separator: "  │  ")
                            try layout.text("\(index + 1). " + values, size: 16)
                        }
                    }
                    if table.chart != nil {
                        let result = try TableChartEvaluator.evaluate(table)
                        let frame = try layout.frame(height: 430)
                        let scene = try StatisticalChartScene(result: result, title: "", width: Double(frame.width), height: Double(frame.height))
                        try scene.draw(in: context, frame: frame, color: RenderColor(block.style), lineWidth: block.style.lineWidth, pdfTaggedText: layout.isPDF)
                    }
                case .plot2D:
                    try layout.formula(block.source, mathematics: mathematics, size: 20)
                    let frame = try layout.frame(height: 430)
                    try drawGraph(block.source, document: document, bounds: bounds, style: block.style, context: context, frame: frame, mathModules: mathModules, primitiveMode: block.plotKind == "primitive", statisticalConfiguration: block.statisticalPlot)
                case .plot3D:
                    try layout.formula(block.source, mathematics: mathematics, size: 20)
                    try layout.text("[default isometric view]", size: 12)
                    let frame = try layout.frame(height: 430)
                    try draw3D(block, document: document, context: context, frame: frame, mathModules: mathModules)
                case .geometry:
                    let geometry = try WorkspaceGeometryEvaluator.evaluate(blockID: block.id, in: document, mathModules: mathModules)
                    let frame = try layout.frame(height: 430)
                    try drawGeometry(geometry, bounds: bounds, style: block.style, context: context, frame: frame, pdfTaggedText: layout.isPDF)
                case .image:
                    if !block.source.isEmpty { try layout.text(block.source, size: 16) }
                    guard let asset = block.asset else { throw AutomationError.invalidArgument("An image block has no embedded asset") }
                    try layout.text(asset.name, size: 14)
                    try drawAsset(asset, layout: layout)
                case .slider:
                    guard let slider = block.slider else { throw AutomationError.invalidArgument("A slider block has no configuration") }
                    try layout.text(slider.sourceDescription, size: 17)
                    if !block.source.isEmpty { try layout.text(block.source, size: 16) }
                case .action:
                    try layout.text(block.source, size: 17)
                    if let interval = block.timerInterval { try layout.text("Timer interval: \(interval) s", size: 14) }
                case .expression: try layout.formula(block.source, mathematics: mathematics, size: 22)
                case .note: try layout.note(block.source, mathematics: mathematics, precision: document.settings.precision)
                }
                layout.y -= 18
            }
        }
        if format == "pdf" {
            context.endPDFPage(); context.closePDF()
            return try PDFLogicalText.preserveGeneratedPDF(output as Data)
        }
        guard let image = context.makeImage(), let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.png.identifier as CFString, 1, nil) else { throw AutomationError.invalidArgument("Cannot encode PNG") }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw AutomationError.invalidArgument("PNG encoding failed") }
        return output as Data
        #else
        throw AutomationError.notSupported("PNG/PDF rendering uses the native macOS Core Graphics runtime. SVG and editable exports are available in the portable core.")
        #endif
    }

    /// Division before subtraction avoids overflow for finite points far from the viewport.
    static func normalized(_ point: Point2D, bounds: PlotBounds2D) throws -> Point2D {
        func coordinate(_ value: Double, lower: Double, upper: Double) -> Double {
            let span = upper - lower, difference = value - lower
            return difference.isFinite ? difference / span : value / span - lower / span
        }
        let mapped = Point2D(x: coordinate(point.x, lower: bounds.xMin, upper: bounds.xMax), y: coordinate(point.y, lower: bounds.yMin, upper: bounds.yMax))
        guard mapped.isFinite, abs(mapped.x) <= 1e12, abs(mapped.y) <= 1e12 else { throw AutomationError.invalidArgument("Graph coordinates exceed this viewport's rendering range. Adjust the bounds; original numerical data has not been truncated.") }
        return mapped
    }

    /// Clips each line segment before mapping to pixels, retaining true path breaks.
    /// Far-offscreen samples such as x^100 must not overflow a rendering transform.
    static func clipped(_ curve: Curve2D, bounds: PlotBounds2D) throws -> ClippedCurve2D {
        try Task.checkCancellation()
        try bounds.validate()
        try curve.validateParameters()
        func code(_ p: Point2D) -> Int {
            (p.x < bounds.xMin ? 1 : 0) | (p.x > bounds.xMax ? 2 : 0) | (p.y < bounds.yMin ? 4 : 0) | (p.y > bounds.yMax ? 8 : 0)
        }
        var segments: [[Point2D]] = [], origins: [[ClippedPlotVertexOrigin]] = []
        for (segmentIndex, segment) in curve.segments.enumerated() {
            try Task.checkCancellation()
            if segment.count == 1, let p = segment.first {
                guard p.isFinite else { throw AutomationError.invalidArgument("A sampled graph contains nonfinite coordinates") }
                if code(p) == 0 {
                    segments.append([p]); origins.append([.sample(segment: segmentIndex, vertex: 0)])
                }
                continue
            }
            guard segment.count > 1 else { continue }
            var current: [Point2D] = [], currentOrigins: [ClippedPlotVertexOrigin] = []
            func flush() {
                if !current.isEmpty { segments.append(current); origins.append(currentOrigins) }
                current = []; currentOrigins = []
            }
            for index in 1..<segment.count {
                if let pair = try clipSegment(from: segment[index - 1], to: segment[index], bounds: bounds) {
                    let start: ClippedPlotVertexOrigin = pair.start == segment[index - 1]
                        ? .sample(segment: segmentIndex, vertex: index - 1)
                        : .edge(segment: segmentIndex, from: index - 1, to: index, fraction: pair.startFraction)
                    let end: ClippedPlotVertexOrigin = pair.end == segment[index]
                        ? .sample(segment: segmentIndex, vertex: index)
                        : .edge(segment: segmentIndex, from: index - 1, to: index, fraction: pair.endFraction)
                    if current.last == pair.start, currentOrigins.last == start {
                        current.append(pair.end); currentOrigins.append(end)
                    } else {
                        flush()
                        current = [pair.start, pair.end]; currentOrigins = [start, end]
                    }
                } else { flush() }
            }
            flush()
        }
        return ClippedCurve2D(segments: segments, origins: origins, source: curve)
    }

    struct RenderColor {
        let red: Double, green: Double, blue: Double, alpha: Double
        let hex: String
        init(_ style: BlockStyle) throws {
            var text = style.color
            guard text.first == "#" else { throw AutomationError.invalidArgument("Render colors must be #RGB, #RRGGBB or #RRGGBBAA") }
            text.removeFirst()
            if text.count == 3 { text = text.map { String(repeating: String($0), count: 2) }.joined() }
            guard [6, 8].contains(text.count), let encoded = UInt32(text, radix: 16), style.lineWidth.isFinite, style.lineWidth > 0, style.opacity.isFinite, (0...1).contains(style.opacity) else { throw AutomationError.invalidArgument("Invalid render color, width or opacity") }
            let rgb = text.count == 8 ? encoded >> 8 : encoded
            red = Double((rgb >> 16) & 255) / 255; green = Double((rgb >> 8) & 255) / 255; blue = Double(rgb & 255) / 255
            alpha = style.opacity * (text.count == 8 ? Double(encoded & 255) / 255 : 1)
            hex = String(format: "#%06X", rgb)
        }
        #if os(macOS)
        func cgColor(alphaMultiplier: Double = 1) -> CGColor { CGColor(red: red, green: green, blue: blue, alpha: alpha * alphaMultiplier) }
        #endif
    }

    #if os(macOS)
    private final class PageLayout {
        let context: CGContext, isPDF: Bool, page: CGRect
        var y: CGFloat
        var contentWidth: CGFloat { page.width - 96 }
        private var inlineBoxes: [(box: MathFormulaLayout, x: CGFloat)] = []
        private var inlineWidth: CGFloat = 0
        private let bodySize: CGFloat = 18
        init(context: CGContext, isPDF: Bool, page: CGRect) {
            self.context = context; self.isPDF = isPDF; self.page = page; y = page.maxY - 48
            whitePage()
        }
        func whitePage() { context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(page) }
        func ensureSpace(_ height: CGFloat) throws {
            guard height.isFinite, height > 0, height <= page.height - 96 else { throw AutomationError.invalidArgument("Rendered item does not fit a page") }
            if y - height < 48 {
                guard isPDF else { throw AutomationError.invalidArgument("The entire document does not fit one PNG. Export PDF for multiple pages, or select a single block/graph.") }
                context.endPDFPage(); context.beginPDFPage(nil); whitePage(); y = page.maxY - 48
            }
        }
        func frame(height: CGFloat) throws -> CGRect {
            try flushInline()
            try ensureSpace(height)
            y -= height
            let frame = CGRect(x: 48, y: y, width: contentWidth, height: height)
            y -= 12
            return frame
        }
        func text(_ text: String, size: CGFloat) throws {
            try flushInline()
            let font = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
            let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: 0.12, alpha: 1)] as CFDictionary
            let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            let original = normalized as NSString
            let attributed = CFAttributedStringCreate(nil, normalized as CFString, attributes)!
            let typesetter = CTTypesetterCreateWithAttributedString(attributed), length = CFAttributedStringGetLength(attributed)
            let lineHeight = max(size * 1.45, CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font) + 3)
            var start = 0
            while start < length {
                try Task.checkCancellation()
                var count = CTTypesetterSuggestLineBreak(typesetter, start, Double(contentWidth))
                if count == 0 { count = CTTypesetterSuggestClusterBreak(typesetter, start, Double(contentWidth)) }
                guard count > 0 else { throw AutomationError.invalidArgument("A text cluster exceeds the printable page width") }
                var line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))
                var box = MathTypesetting.line(line, fontSize: size, actualText: original.substring(with: NSRange(location: start, length: count)))
                if box.width > contentWidth + 0.01 {
                    count = CTTypesetterSuggestClusterBreak(typesetter, start, Double(contentWidth))
                    guard count > 0 else { throw AutomationError.invalidArgument("A text cluster exceeds the printable page width") }
                    line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))
                    box = MathTypesetting.line(line, fontSize: size, actualText: original.substring(with: NSRange(location: start, length: count)))
                    guard box.width <= contentWidth + 0.01 else { throw AutomationError.invalidArgument("A text cluster exceeds the printable page width") }
                }
                let height = max(lineHeight, box.height + 3)
                try ensureSpace(height)
                box.draw(in: context, atBaseline: CGPoint(x: 48, y: y - max(box.ascent, CTFontGetAscent(font))), pdfTaggedText: isPDF)
                y -= height; start += count
            }
            if length == 0 { try ensureSpace(lineHeight); y -= lineHeight }
        }

        /// Formula layout never clips or omits a row. An item that cannot fit at
        /// a readable size is represented by its complete source and a visible
        /// diagnostic; ordinary text then wraps and paginates normally.
        func formula(_ source: String, mathematics: MathTypesettingContext, size: CGFloat) throws {
            try flushInline()
            guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                try text(source, size: bodySize)
                return
            }
            let box: MathFormulaLayout
            do {
                let expression = try mathematics.expression(source)
                box = try fitted(MathTypesetting.layout(expression, fontSize: size, customFunctions: mathematics.customFunctionNames(for: source)))
            } catch is CancellationError { throw CancellationError() }
            catch {
                try text("[Formula shown as source: \(error.localizedDescription)]", size: 12)
                try text(source, size: bodySize)
                return
            }
            try display(box)
        }

        func note(_ source: String, mathematics: MathTypesettingContext, precision: Int) throws {
            try flushInline()
            var diagnostics: [String] = []
            var values: [String: MathTypesettingContext.RenderedValue] = [:]
            var formulaNumber = 0
            for token in MathNoteTokenizer.tokens(in: source) {
                try Task.checkCancellation()
                guard let kind = token.kind else { try appendText(token.original); continue }
                formulaNumber += 1
                let box: MathFormulaLayout
                do {
                    let expression = try mathematics.expression(token.expression)
                    let size: CGFloat = kind == .displayedFormula ? 22 : bodySize
                    let formula = try MathTypesetting.layout(expression, fontSize: size, customFunctions: mathematics.customFunctionNames(for: token.expression))
                    if kind == .value {
                        let evaluated: MathTypesettingContext.RenderedValue
                        if let cached = values[token.expression] { evaluated = cached }
                        else { evaluated = try mathematics.value(token.expression); values[token.expression] = evaluated }
                        let value: MathFormulaLayout
                        switch evaluated {
                        case .mathematical(let result): value = try MathTypesetting.layout(value: result, fontSize: size, precision: precision)
                        case .decimal(let result): value = MathTypesetting.text(result, fontSize: size)
                        }
                        box = try fitted(MathTypesetting.row([formula, MathTypesetting.text("=", fontSize: size), value], gap: size * 0.22))
                    } else { box = try fitted(formula) }
                } catch is CancellationError { throw CancellationError() }
                catch {
                    if kind == .displayedFormula { try flushInline() }
                    try appendText(token.original)
                    if kind == .displayedFormula { try flushInline() }
                    diagnostics.append("[Note formula \(formulaNumber) shown as source: \(error.localizedDescription)]")
                    continue
                }
                if kind == .displayedFormula {
                    try flushInline()
                    try display(box, centered: true)
                } else { try append(box) }
            }
            try flushInline()
            for diagnostic in diagnostics { try text(diagnostic, size: 12) }
        }

        private func fitted(_ box: MathFormulaLayout) throws -> MathFormulaLayout {
            let availableHeight = page.height - 108
            let widthScale = box.width > 0 ? contentWidth / box.width : CGFloat(1)
            let heightScale = box.height > 0 ? availableHeight / box.height : CGFloat(1)
            let scale = min(1, min(widthScale, heightScale))
            guard scale.isFinite, scale > 0, box.minimumFontSize * scale >= 8 else {
                throw AutomationError.notSupported("The complete formula cannot fit this page while keeping its smallest text at least 8 points")
            }
            return scale < 1 ? try box.scaled(by: scale) : box
        }

        private func display(_ box: MathFormulaLayout, centered: Bool = false) throws {
            let height = max(bodySize * 1.4, box.height + 12)
            try ensureSpace(height)
            let x: CGFloat = centered ? 48 + (contentWidth - box.width) / 2 : 48
            box.draw(in: context, atBaseline: CGPoint(x: x, y: y - box.ascent - 6), pdfTaggedText: isPDF)
            y -= height
        }

        private func append(_ box: MathFormulaLayout) throws {
            if !inlineBoxes.isEmpty, inlineWidth + box.width > contentWidth + 0.01 { try flushInline() }
            guard box.width <= contentWidth + 0.01 else { throw AutomationError.invalidArgument("A text cluster exceeds the printable page width") }
            inlineBoxes.append((box, inlineWidth))
            inlineWidth += box.width
        }

        private func flushInline(emptyLine: Bool = false) throws {
            guard !inlineBoxes.isEmpty || emptyLine else { return }
            let ascent = max(bodySize * 0.8, inlineBoxes.map { $0.box.ascent }.max() ?? 0)
            let descent = max(bodySize * 0.25, inlineBoxes.map { $0.box.descent }.max() ?? 0)
            let height = max(bodySize * 1.45, ascent + descent + bodySize * 0.22)
            try ensureSpace(height)
            let baseline = y - ascent
            for item in inlineBoxes { item.box.draw(in: context, atBaseline: CGPoint(x: 48 + item.x, y: baseline), pdfTaggedText: isPDF) }
            y -= height
            inlineBoxes.removeAll(keepingCapacity: true)
            inlineWidth = 0
        }

        private func appendText(_ source: String) throws {
            let normalized = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            let paragraphs = normalized.components(separatedBy: "\n")
            for (index, paragraph) in paragraphs.enumerated() {
                try appendTextLine(paragraph)
                if index + 1 < paragraphs.count { try flushInline(emptyLine: true) }
            }
        }

        private func appendTextLine(_ source: String) throws {
            let original = source as NSString
            let font = CTFontCreateUIFontForLanguage(.system, bodySize, nil) ?? CTFontCreateWithName("Helvetica" as CFString, bodySize, nil)
            let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: 0.12, alpha: 1)] as CFDictionary
            let attributed = CFAttributedStringCreate(nil, source as CFString, attributes)!
            let typesetter = CTTypesetterCreateWithAttributedString(attributed)
            let length = CFAttributedStringGetLength(attributed)
            var start = 0
            while start < length {
                try Task.checkCancellation()
                let available = contentWidth - inlineWidth
                if available <= 0 { try flushInline(); continue }
                var count = CTTypesetterSuggestLineBreak(typesetter, start, Double(available))
                if count == 0 {
                    if !inlineBoxes.isEmpty { try flushInline(); continue }
                    count = CTTypesetterSuggestClusterBreak(typesetter, start, Double(available))
                }
                guard count > 0 else { throw AutomationError.invalidArgument("A note text cluster exceeds the printable page width") }
                var line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))
                var box = MathTypesetting.line(line, fontSize: bodySize, actualText: original.substring(with: NSRange(location: start, length: count)))
                if box.width > available + 0.01 {
                    if !inlineBoxes.isEmpty { try flushInline(); continue }
                    count = CTTypesetterSuggestClusterBreak(typesetter, start, Double(contentWidth))
                    guard count > 0 else { throw AutomationError.invalidArgument("A note text cluster exceeds the printable page width") }
                    line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))
                    box = MathTypesetting.line(line, fontSize: bodySize, actualText: original.substring(with: NSRange(location: start, length: count)))
                }
                try append(box)
                start += count
                if start < length { try flushInline() }
            }
        }
    }
    private static func drawLabel(_ text: String, context: CGContext, at position: CGPoint, pdfTaggedText: Bool) {
        let font = CTFontCreateUIFontForLanguage(.system, 13, nil) ?? CTFontCreateWithName("Helvetica" as CFString, 13, nil)
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: 0.12, alpha: 1)] as CFDictionary
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes)!)
        MathTypesetting.drawTextLine(line, actualText: text, in: context, at: position, pdfTaggedText: pdfTaggedText)
    }
    private static func mapper(bounds: PlotBounds2D, frame: CGRect) -> (Point2D) throws -> CGPoint {
        { point in
            let n = try normalized(point, bounds: bounds)
            return CGPoint(x: frame.minX + n.x * frame.width, y: frame.minY + n.y * frame.height)
        }
    }
    private static func drawAxes(bounds: PlotBounds2D, context: CGContext, frame: CGRect) throws {
        let map = mapper(bounds: bounds, frame: frame)
        context.setStrokeColor(CGColor(gray: 0.7, alpha: 1)); context.setLineWidth(1)
        if bounds.yMin <= 0 && bounds.yMax >= 0 {
            context.move(to: try map(Point2D(x: bounds.xMin, y: 0))); context.addLine(to: try map(Point2D(x: bounds.xMax, y: 0)))
        }
        if bounds.xMin <= 0 && bounds.xMax >= 0 {
            context.move(to: try map(Point2D(x: 0, y: bounds.yMin))); context.addLine(to: try map(Point2D(x: 0, y: bounds.yMax)))
        }
        context.strokePath()
    }
    private static func drawCurve(_ curve: Curve2D, bounds: PlotBounds2D, style: BlockStyle, context: CGContext, frame: CGRect) throws {
        let color = try RenderColor(style), map = mapper(bounds: bounds, frame: frame)
        context.setStrokeColor(color.cgColor()); context.setFillColor(color.cgColor()); context.setLineWidth(style.lineWidth)
        for segment in try clipped(curve, bounds: bounds).segments where !segment.isEmpty {
            if let first = segment.first, segment.allSatisfy({ $0 == first }) {
                let p = try map(first), radius = max(3, style.lineWidth * 1.8)
                context.fillEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius))
            } else { context.addLines(between: try segment.map(map)); context.strokePath() }
        }
    }
    private static func drawGraph(_ expression: String, document: WorkspaceDocument, bounds: PlotBounds2D, style: BlockStyle, context: CGContext, frame: CGRect, mathModules: [any MathFunctionModule], primitiveMode: Bool = false, statisticalConfiguration: StatisticalPlotConfiguration? = nil) throws {
        context.saveGState(); defer { context.restoreGState() }; context.clip(to: frame)
        try drawAxes(bounds: bounds, context: context, frame: frame)
        try ColorPlotRendering.draw2D(expression: expression, document: document, bounds: bounds, style: style, context: context, frame: frame, mathModules: mathModules, primitiveMode: primitiveMode, statisticalConfiguration: statisticalConfiguration)
    }

    private static func drawAsset(_ asset: DocumentAsset, layout: PageLayout) throws {
        let context = layout.context
        if asset.mimeType.lowercased() == "application/pdf" {
            guard let provider = CGDataProvider(data: asset.data as CFData), let pdf = CGPDFDocument(provider), (1...1024).contains(pdf.numberOfPages) else { throw AutomationError.invalidArgument("Embedded PDF is unreadable or has more than 1024 pages") }
            guard !pdf.isEncrypted || pdf.isUnlocked else { throw AutomationError.invalidArgument("Embedded PDF is locked") }
            for index in 1...pdf.numberOfPages {
                guard let page = pdf.page(at: index) else { throw AutomationError.invalidArgument("Embedded PDF page is unreadable") }
                let box = page.getBoxRect(.mediaBox)
                guard box.width > 0, box.height > 0 else { throw AutomationError.invalidArgument("Embedded PDF page has invalid bounds") }
                let height = min(640, layout.contentWidth * box.height / box.width)
                let frame = try layout.frame(height: max(24, height))
                context.saveGState(); context.clip(to: frame)
                context.concatenate(page.getDrawingTransform(.mediaBox, rect: frame, rotate: 0, preserveAspectRatio: true)); context.drawPDFPage(page); context.restoreGState()
            }
            return
        }
        guard let source = CGImageSourceCreateWithData(asset.data as CFData, nil), (1...1024).contains(CGImageSourceGetCount(source)) else { throw AutomationError.notSupported("The native image renderer cannot decode \(asset.name) (\(asset.mimeType)). Its original bytes remain available in editable document exports.") }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 2400, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary
        for index in 0..<CGImageSourceGetCount(source) {
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options), image.width > 0, image.height > 0 else { throw AutomationError.invalidArgument("Embedded image frame \(index + 1) cannot be decoded") }
            let height = min(CGFloat(600), layout.contentWidth * CGFloat(image.height) / CGFloat(image.width))
            let frame = try layout.frame(height: max(24, height))
            let scale = min(frame.width / CGFloat(image.width), frame.height / CGFloat(image.height))
            let rendered = CGRect(x: frame.minX, y: frame.minY, width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            context.draw(image, in: rendered)
        }
    }
    private static func drawGeometry(_ snapshot: WorkspaceGeometryEvaluation, bounds: PlotBounds2D, style: BlockStyle, context: CGContext, frame: CGRect, pdfTaggedText: Bool) throws {
        let map = mapper(bounds: bounds, frame: frame), color = try RenderColor(style)
        context.saveGState(); defer { context.restoreGState() }; context.clip(to: frame)
        try drawAxes(bounds: bounds, context: context, frame: frame)
        for node in snapshot.geometry.nodes {
            try Task.checkCancellation()
            guard let value = snapshot.values[node.id] else { throw GeometryError.missingObject(node.id) }
            let rendered = try PlanarPrimitiveGeometry.render(value, bounds: bounds)
            if let region = rendered.region2D {
                context.setFillColor(color.cgColor(alphaMultiplier: 0.12))
                for polygon in region.polygons {
                    let clipped = try clipPolygon(polygon, bounds: bounds)
                    if clipped.count >= 3 {
                        context.addLines(between: try clipped.map(map)); context.closePath(); context.fillPath(using: .evenOdd)
                    }
                }
            }
            if let curve = rendered.curve2D { try drawCurve(curve, bounds: bounds, style: style, context: context, frame: frame) }
            if let point = rendered.point2D {
                try drawCurve(Curve2D(segments: [[point]], evaluationCount: 0), bounds: bounds, style: style, context: context, frame: frame)
                if (bounds.xMin...bounds.xMax).contains(point.x), (bounds.yMin...bounds.yMax).contains(point.y) {
                    let position = try map(point)
                    drawLabel(node.label.isEmpty ? node.id : node.label, context: context, at: CGPoint(x: position.x + 6, y: position.y + 6), pdfTaggedText: pdfTaggedText)
                }
            }
        }
    }
    private static func draw3D(_ block: MathBlock, document: WorkspaceDocument, context: CGContext, frame: CGRect, mathModules: [any MathFunctionModule]) throws {
        let settings = document.settings
        let bounds = PlotBounds3D(xMin: settings.xMin, xMax: settings.xMax, yMin: settings.yMin, yMax: settings.yMax, zMin: settings.zMin, zMax: settings.zMax)
        try bounds.validate()
        let center = Point3D(x: bounds.xMin / 2 + bounds.xMax / 2, y: bounds.yMin / 2 + bounds.yMax / 2, z: bounds.zMin / 2 + bounds.zMax / 2)
        let span = max(bounds.xMax - bounds.xMin, max(bounds.yMax - bounds.yMin, bounds.zMax - bounds.zMin))
        let scale = min(frame.width, frame.height) * 0.8
        func normalized(_ p: Point3D) throws -> Point3D {
            func coordinate(_ v: Double, _ origin: Double) -> Double { let difference = v - origin; return difference.isFinite ? difference / span : v / span - origin / span }
            let n = Point3D(x: coordinate(p.x, center.x), y: coordinate(p.y, center.y), z: coordinate(p.z, center.z))
            guard n.isFinite, [n.x,n.y,n.z].allSatisfy({ abs($0) <= 1e12 }) else { throw AutomationError.invalidArgument("3D coordinates exceed this viewport's rendering range") }
            return n
        }
        func projected(_ p: Point3D) -> CGPoint { CGPoint(x: frame.midX + (p.x - p.y) * sqrt(0.5) * scale, y: frame.midY + (p.z * sqrt(2.0 / 3) - (p.x + p.y) / sqrt(6)) * scale) }
        func depth(_ p: Point3D) -> Double { p.x + p.y + p.z }
        context.saveGState(); defer { context.restoreGState() }; context.clip(to: frame)
        var curves: [(curve: Curve3D, palette: ResolvedPlotSeriesMemberColors)] = []
        var surfaces: [(mesh: Mesh3D, interior: [Point3D], palette: ResolvedPlotSeriesMemberColors)] = []
        let primitive = block.plotKind == "primitive" ? true : try WorkspacePrimitivePlotter.matches(source: block.source, document: document, mathModules: mathModules)
        if primitive {
            let result = try WorkspacePrimitivePlotter.evaluate(source: block.source, document: document, dimension: 3, mathModules: mathModules)
            let colors = try PlotSeriesColorResolver.resolve(series: result.series, style: block.style, document: document, mathModules: mathModules)
            for (member, palette) in zip(result.series.members, colors.members) {
                guard let geometry = member.geometry, !palette.hiddenByColor else { continue }
                let layout = try PrimitivePlotLayout(geometry)
                let curveCount = layout.curve3D?.segments.reduce(0, { $0 + $1.count }) ?? 0
                let meshCount = layout.mesh3D?.vertices.count ?? 0
                guard palette.colors.count == curveCount + meshCount, palette.opacities.count == curveCount + meshCount else { throw AutomationError.invalidArgument("Primitive colors do not match retained geometry") }
                func part(_ range: Range<Int>) -> ResolvedPlotSeriesMemberColors {
                    .init(path: member.path, colors: Array(palette.colors[range]), opacities: Array(palette.opacities[range]), hiddenByColor: false, diagnostics: palette.diagnostics)
                }
                if let curve = layout.curve3D { curves.append((curve, part(0..<curveCount))) }
                if let mesh = layout.mesh3D { surfaces.append((mesh, [], part(curveCount..<(curveCount + meshCount)))) }
            }
        } else if block.plotKind == "curve" {
            let family = try WorkspacePlotter.curveSeries3D(source: block.source, document: document, range: bounds.xMin...bounds.xMax, mathModules: mathModules)
            let colors = try PlotSeriesColorResolver.resolve(series: family, style: block.style, document: document, mathModules: mathModules)
            for (member, palette) in zip(family.members, colors.members) {
                if let curve = member.geometry, !palette.hiddenByColor { curves.append((curve, palette)) }
            }
        } else if let relation = WorkspacePlotter.relation(block.source), ["<","<=",">",">="].contains(relation.op) {
            let family = try WorkspacePlotter.regionSeries3D(source: block.source, document: document, bounds: bounds, resolution: 24, mathModules: mathModules)
            let colors = try PlotSeriesColorResolver.resolve(series: family, style: block.style, document: document, mathModules: mathModules)
            for (member, palette) in zip(family.members, colors.members) {
                if let region = member.geometry, !palette.hiddenByColor { surfaces.append((region.boundary, region.interiorSamples, palette)) }
            }
        } else {
            let family = try WorkspacePlotter.meshSeries3D(source: block.source, document: document, bounds: bounds, resolution: 40, mathModules: mathModules)
            let colors = try PlotSeriesColorResolver.resolve(series: family, style: block.style, document: document, mathModules: mathModules)
            for (member, palette) in zip(family.members, colors.members) {
                if let mesh = member.geometry, !palette.hiddenByColor { surfaces.append((mesh, [], palette)) }
            }
        }
        // Keep each member's indexed topology. Sorting finished triangles for
        // the isometric projection never joins unrelated surfaces.
        struct Face {
            let a: Point3D, b: Point3D, c: Point3D
            let colors: [PlotRGBA]
            let depth: Double
        }
        var faces: [Face] = []
        for surface in surfaces {
            let mesh = surface.mesh
            let colors = zip(surface.palette.colors, surface.palette.opacities).map { PlotRGBA($0.0, opacity: $0.1) }
            guard colors.count == mesh.vertices.count + surface.interior.count else { throw AutomationError.invalidArgument("3D surface colors do not match retained samples") }
            for (index, p) in surface.interior.enumerated() {
                let point = projected(try normalized(p))
                context.setFillColor(colors[mesh.vertices.count + index].cgColor(multiplier: 0.12))
                context.fillEllipse(in: CGRect(x: point.x - 1.2, y: point.y - 1.2, width: 2.4, height: 2.4))
            }
            let vertices = try mesh.vertices.map(normalized)
            for triangle in mesh.triangles {
                let a = vertices[triangle.a], b = vertices[triangle.b], c = vertices[triangle.c]
                faces.append(.init(a: a, b: b, c: c,
                    colors: [colors[triangle.a], colors[triangle.b], colors[triangle.c]], depth: depth(a + b + c)))
            }
        }
        for face in faces.sorted(by: { $0.depth < $1.depth }) {
            try Task.checkCancellation()
            let normal = (face.b - face.a).cross(face.c - face.a).normalized()
            let brightness = 0.42 + 0.58 * abs(normal.dot(Point3D(x: 0.3, y: -0.4, z: 0.8660254)))
            try ColorPlotRendering.drawTriangle([projected(face.a), projected(face.b), projected(face.c)],
                colors: face.colors, brightness: brightness, context: context)
        }
        for item in curves {
            let curve = item.curve
            let colors = zip(item.palette.colors, item.palette.opacities).map { PlotRGBA($0.0, opacity: $0.1) }
            guard colors.count == curve.segments.reduce(0, { $0 + $1.count }) else { throw AutomationError.invalidArgument("3D curve colors do not match retained samples") }
            var cursor = 0
            for segment in curve.segments {
                defer { cursor += segment.count }
                if let first = segment.first, segment.allSatisfy({ $0 == first }) {
                    let p = try projected(normalized(first))
                    for index in segment.indices {
                        context.setFillColor(colors[cursor + index].cgColor())
                        context.fillEllipse(in: CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4))
                    }
                } else if segment.count > 1 {
                    for i in 1..<segment.count {
                        try Task.checkCancellation()
                        try ColorPlotRendering.drawLine(from: projected(normalized(segment[i - 1])), to: projected(normalized(segment[i])),
                            first: colors[cursor + i - 1], second: colors[cursor + i], width: block.style.lineWidth, context: context)
                    }
                }
            }
        }

    }
    #endif
}
