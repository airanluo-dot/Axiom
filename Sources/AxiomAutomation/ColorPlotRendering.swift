import Foundation
import AxiomMath
import AxiomPlot
import AxiomDocument
#if os(macOS)
import CoreGraphics
#endif

struct PlotRGBA: Sendable {
    let red: Double, green: Double, blue: Double, alpha: Double
    init(_ color: MathColor, opacity: Double) { red = color.red; green = color.green; blue = color.blue; alpha = opacity }
    init(red: Double, green: Double, blue: Double, alpha: Double) {
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }
    var css: String { "rgb(\(red * 255),\(green * 255),\(blue * 255))" }
    func interpolated(to other: PlotRGBA, fraction: Double) -> PlotRGBA {
        let t = min(1, max(0, fraction))
        return .init(red: red * (1 - t) + other.red * t,
                     green: green * (1 - t) + other.green * t,
                     blue: blue * (1 - t) + other.blue * t,
                     alpha: alpha * (1 - t) + other.alpha * t)
    }
    #if os(macOS)
    func cgColor(multiplier: Double = 1, brightness: Double = 1) -> CGColor {
        CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                components: [red * brightness, green * brightness, blue * brightness, alpha * multiplier])!
    }
    #endif
}

struct ColoredPlotLine: Sendable {
    let start: Point2D, end: Point2D
    let first: PlotRGBA, second: PlotRGBA
    let pathID: Int
}
struct ColoredPlotDot: Sendable { let point: Point2D; let color: PlotRGBA }
struct ColoredPlotPolygon: Sendable { let points: [Point2D]; let color: PlotRGBA; let opacityScale: Double }
struct ColoredPlotScene2D: Sendable {
    let lines: [ColoredPlotLine]
    let dots: [ColoredPlotDot]
    let polygons: [ColoredPlotPolygon]
    let strictBoundary: Bool
    let diagnostics: [String]
}

enum ColorPlotRendering {
    static func scene(expression: String, document: WorkspaceDocument, bounds: PlotBounds2D, style: BlockStyle,
                      mathModules: [any MathFunctionModule], primitiveMode: Bool = false,
                      statisticalConfiguration: StatisticalPlotConfiguration? = nil,
                      prepared: WorkspacePlotPreparation? = nil) throws -> ColoredPlotScene2D {
        try bounds.validate()
        let preparation = try prepared ?? WorkspaceStatisticalPlotter.prepare(source: expression, document: document, mathModules: mathModules)
        let relation = WorkspacePlotter.relation(expression)
        let inequality = relation.map { ["<", "<=", ">", ">="].contains($0.op) } ?? false
        var inputs: [(Curve2D, [[Point2D]], ResolvedPlotSeriesMemberColors, Double)] = []
        var diagnostics: [String] = []
        let primitive = preparation.statisticalPlan != nil ? false : primitiveMode ? true :
            try WorkspacePrimitivePlotter.matches(source: expression, document: document, mathModules: mathModules, preparedEngine: preparation.engine)
        if let plan = preparation.statisticalPlan {
            let options = try StatisticalPlotOptions(configuration: statisticalConfiguration)
            let family = WorkspaceStatisticalPlotter.regionSeries(try WorkspaceStatisticalPlotter.series2D(plan: plan, options: options))
            let mapping = try PlotSeriesColorResolver.resolve(series: family, style: style, document: document, mathModules: mathModules, preparedEngine: preparation.engine)
            diagnostics += family.diagnostics + mapping.diagnostics
            for (member, palette) in zip(family.members, mapping.members) {
                diagnostics += member.diagnostics + palette.diagnostics
                if let error = member.componentError { diagnostics.append("Component \(member.path): " + error.message) }
                if let region = member.geometry, !palette.hiddenByColor {
                    diagnostics += region.warnings
                    inputs.append((region.boundary, region.polygons, palette, 1))
                }
            }
        } else if primitive {
            let result = try WorkspacePrimitivePlotter.evaluate(source: expression, document: document, dimension: 2, bounds2D: bounds, mathModules: mathModules, preparedEngine: preparation.engine)
            let mapping = try PlotSeriesColorResolver.resolve(series: result.series, style: style, document: document, mathModules: mathModules, preparedEngine: preparation.engine)
            diagnostics += result.series.diagnostics + mapping.diagnostics
            for (member, palette) in zip(result.series.members, mapping.members) {
                diagnostics += member.diagnostics + palette.diagnostics
                if let error = member.componentError { diagnostics.append("Component \(member.path): " + error.message) }
                if let geometry = member.geometry, !palette.hiddenByColor {
                    let layout = try PrimitivePlotLayout(geometry)
                    diagnostics += geometry.warnings
                    if let curve = layout.curve2D { inputs.append((curve, layout.polygons2D, palette, 1)) }
                }
            }
        } else if inequality {
            let family = try WorkspacePlotter.regionSeries2D(source: expression, document: document, bounds: bounds, mathModules: mathModules, preparedEngine: preparation.engine)
            let mapping = try PlotSeriesColorResolver.resolve(series: family, style: style, document: document, mathModules: mathModules, preparedEngine: preparation.engine)
            diagnostics += family.diagnostics + mapping.diagnostics
            for (member, palette) in zip(family.members, mapping.members) {
                diagnostics += member.diagnostics + palette.diagnostics
                if let error = member.componentError { diagnostics.append("Component \(member.path): " + error.message) }
                if let region = member.geometry, !palette.hiddenByColor {
                    diagnostics += region.warnings
                    inputs.append((region.boundary, region.polygons, palette, 0.18))
                }
            }
        } else {
            let family = try WorkspacePlotter.curveSeries2D(source: expression, document: document, bounds: bounds, samples: 256, mathModules: mathModules, preparedEngine: preparation.engine)
            let mapping = try PlotSeriesColorResolver.resolve(series: family, style: style, document: document, mathModules: mathModules, preparedEngine: preparation.engine)
            diagnostics += family.diagnostics + mapping.diagnostics
            for (member, palette) in zip(family.members, mapping.members) {
                diagnostics += member.diagnostics + palette.diagnostics
                if let error = member.componentError { diagnostics.append("Component \(member.path): " + error.message) }
                if let curve = member.geometry, !palette.hiddenByColor {
                    diagnostics += curve.warnings
                    inputs.append((curve, [], palette, 0.18))
                }
            }
        }
        var lines: [ColoredPlotLine] = [], dots: [ColoredPlotDot] = [], fills: [ColoredPlotPolygon] = []
        var pathID = 0
        for (curve, polygons, palette, fillOpacity) in inputs {
            let colors = zip(palette.colors, palette.opacities).map { PlotRGBA($0.0, opacity: $0.1) }
            let pointCount = curve.segments.reduce(0) { $0 + $1.count }
            guard colors.count == pointCount + polygons.count else { throw PlotError.invalidArgument("Series colors do not match retained geometry") }
            var cursor = 0
            for segment in curve.segments {
                pathID += 1
                defer { cursor += segment.count }
                guard let first = segment.first else { continue }
                if segment.allSatisfy({ $0 == first }) {
                    // A collapsed whisker stays a line in the mathematical
                    // geometry; only original single-vertex marks are dots.
                    if preparation.statisticalPlan != nil && segment.count > 1 { continue }
                    if (bounds.xMin...bounds.xMax).contains(first.x), (bounds.yMin...bounds.yMax).contains(first.y) {
                        for index in segment.indices { dots.append(.init(point: first, color: colors[cursor + index])) }
                    }
                    continue
                }
                for index in 1..<segment.count {
                    try Task.checkCancellation()
                    let a = segment[index - 1], b = segment[index]
                    guard let kept = try PlotRendering.clipSegment(from: a, to: b, bounds: bounds), kept.start != kept.end else { pathID += 1; continue }
                    let ca = colors[cursor + index - 1], cb = colors[cursor + index]
                    lines.append(.init(start: kept.start, end: kept.end,
                        first: ca.interpolated(to: cb, fraction: kept.startFraction),
                        second: ca.interpolated(to: cb, fraction: kept.endFraction), pathID: pathID))
                }
            }
            for (index, polygon) in polygons.enumerated() {
                let clipped = try PlotRendering.clipPolygon(polygon, bounds: bounds)
                if !clipped.isEmpty { fills.append(.init(points: clipped, color: colors[pointCount + index], opacityScale: fillOpacity)) }
            }
        }
        return .init(lines: lines, dots: dots, polygons: fills,
            strictBoundary: relation?.op == "<" || relation?.op == ">", diagnostics: diagnostics)
    }

    static func svg(expression: String, document: WorkspaceDocument, bounds: PlotBounds2D,
                    width: Int, height: Int, style: BlockStyle, mathModules: [any MathFunctionModule], primitiveMode: Bool = false,
                    statisticalConfiguration: StatisticalPlotConfiguration? = nil,
                    prepared: WorkspacePlotPreparation? = nil) throws -> String {
        guard (100...16_384).contains(width), (100...16_384).contains(height) else { throw AutomationError.invalidArgument("Export dimensions must be 100...16384 pixels") }
        let scene = try scene(expression: expression, document: document, bounds: bounds, style: style, mathModules: mathModules, primitiveMode: primitiveMode, statisticalConfiguration: statisticalConfiguration, prepared: prepared)
        let w = Double(width), h = Double(height)
        func mapped(_ point: Point2D) throws -> Point2D {
            let n = try PlotRendering.normalized(point, bounds: bounds)
            return .init(x: n.x * w, y: (1 - n.y) * h)
        }
        func position(_ point: Point2D) throws -> String { let p = try mapped(point); return "\(p.x),\(p.y)" }
        var definitions = "<clipPath id=\"color-viewport\"><rect width=\"\(width)\" height=\"\(height)\"/></clipPath>"
        var content = "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>"
        if bounds.xMin <= 0, bounds.xMax >= 0 {
            let x = try mapped(.init(x: 0, y: bounds.yMin)).x
            content += "<line x1=\"\(x)\" y1=\"0\" x2=\"\(x)\" y2=\"\(h)\" stroke=\"#8e8e93\"/>"
        }
        if bounds.yMin <= 0, bounds.yMax >= 0 {
            let y = try mapped(.init(x: bounds.xMin, y: 0)).y
            content += "<line x1=\"0\" y1=\"\(y)\" x2=\"\(w)\" y2=\"\(y)\" stroke=\"#8e8e93\"/>"
        }
        for polygon in scene.polygons {
            content += "<polygon points=\"" + (try polygon.points.map(position)).joined(separator: " ") + "\" fill=\"\(polygon.color.css)\" fill-opacity=\"\(polygon.color.alpha * polygon.opacityScale)\"/>"
        }
        var previous: Point2D?, previousPath: Int?, phase = 0.0
        for (index, line) in scene.lines.enumerated() {
            try Task.checkCancellation()
            let a = try mapped(line.start), b = try mapped(line.end)
            if previous != line.start || previousPath != line.pathID { phase = 0 }
            let id = "color-edge-\(index)"
            definitions += "<linearGradient id=\"\(id)\" gradientUnits=\"userSpaceOnUse\" x1=\"\(a.x)\" y1=\"\(a.y)\" x2=\"\(b.x)\" y2=\"\(b.y)\" color-interpolation=\"sRGB\"><stop offset=\"0\" stop-color=\"\(line.first.css)\" stop-opacity=\"\(line.first.alpha)\"/><stop offset=\"1\" stop-color=\"\(line.second.css)\" stop-opacity=\"\(line.second.alpha)\"/></linearGradient>"
            let dash = scene.strictBoundary ? " stroke-dasharray=\"7 5\" stroke-dashoffset=\"\(-phase)\"" : ""
            content += "<line x1=\"\(a.x)\" y1=\"\(a.y)\" x2=\"\(b.x)\" y2=\"\(b.y)\" stroke=\"url(#\(id))\" stroke-width=\"\(style.lineWidth)\" stroke-linecap=\"round\"\(dash)/>"
            phase = (phase + hypot(b.x - a.x, b.y - a.y)).truncatingRemainder(dividingBy: 12)
            previous = line.end; previousPath = line.pathID
        }
        for dot in scene.dots {
            let p = try mapped(dot.point)
            content += "<circle cx=\"\(p.x)\" cy=\"\(p.y)\" r=\"\(max(3, style.lineWidth * 1.8))\" fill=\"\(dot.color.css)\" fill-opacity=\"\(dot.color.alpha)\"/>"
        }
        let description = "Axiom color formula: \(style.colorExpression ?? ""). Colors evaluated at original sampled coordinates and available original t, theta/r or u/v parameters, then linearly interpolated along clipped source edges; polygon fills sample their centers without invented parameters. " + scene.diagnostics.joined(separator: " ")
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(width)\" height=\"\(height)\" viewBox=\"0 0 \(width) \(height)\" role=\"img\"><title>\(MathMarkup.escapeXML(expression))</title><desc>\(MathMarkup.escapeXML(description))</desc><defs>\(definitions)</defs><g clip-path=\"url(#color-viewport)\">\(content)</g></svg>"
    }

    #if os(macOS)
    static func draw2D(expression: String, document: WorkspaceDocument, bounds: PlotBounds2D, style: BlockStyle,
                       context: CGContext, frame: CGRect, mathModules: [any MathFunctionModule], primitiveMode: Bool = false,
                       statisticalConfiguration: StatisticalPlotConfiguration? = nil, preparedEngine: MathEngine) throws {
        let prepared = try WorkspaceStatisticalPlotter.prepare(source: expression, document: document,
                                                              mathModules: mathModules, preparedEngine: preparedEngine)
        let scene = try scene(expression: expression, document: document, bounds: bounds, style: style, mathModules: mathModules, primitiveMode: primitiveMode, statisticalConfiguration: statisticalConfiguration, prepared: prepared)
        func mapped(_ point: Point2D) throws -> CGPoint {
            let n = try PlotRendering.normalized(point, bounds: bounds)
            return CGPoint(x: frame.minX + n.x * frame.width, y: frame.minY + n.y * frame.height)
        }
        context.saveGState(); defer { context.restoreGState() }; context.clip(to: frame)
        for polygon in scene.polygons {
            context.setFillColor(polygon.color.cgColor(multiplier: polygon.opacityScale))
            context.addLines(between: try polygon.points.map(mapped)); context.closePath(); context.fillPath()
        }
        var previous: Point2D?, previousPath: Int?, phase = 0.0
        for line in scene.lines {
            try Task.checkCancellation()
            let a = try mapped(line.start), b = try mapped(line.end)
            if previous != line.start || previousPath != line.pathID { phase = 0 }
            context.saveGState()
            context.setLineWidth(style.lineWidth); context.setLineCap(.round)
            if scene.strictBoundary { context.setLineDash(phase: phase, lengths: [7, 5]) }
            context.move(to: a); context.addLine(to: b); context.replacePathWithStrokedPath(); context.clip()
            let colors = [line.first.cgColor(), line.second.cgColor()] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) else {
                context.restoreGState(); throw AutomationError.notSupported("Cannot create native color gradient")
            }
            context.drawLinearGradient(gradient, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
            phase = (phase + hypot(b.x - a.x, b.y - a.y)).truncatingRemainder(dividingBy: 12)
            previous = line.end; previousPath = line.pathID
        }
        for dot in scene.dots {
            let p = try mapped(dot.point), radius = max(3, style.lineWidth * 1.8)
            context.setFillColor(dot.color.cgColor())
            context.fillEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius))
        }
    }

    /// Three axial ramps equal the triangle's barycentric color interpolation.
    /// The isolated transparency layer prevents additive mixing with the page.
    static func drawTriangle(_ points: [CGPoint], colors: [PlotRGBA], brightness: Double, context: CGContext) throws {
        guard points.count == 3, colors.count == 3 else { throw AutomationError.invalidArgument("A colored triangle requires three vertices and colors") }
        let cross = (points[1].x - points[0].x) * (points[2].y - points[0].y) - (points[1].y - points[0].y) * (points[2].x - points[0].x)
        if cross == 0 { return }
        context.saveGState(); defer { context.restoreGState() }
        context.addLines(between: points); context.closePath(); context.clip()
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setBlendMode(.plusLighter)
        for i in 0..<3 {
            let vertex = points[i], a = points[(i + 1) % 3], b = points[(i + 2) % 3]
            let dx = b.x - a.x, dy = b.y - a.y, denominator = dx * dx + dy * dy
            guard denominator > 0 else { continue }
            let t = ((vertex.x - a.x) * dx + (vertex.y - a.y) * dy) / denominator
            let foot = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
            let clear = PlotRGBA(red: 0, green: 0, blue: 0, alpha: 0).cgColor()
            let stops = [colors[i].cgColor(brightness: brightness), clear] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops, locations: [0, 1]) else {
                context.endTransparencyLayer(); throw AutomationError.notSupported("Cannot create native surface color interpolation")
            }
            context.drawLinearGradient(gradient, start: vertex, end: foot, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        context.setBlendMode(.normal)
        context.endTransparencyLayer()
    }

    static func drawLine(from start: CGPoint, to end: CGPoint, first: PlotRGBA, second: PlotRGBA,
                         width: Double, context: CGContext) throws {
        if start == end { return }
        context.saveGState(); defer { context.restoreGState() }
        context.setLineWidth(width); context.setLineCap(.round)
        context.move(to: start); context.addLine(to: end); context.replacePathWithStrokedPath(); context.clip()
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                colors: [first.cgColor(), second.cgColor()] as CFArray, locations: [0, 1]) else {
            throw AutomationError.notSupported("Cannot create native spatial curve color gradient")
        }
        context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    #endif
}
