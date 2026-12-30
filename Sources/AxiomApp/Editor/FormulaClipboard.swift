import Foundation
import AxiomMath
import AxiomAutomation

enum FormulaClipboardFormat: String, CaseIterable, Sendable { case source, latex, mathML }

enum FormulaClipboard {
    /// A paste is an explicit edit. MathML is decoded by the same bounded,
    /// entity-free importer as CLI/MCP; TeX uses the one shared normalizer.
    static func importedSource(_ text: String, format: FormulaClipboardFormat? = nil,
                               knownFunctions: Set<String> = MathEngine.builtinFunctionNames,
                               customFunctions: Set<String> = []) throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixedMath = trimmed.range(of: #"^<[A-Za-z_][A-Za-z0-9_.-]*:math(?:\s|>)"#, options: .regularExpression) != nil
        let xml = format == .mathML || trimmed.hasPrefix("<math") || trimmed.hasPrefix("<?xml") || trimmed.hasPrefix("<!DOCTYPE") || prefixedMath
        if xml { return try MathMarkup.parseMathML(trimmed, knownFunctions: knownFunctions, customFunctions: customFunctions) }
        var body = text
        if trimmed.hasPrefix("$$"), trimmed.hasSuffix("$$"), trimmed.count >= 4 { body = String(trimmed.dropFirst(2).dropLast(2)) }
        else if trimmed.hasPrefix("$"), trimmed.hasSuffix("$"), trimmed.count >= 2 { body = String(trimmed.dropFirst().dropLast()) }
        else if (trimmed.hasPrefix("\\[") && trimmed.hasSuffix("\\]")) || (trimmed.hasPrefix("\\(") && trimmed.hasSuffix("\\)")) { body = String(trimmed.dropFirst(2).dropLast(2)) }
        // Syntax normalization does not evaluate, insert values or reinterpret
        // a function identifier using a different document's function table.
        return try MathParser.normalizedInput(body, customFunctions: customFunctions)
    }

    static func exported(_ source: String, format: FormulaClipboardFormat,
                         knownFunctions: Set<String> = MathEngine.builtinFunctionNames,
                         customFunctions: Set<String> = []) throws -> String {
        guard format != .source else { return source }
        let expression = try MathParser(knownFunctions: knownFunctions, customFunctions: customFunctions).parse(source)
        switch format {
        case .source: return source
        case .latex: return MathMarkup.latex(expression, customFunctions: customFunctions)
        case .mathML: return MathMarkup.mathML(expression, customFunctions: customFunctions)
        }
    }
}

#if os(macOS)
import AppKit
import UniformTypeIdentifiers

extension FormulaClipboard {
    static var xmlType: NSPasteboard.PasteboardType { NSPasteboard.PasteboardType(UTType.xml.identifier) }

    static var mathMLTypes: [NSPasteboard.PasteboardType] {
        // Resolve the system's MIME mapping rather than inventing an Apple
        // UTType symbol. Plain XML/text is also accepted after root validation.
        var identifiers = ["org.w3.mathml", "public.mathml", "application/mathml+xml"]
        if let type = UTType(mimeType: "application/mathml+xml") { identifiers.insert(type.identifier, at: 0) }
        var seen: Set<String> = []
        return identifiers.filter { seen.insert($0).inserted }.map { NSPasteboard.PasteboardType($0) }
    }

    @MainActor static func input(from pasteboard: NSPasteboard) -> (text: String, format: FormulaClipboardFormat?)? {
        for type in mathMLTypes {
            if let value = pasteboard.string(forType: type) { return (value, .mathML) }
            if let data = pasteboard.data(forType: type), let value = String(data: data, encoding: .utf8) { return (value, .mathML) }
        }
        if let value = pasteboard.string(forType: .string) { return (value, nil) }
        // XML-only content may use a namespace prefix, such as <m:math>.
        // The shared MathML parser validates the root and rejects entities at
        // the actual import step; a substring check cannot establish either.
        if let value = pasteboard.string(forType: xmlType) { return (value, .mathML) }
        if let data = pasteboard.data(forType: xmlType), let value = String(data: data, encoding: .utf8) { return (value, .mathML) }
        return nil
    }

    @MainActor static func write(_ source: String, to pasteboard: NSPasteboard, format: FormulaClipboardFormat = .source,
                                knownFunctions: Set<String>, customFunctions: Set<String> = []) throws {
        let value = try exported(source, format: format, knownFunctions: knownFunctions, customFunctions: customFunctions)
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
        if format == .mathML { for type in mathMLTypes { pasteboard.setString(value, forType: type) } }
    }
}
#endif
