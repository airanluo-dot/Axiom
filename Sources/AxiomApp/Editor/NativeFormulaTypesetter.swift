#if os(macOS)
import AppKit
import CoreText
import AxiomMath
import AxiomAutomation
import SwiftMath

/// The shared AST supplies mathematical semantics. SwiftMath supplies TeX
/// layout and Core Text drawing only; its parser is never a calculation engine.
@MainActor enum NativeFormulaTypesetter {
    static let backend = "SwiftMath 1.8.1"

    enum RenderingError: Error, LocalizedError {
        case unavailableFont, emptyImage
        var errorDescription: String? {
            switch self {
            case .unavailableFont: return "无法载入公式排版字体。"
            case .emptyImage: return "公式无法排版；原始表达式仍已保留。"
            }
        }
    }

    static func image(_ expression: MathExpression, fontSize: CGFloat,
                      textColor: NSColor, inline: Bool = false, customFunctions: Set<String> = []) throws -> NSImage {
        // Copy the cached font before setting the Unicode fallback so that
        // rendering one size cannot change another formula's font instance.
        guard let font = MTFontManager.manager.latinModernFont(withSize: fontSize)?.copy(withSize: fontSize) else {
            throw RenderingError.unavailableFont
        }
        let systemFont = NSFont.systemFont(ofSize: fontSize)
        font.fallbackFont = CTFontCreateWithName(systemFont.fontName as CFString, fontSize, nil)
        MTLayoutConventions.current = .tex
        let renderer = MTMathImage(latex: MathMarkup.latex(expression, customFunctions: customFunctions, purpose: .presentation), fontSize: fontSize,
                                   textColor: textColor, labelMode: inline ? .text : .display,
                                   textAlignment: .left)
        renderer.font = font
        renderer.contentInsets = NSEdgeInsets(top: 2, left: 2, bottom: 2, right: 2)
        let (error, image) = renderer.asImage()
        if let error { throw error }
        guard let image, image.size.width > 0, image.size.height > 0 else { throw RenderingError.emptyImage }
        image.accessibilityDescription = "公式 \(expression.description)"
        return image
    }
}
#endif
