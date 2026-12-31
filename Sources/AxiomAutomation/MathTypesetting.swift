import Foundation
import AxiomMath
import AxiomDocument

/// Preparation uses the same active functions, modules, variables and precision
/// settings as workspace evaluation. A failed context is preserved as an error;
/// a fresh parser must not reinterpret a function application as multiplication.
struct MathTypesettingContext {
    enum RenderedValue {
        case mathematical(MathValue)
        case decimal(String)
    }
    private let document: WorkspaceDocument
    private let mathModules: [any MathFunctionModule]
    private let parser: MathEngine?
    private let contextError: String?

    init(document: WorkspaceDocument, mathModules: [any MathFunctionModule] = []) {
        self.document = document
        self.mathModules = mathModules
        do {
            parser = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules, deferScalarDefinitions: true).0
            contextError = nil
        } catch {
            parser = nil
            contextError = error.localizedDescription
        }
    }

    func expression(_ source: String) throws -> MathExpression {
        guard let parser else { throw AutomationError.invalidArgument("Workspace formula context is unavailable: " + (contextError ?? "unknown error")) }
        // A declaration supplies its own signature even when its block is
        // disabled. Reserve syntax only; no placeholder function is installed.
        if let declaration = WorkspaceEvaluator.definition(MathBlock(source: source)), let parameters = declaration.parameters {
            let knownFunctions = parser.functionNames.union([declaration.name])
            let body = try MathParser(knownFunctions: knownFunctions, customFunctions: customFunctionNames(for: source)).parse(declaration.expression)
            let arguments = parameters.map(MathExpression.symbol)
            return .binary("=", .call(declaration.name, arguments), body)
        }
        return try parser.parse(source)
    }

    func customFunctionNames(for source: String) -> Set<String> {
        var names = parser?.customFunctionNames ?? []
        if let own = WorkspaceEvaluator.declaredFunctionName(in: source) { names.insert(own) }
        return names
    }

    func value(_ source: String) throws -> RenderedValue {
        var arguments: [String: JSONValue] = ["document": try .from(document), "expression": .string(source)]
        if document.mode == .professional, document.settings.precision > 15 {
            arguments["digits"] = .number(Double(document.settings.precision))
        }
        let result = try AutomationService(mathModules: mathModules).execute(.init(operation: "evaluate", arguments: arguments))
        if let decimal = result["decimal"].stringValue { return .decimal(decimal) }
        return .mathematical(try result["value"].decode(MathValue.self))
    }
}

#if os(macOS)
import CoreGraphics
import CoreText

/// A vector formula in a coordinate system whose y axis points upwards and whose
/// origin lies on the mathematical baseline. Core Text glyphs remain selectable
/// in PDF; rules, radicals and extensible delimiters are Core Graphics paths.
public struct MathFormulaLayout {
    public let width: CGFloat
    public let ascent: CGFloat
    public let descent: CGFloat
    public let minimumFontSize: CGFloat
    public var height: CGFloat { ascent + descent }
    fileprivate let drawing: MathFormulaDrawing

    fileprivate init(width: CGFloat, ascent: CGFloat, descent: CGFloat, minimumFontSize: CGFloat, drawing: MathFormulaDrawing) {
        self.width = width; self.ascent = ascent; self.descent = descent
        self.minimumFontSize = minimumFontSize; self.drawing = drawing
    }

    /// `pdfTaggedText` is opt-in because PDF marked-content operations are not
    /// valid on bitmap/window contexts. ActualText belongs to the exact visible
    /// text run; it preserves logical Unicode order without invisible copies.
    public func draw(in context: CGContext, atBaseline position: CGPoint, pdfTaggedText: Bool = false) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: position.x, y: position.y)
        switch drawing {
        case .text(let line, let actualText):
            MathTypesetting.drawTextLine(line, actualText: actualText, in: context, at: .zero, pdfTaggedText: pdfTaggedText)
        case .path(let path, let lineWidth):
            context.setStrokeColor(CGColor(gray: 0.12, alpha: 1))
            context.setLineWidth(lineWidth)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.addPath(path)
            context.strokePath()
        case .group(let placements):
            for placement in placements {
                context.saveGState()
                context.translateBy(x: placement.x, y: placement.y)
                context.scaleBy(x: placement.scale, y: placement.scale)
                placement.layout.draw(in: context, atBaseline: .zero, pdfTaggedText: pdfTaggedText)
                context.restoreGState()
            }
        }
    }

    public func scaled(by scale: CGFloat) throws -> MathFormulaLayout {
        guard scale.isFinite, scale > 0 else { throw AutomationError.invalidArgument("Formula scale must be finite and positive") }
        guard [width * scale, ascent * scale, descent * scale, minimumFontSize * scale].allSatisfy(\.isFinite) else {
            throw AutomationError.invalidArgument("Scaled formula dimensions exceed the rendering range")
        }
        return MathFormulaLayout(width: width * scale, ascent: ascent * scale, descent: descent * scale,
                                 minimumFontSize: minimumFontSize * scale,
                                 drawing: .group([.init(layout: self, x: 0, y: 0, scale: scale)]))
    }
}

fileprivate struct MathFormulaPlacement {
    let layout: MathFormulaLayout
    let x: CGFloat
    let y: CGFloat
    var scale: CGFloat = 1
}

fileprivate indirect enum MathFormulaDrawing {
    case text(CTLine, actualText: String?)
    case path(CGPath, CGFloat)
    case group([MathFormulaPlacement])
}

public enum MathTypesetting {
    public static func layout(_ expression: MathExpression, fontSize: CGFloat = 22, customFunctions: Set<String> = []) throws -> MathFormulaLayout {
        try validateSize(fontSize)
        return try NativeMathTypesetter(customFunctions: customFunctions).layout(expression, size: fontSize)
    }

    public static func layout(value: MathValue, fontSize: CGFloat = 22, precision: Int = 15) throws -> MathFormulaLayout {
        try validateSize(fontSize)
        return try NativeMathTypesetter().layout(value: value, size: fontSize, precision: precision)
    }

    /// PDF readers otherwise infer text order from glyph outlines. In fonts
    /// whose underscore sits below the baseline, that can move an underscore
    /// to a separate extracted line even though the visible CTLine is correct.
    /// ActualText describes this visible run in logical order. Keep each Span
    /// local to the related text rather than adding duplicate invisible text.
    /// https://developer.apple.com/documentation/coregraphics/cgpdfcontextbegintag(_:_:_:)
    /// https://pdfa.org/understanding-pdf-accessibility-techniques/
    static func drawTextLine(_ line: CTLine, actualText: String?, in context: CGContext, at position: CGPoint, pdfTaggedText: Bool) {
        let tagged = pdfTaggedText && actualText?.isEmpty == false
        if tagged, let actualText {
            let properties = [CGPDFTagProperty.actualText.rawValue as String: actualText] as CFDictionary
            CGPDFContextBeginTag(context, .span, properties)
        }
        context.textMatrix = .identity
        context.textPosition = position
        CTLineDraw(line, context)
        if tagged { CGPDFContextEndTag(context) }
    }

    static func text(_ source: String, fontSize: CGFloat, serif: Bool = true) -> MathFormulaLayout {
        let font: CTFont = serif
            ? CTFontCreateWithName("TimesNewRomanPSMT" as CFString, fontSize, nil)
            : CTFontCreateUIFontForLanguage(.system, fontSize, nil) ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: 0.12, alpha: 1)] as CFDictionary
        let attributed = CFAttributedStringCreate(nil, source as CFString, attributes)!
        return line(CTLineCreateWithAttributedString(attributed), fontSize: fontSize, actualText: source)
    }

    static func line(_ line: CTLine, fontSize: CGFloat, actualText: String? = nil) -> MathFormulaLayout {
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        // Include ink overhangs (for example italic or combining glyphs), while
        // keeping typographic advances so ordinary spaces retain their width.
        let ink = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
        let left = ink.isNull ? CGFloat(0) : max(0, -ink.minX)
        let right = ink.isNull ? width : max(width, ink.maxX)
        let glyph = MathFormulaLayout(width: max(0, right), ascent: max(ascent, ink.isNull ? 0 : ink.maxY),
                                      descent: max(descent, ink.isNull ? 0 : -ink.minY), minimumFontSize: fontSize, drawing: .text(line, actualText: actualText))
        if left == 0 { return glyph }
        return MathFormulaLayout(width: right + left, ascent: glyph.ascent, descent: glyph.descent, minimumFontSize: fontSize,
                                 drawing: .group([.init(layout: glyph, x: left, y: 0)]))
    }

    static func row(_ boxes: [MathFormulaLayout], gap: CGFloat = 0) -> MathFormulaLayout {
        var x: CGFloat = 0
        var placements: [MathFormulaPlacement] = []
        for (index, box) in boxes.enumerated() {
            if index > 0 { x += gap }
            placements.append(.init(layout: box, x: x, y: 0))
            x += box.width
        }
        return MathFormulaLayout(width: x, ascent: boxes.map(\.ascent).max() ?? 0, descent: boxes.map(\.descent).max() ?? 0,
                                 minimumFontSize: boxes.map(\.minimumFontSize).min() ?? 18, drawing: .group(placements))
    }

    private static func validateSize(_ size: CGFloat) throws {
        guard size.isFinite, (8...200).contains(size) else { throw AutomationError.invalidArgument("Formula font size must be 8...200 points") }
    }
}

private final class NativeMathTypesetter {
    private var remainingNodes = 20_000
    private let customFunctions: Set<String>
    init(customFunctions: Set<String> = []) { self.customFunctions = customFunctions }
    private func consume(_ depth: Int) throws {
        remainingNodes -= 1
        guard remainingNodes >= 0, depth <= 128 else { throw AutomationError.notSupported("Formula layout exceeds 20000 nodes or 128 nested levels") }
        if remainingNodes % 128 == 0 { try Task.checkCancellation() }
    }
    private func smaller(_ size: CGFloat, factor: CGFloat = 0.76) -> CGFloat { max(9, size * factor) }
    private func text(_ source: String, _ size: CGFloat) -> MathFormulaLayout { MathTypesetting.text(source, fontSize: size) }
    private func row(_ boxes: [MathFormulaLayout], gap: CGFloat = 0) -> MathFormulaLayout { MathTypesetting.row(boxes, gap: gap) }

    func layout(_ expression: MathExpression, size: CGFloat, depth: Int = 0) throws -> MathFormulaLayout {
        try consume(depth)
        let result: MathFormulaLayout
        switch expression {
        case .number(let number):
            if number.isInteger { result = text(number.description, size) }
            else { result = fraction(text(number.numerator.description, smaller(size, factor: 0.9)), text(number.denominator.description, smaller(size, factor: 0.9)), size: size) }
        case .real(let number): result = text(String(number), size)
        case .symbol(let name): result = symbol(name, size: size)
        case .unary(let op, let child):
            var box = try layout(child, size: size, depth: depth + 1)
            if case .binary = child { box = fenced(box, style: .parentheses, size: size) }
            if op == "!" || op == "%" { result = row([box, text(op, size)], gap: size * 0.06) }
            else { result = row([text(op == "-" ? "−" : op == "not" ? "¬" : op, size), box], gap: size * 0.06) }
        case .binary(let op, let left, let right):
            if op == "/" {
                let numerator = try layout(left, size: smaller(size, factor: 0.9), depth: depth + 1)
                let denominator = try layout(right, size: smaller(size, factor: 0.9), depth: depth + 1)
                result = fraction(numerator, denominator, size: size)
            } else if op == "^" {
                var base = try layout(left, size: size, depth: depth + 1)
                switch left { case .binary, .unary: base = fenced(base, style: .parentheses, size: size); default: break }
                let exponent = try layout(right, size: smaller(size), depth: depth + 1)
                result = scripted(base, script: exponent, superscript: true, size: size)
            } else {
                var lhs = try layout(left, size: size, depth: depth + 1)
                var rhs = try layout(right, size: size, depth: depth + 1)
                if grouping(left, relativeTo: op, right: false) { lhs = fenced(lhs, style: .parentheses, size: size) }
                if grouping(right, relativeTo: op, right: true) { rhs = fenced(rhs, style: .parentheses, size: size) }
                let symbols = ["*": "·", "-": "−", "<=": "≤", ">=": "≥", "!=": "≠", "and": "∧", "or": "∨"]
                result = row([lhs, text(symbols[op] ?? op, size), rhs], gap: size * 0.22)
            }
        case .call(let name, let arguments):
            if name == "builtin", let first = arguments.first, case .symbol(let standard) = first {
                result = try function(standard, arguments: Array(arguments.dropFirst()), size: size, depth: depth + 1, forceBuiltin: true)
            } else {
                result = try function(name, arguments: arguments, size: size, depth: depth + 1)
            }
        case .list(let values):
            result = fenced(try argumentList(values, size: size, depth: depth + 1), style: .square, size: size)
        case .piecewise(let branches, let otherwise):
            var rows: [[MathFormulaLayout]] = []
            for branch in branches {
                let value = try layout(branch.value, size: size, depth: depth + 1)
                let condition = try layout(branch.condition, size: smaller(size, factor: 0.86), depth: depth + 1)
                rows.append([value, row([text("if", smaller(size, factor: 0.86)), condition], gap: size * 0.2)])
            }
            if let otherwise { rows.append([try layout(otherwise, size: size, depth: depth + 1), text("otherwise", smaller(size, factor: 0.86))]) }
            guard !rows.isEmpty else { throw AutomationError.notSupported("An empty piecewise expression has no mathematical rows to render") }
            result = fenced(grid(rows, size: size, centered: false), style: .brace, size: size)
        }
        guard [result.width, result.ascent, result.descent].allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            throw AutomationError.notSupported("Formula layout dimensions are outside the rendering range")
        }
        return result
    }

    func layout(value: MathValue, size: CGFloat, precision: Int, depth: Int = 0) throws -> MathFormulaLayout {
        try consume(depth)
        switch value {
        case .exact(let number): return try layout(.number(number), size: size, depth: depth + 1)
        case .real: return text(WorkspaceEvaluator.display(value, precision: precision), size)
        case .regressionParameter: return text(WorkspaceEvaluator.display(value, precision: precision), size)
        case .complex(let number):
            if number.imaginary == 0 { return text(WorkspaceEvaluator.display(.real(number.real), precision: precision), size) }
            let coefficient = abs(number.imaginary) == 1 ? "" : WorkspaceEvaluator.display(.real(abs(number.imaginary)), precision: precision)
            let imaginary = text(coefficient + "i", size)
            if number.real == 0 { return number.imaginary < 0 ? row([text("−", size), imaginary]) : imaginary }
            let real = text(WorkspaceEvaluator.display(.real(number.real), precision: precision), size)
            return row([real, text(number.imaginary < 0 ? "−" : "+", size), imaginary], gap: size * 0.22)
        case .boolean(let boolean): return text(boolean ? "true" : "false", size)
        case .list(let values):
            var boxes: [MathFormulaLayout] = []
            for (index, value) in values.enumerated() {
                if index > 0 { boxes.append(text(", ", size)) }
                boxes.append(try layout(value: value, size: size, precision: precision, depth: depth + 1))
            }
            return fenced(row(boxes), style: .square, size: size)
        case .matrix(let matrix):
            var rows: [[MathFormulaLayout]] = []
            for values in matrix.values {
                var cells: [MathFormulaLayout] = []
                for value in values { cells.append(try layout(value: value, size: size, precision: precision, depth: depth + 1)) }
                rows.append(cells)
            }
            return fenced(grid(rows, size: size, centered: true), style: .square, size: size)
        case .point(let point):
            var boxes: [MathFormulaLayout] = []
            for (index, value) in point.coordinates.enumerated() {
                if index > 0 { boxes.append(text(", ", size)) }
                boxes.append(try layout(value: value, size: size, precision: precision, depth: depth + 1))
            }
            return fenced(row(boxes), style: .parentheses, size: size)
        case .spatial, .geometry, .color, .tone, .statisticalPlot, .regression, .distribution, .inferenceTest, .confidenceInterval:
            return text(value.description, size)
        }
    }

    private func function(_ name: String, arguments: [MathExpression], size: CGFloat, depth: Int, forceBuiltin: Bool = false) throws -> MathFormulaLayout {
        if !forceBuiltin, customFunctions.contains(name), name != "point" {
            let values = try argumentList(arguments, size: size, depth: depth)
            return row([symbol(name, size: size), fenced(values, style: .parentheses, size: size)], gap: size * 0.08)
        }
        if name == "point", arguments.count == 2 || arguments.count == 3 {
            return fenced(try argumentList(arguments, size: size, depth: depth), style: .parentheses, size: size)
        }
        if (name == "sqrt" || name == "cbrt"), arguments.count == 1 {
            let body = try layout(arguments[0], size: size, depth: depth)
            return radical(body, index: name == "cbrt" ? text("3", smaller(size)) : nil, size: size)
        }
        if (name == "root" || name == "nthroot"), arguments.count == 2 {
            let body = try layout(arguments[0], size: size, depth: depth)
            let index = try layout(arguments[1], size: smaller(size), depth: depth)
            return radical(body, index: index, size: size)
        }
        if name == "abs", arguments.count == 1 {
            return fenced(try layout(arguments[0], size: size, depth: depth), style: .absolute, size: size)
        }
        if name == "log", arguments.count == 2 {
            let base = try layout(arguments[1], size: smaller(size), depth: depth)
            let name = scripted(text("log", size), script: base, superscript: false, size: size)
            let argument = fenced(try layout(arguments[0], size: size, depth: depth), style: .parentheses, size: size)
            return row([name, argument], gap: size * 0.12)
        }
        if name == "matrix", arguments.count == 1, case .list(let rawRows) = arguments[0] {
            var rows: [[MathFormulaLayout]] = []
            var columnCount: Int?
            for rawRow in rawRows {
                guard case .list(let entries) = rawRow, !entries.isEmpty else { throw AutomationError.notSupported("Matrix notation requires nonempty rectangular rows") }
                guard columnCount == nil || columnCount == entries.count else { throw AutomationError.notSupported("Matrix rows have unequal lengths") }
                columnCount = entries.count
                rows.append(try entries.map { try layout($0, size: size, depth: depth) })
            }
            guard !rows.isEmpty else { throw AutomationError.notSupported("An empty matrix cannot be typeset as a rectangular array") }
            return fenced(grid(rows, size: size, centered: true), style: .square, size: size)
        }
        let displayedArguments = forceBuiltin ? [MathExpression.symbol(name)] + arguments : arguments
        let values = try argumentList(displayedArguments, size: size, depth: depth)
        return row([symbol(forceBuiltin ? "builtin" : name, size: size), fenced(values, style: .parentheses, size: size)], gap: size * 0.08)
    }

    private func argumentList(_ arguments: [MathExpression], size: CGFloat, depth: Int) throws -> MathFormulaLayout {
        var boxes: [MathFormulaLayout] = []
        for (index, argument) in arguments.enumerated() {
            if index > 0 { boxes.append(text(", ", size)) }
            boxes.append(try layout(argument, size: size, depth: depth))
        }
        return row(boxes)
    }

    private func symbol(_ name: String, size: CGFloat) -> MathFormulaLayout {
        if let divider = name.lastIndex(of: "_"), divider != name.startIndex, name.index(after: divider) != name.endIndex {
            let base = symbol(String(name[..<divider]), size: size)
            let subscriptText = String(name[name.index(after: divider)...])
            return scripted(base, script: text(subscriptText, smaller(size)), superscript: false, size: size)
        }
        let greek: [String: String] = ["alpha":"α", "beta":"β", "gamma":"γ", "delta":"δ", "epsilon":"ε", "zeta":"ζ", "eta":"η", "theta":"θ", "iota":"ι", "kappa":"κ", "lambda":"λ", "mu":"μ", "nu":"ν", "xi":"ξ", "omicron":"ο", "pi":"π", "rho":"ρ", "sigma":"σ", "tau":"τ", "upsilon":"υ", "phi":"φ", "chi":"χ", "psi":"ψ", "omega":"ω", "Gamma":"Γ", "Delta":"Δ", "Theta":"Θ", "Lambda":"Λ", "Xi":"Ξ", "Pi":"Π", "Sigma":"Σ", "Upsilon":"Υ", "Phi":"Φ", "Psi":"Ψ", "Omega":"Ω", "inf":"∞"]
        return text(greek[name] ?? name, size)
    }

    private func fraction(_ numerator: MathFormulaLayout, _ denominator: MathFormulaLayout, size: CGFloat) -> MathFormulaLayout {
        let padding = size * 0.18, gap = size * 0.16, ruleWidth = max(0.8, size * 0.045), axis = size * 0.24
        let width = max(numerator.width, denominator.width) + 2 * padding
        let numeratorY = axis + ruleWidth / 2 + gap + numerator.descent
        let denominatorY = axis - ruleWidth / 2 - gap - denominator.ascent
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: axis)); path.addLine(to: CGPoint(x: width, y: axis))
        let rule = MathFormulaLayout(width: width, ascent: axis + ruleWidth / 2, descent: 0,
                                     minimumFontSize: size, drawing: .path(path, ruleWidth))
        let placements: [MathFormulaPlacement] = [
            .init(layout: numerator, x: (width - numerator.width) / 2, y: numeratorY),
            .init(layout: rule, x: 0, y: 0),
            .init(layout: denominator, x: (width - denominator.width) / 2, y: denominatorY)
        ]
        return MathFormulaLayout(width: width, ascent: numeratorY + numerator.ascent, descent: max(0, denominator.descent - denominatorY),
                                 minimumFontSize: min(numerator.minimumFontSize, denominator.minimumFontSize), drawing: .group(placements))
    }

    private func scripted(_ base: MathFormulaLayout, script: MathFormulaLayout, superscript: Bool, size: CGFloat) -> MathFormulaLayout {
        let x = base.width + size * 0.05
        let y: CGFloat = superscript
            ? max(size * 0.5, base.ascent - size * 0.24) + script.descent
            : -max(size * 0.25, base.descent + script.ascent * 0.35)
        return MathFormulaLayout(width: x + script.width, ascent: max(base.ascent, y + script.ascent),
                                 descent: max(base.descent, script.descent - y), minimumFontSize: min(base.minimumFontSize, script.minimumFontSize),
                                 drawing: .group([.init(layout: base, x: 0, y: 0), .init(layout: script, x: x, y: y)]))
    }

    private func radical(_ body: MathFormulaLayout, index: MathFormulaLayout?, size: CGFloat) -> MathFormulaLayout {
        let stroke = max(0.8, size * 0.045), clearance = size * 0.13
        let leftInset = max(size * 0.12, (index?.width ?? 0) - size * 0.2)
        let rootWidth = size * 0.63, bodyX = leftInset + rootWidth
        let top = max(size * 0.8, body.ascent) + clearance
        let bottom = -body.descent - clearance
        let path = CGMutablePath()
        path.move(to: CGPoint(x: leftInset, y: size * 0.17))
        path.addLine(to: CGPoint(x: leftInset + rootWidth * 0.2, y: size * 0.29))
        path.addLine(to: CGPoint(x: leftInset + rootWidth * 0.43, y: bottom))
        path.addLine(to: CGPoint(x: leftInset + rootWidth * 0.76, y: top))
        path.addLine(to: CGPoint(x: bodyX + body.width + clearance, y: top))
        let shape = MathFormulaLayout(width: bodyX + body.width + clearance, ascent: top + stroke / 2, descent: -bottom + stroke / 2,
                                      minimumFontSize: size, drawing: .path(path, stroke))
        var placements: [MathFormulaPlacement] = [.init(layout: shape, x: 0, y: 0), .init(layout: body, x: bodyX, y: 0)]
        var ascent = shape.ascent
        if let index {
            let indexY = max(size * 0.5, top * 0.55)
            placements.append(.init(layout: index, x: 0, y: indexY))
            ascent = max(ascent, indexY + index.ascent)
        }
        return MathFormulaLayout(width: shape.width, ascent: ascent, descent: shape.descent,
                                 minimumFontSize: min(body.minimumFontSize, index?.minimumFontSize ?? size), drawing: .group(placements))
    }

    private func grid(_ rows: [[MathFormulaLayout]], size: CGFloat, centered: Bool) -> MathFormulaLayout {
        let count = rows.first?.count ?? 0
        var widths = Array(repeating: CGFloat(0), count: count)
        var ascents: [CGFloat] = [], descents: [CGFloat] = []
        for row in rows {
            for column in 0..<count { widths[column] = max(widths[column], row[column].width) }
            ascents.append(row.map(\.ascent).max() ?? 0)
            descents.append(row.map(\.descent).max() ?? 0)
        }
        let rowGap = size * 0.38, columnGap = size * 0.65
        let height = ascents.reduce(0, +) + descents.reduce(0, +) + CGFloat(max(0, rows.count - 1)) * rowGap
        let top = height / 2 + size * 0.24
        var y = top, placements: [MathFormulaPlacement] = []
        for row in rows.indices {
            let baseline = y - ascents[row]
            var x: CGFloat = 0
            for column in 0..<count {
                let box = rows[row][column]
                placements.append(.init(layout: box, x: x + (centered ? (widths[column] - box.width) / 2 : 0), y: baseline))
                x += widths[column] + columnGap
            }
            y = baseline - descents[row] - rowGap
        }
        let width = widths.reduce(0, +) + CGFloat(max(0, count - 1)) * columnGap
        let smallest = rows.flatMap { $0 }.map(\.minimumFontSize).min() ?? size
        return MathFormulaLayout(width: width, ascent: max(0, top), descent: max(0, height - top), minimumFontSize: smallest, drawing: .group(placements))
    }

    private enum Fence: Equatable { case parentheses, square, absolute, brace }
    private func fenced(_ child: MathFormulaLayout, style: Fence, size: CGFloat) -> MathFormulaLayout {
        let stroke = max(0.8, size * 0.045), gap = size * 0.12
        let top = max(child.ascent + gap, size * 0.76), bottom = -max(child.descent + gap, size * 0.2)
        let width = style == .absolute ? size * 0.13 : size * 0.34
        let path = CGMutablePath()
        func delimiter(at x: CGFloat, left: Bool) {
            let outer = x + (left ? stroke / 2 : width - stroke / 2)
            let inner = x + (left ? width - stroke / 2 : stroke / 2)
            switch style {
            case .square:
                path.move(to: CGPoint(x: inner, y: top)); path.addLine(to: CGPoint(x: outer, y: top))
                path.addLine(to: CGPoint(x: outer, y: bottom)); path.addLine(to: CGPoint(x: inner, y: bottom))
            case .absolute:
                path.move(to: CGPoint(x: x + width / 2, y: top)); path.addLine(to: CGPoint(x: x + width / 2, y: bottom))
            case .parentheses:
                path.move(to: CGPoint(x: inner, y: top))
                path.addCurve(to: CGPoint(x: inner, y: bottom), control1: CGPoint(x: outer, y: top - (top - bottom) * 0.18), control2: CGPoint(x: outer, y: bottom + (top - bottom) * 0.18))
            case .brace:
                let mid = (top + bottom) / 2, spine = x + width * 0.55, extent = top - bottom
                path.move(to: CGPoint(x: inner, y: top))
                path.addCurve(to: CGPoint(x: spine, y: mid + extent * 0.2), control1: CGPoint(x: spine, y: top), control2: CGPoint(x: spine, y: top - extent * 0.1))
                path.addCurve(to: CGPoint(x: outer, y: mid), control1: CGPoint(x: spine, y: mid + extent * 0.05), control2: CGPoint(x: outer, y: mid))
                path.addCurve(to: CGPoint(x: spine, y: mid - extent * 0.2), control1: CGPoint(x: outer, y: mid), control2: CGPoint(x: spine, y: mid - extent * 0.05))
                path.addCurve(to: CGPoint(x: inner, y: bottom), control1: CGPoint(x: spine, y: bottom + extent * 0.1), control2: CGPoint(x: spine, y: bottom))
            }
        }
        delimiter(at: 0, left: true)
        let childX = width + gap
        let totalWidth: CGFloat
        if style == .brace { totalWidth = childX + child.width }
        else { delimiter(at: childX + child.width + gap, left: false); totalWidth = childX + child.width + gap + width }
        let shape = MathFormulaLayout(width: totalWidth, ascent: top + stroke / 2, descent: -bottom + stroke / 2, minimumFontSize: size, drawing: .path(path, stroke))
        return MathFormulaLayout(width: totalWidth, ascent: shape.ascent, descent: shape.descent, minimumFontSize: child.minimumFontSize,
                                 drawing: .group([.init(layout: shape, x: 0, y: 0), .init(layout: child, x: childX, y: 0)]))
    }

    private func grouping(_ expression: MathExpression, relativeTo parent: String, right: Bool) -> Bool {
        guard case .binary(let operation, _, _) = expression else { return false }
        let precedence = ["or":0, "and":1, "=":2, "!=":2, "<":2, ">":2, "<=":2, ">=":2, "+":3, "-":3, "*":4, "/":4, "^":5]
        let child = precedence[operation] ?? 0, parentLevel = precedence[parent] ?? 0
        return child < parentLevel || (child == 2 && parentLevel == 2) || (right && child == parentLevel && ["-", "/"].contains(parent))
    }
}
#endif
