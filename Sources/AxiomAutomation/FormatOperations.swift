import Foundation
import AxiomMath
import AxiomDocument
import AxiomPlot

extension AutomationService {
    func importOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        func optionalString(_ key: String) throws -> String? { a[key] == nil ? nil : try a.string(key) }
        let path = try optionalString("path"), suppliedText = try optionalString("text")
        guard path == nil || suppliedText == nil else { throw AutomationError.invalidArgument("Choose one import source: path or text") }
        let format = try a.string("format", default: path.map { URL(fileURLWithPath: $0).pathExtension.lowercased() } ?? "markdown").lowercased()
        let data: Data
        if let suppliedText { data = Data(suppliedText.utf8) }
        else if let path { data = try Data(contentsOf: resolvedURL(path)) }
        else { throw AutomationError.invalidArgument("import requires text or path") }
        let title = try a.string("title", default: path.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent } ?? "Imported")
        var document = WorkspaceDocument(title: title)
        let text = String(data: data, encoding: .utf8)
        let builtins: Set<String> = ["axiom", "json", "axiomplugin", "csv", "tsv", "md", "markdown", "tex", "latex", "mathml", "mml", "xml", "png", "jpg", "jpeg", "tiff", "pdf", "svg"]
        let selectedImporter: (any DataImporterModule)?
        if let identifier = try optionalString("importer") {
            guard let module = importers[identifier] else { throw AutomationError.invalidArgument("Unknown data importer: \(identifier)") }
            selectedImporter = module
        } else if !builtins.contains(format) {
            let candidates = importers.values.filter { $0.supportedExtensions.map { $0.lowercased() }.contains(format) }
            guard candidates.count <= 1 else { throw AutomationError.invalidArgument("Multiple importers support this format; select an importer identifier explicitly") }
            selectedImporter = candidates.first
        } else { selectedImporter = nil }
        if let selectedImporter { document = try selectedImporter.importData(data).decode(WorkspaceDocument.self).validated() }
        else {
        switch format {
        case "axiom", "json", "axiomplugin":
            let parsedJSON = try? JSONDecoder().decode(JSONValue.self, from: data)
            let isManifest = format == "axiomplugin" || (format == "json" && parsedJSON?["functions"].arrayValue != nil)
            if isManifest {
                let manifest = try JSONDecoder().decode(FunctionPluginManifest.self, from: data)
                let functions = try manifest.validatedFunctions()
                var context = try engine([:]); try context.defineAll(functions)
                document.blocks = functions.map { MathBlock(source: "\($0.name)(\($0.parameters.joined(separator: ",")))=\($0.expression)") }
                document.blocks.append(MathBlock(kind: .note, title: "Function extension source", source: "\(manifest.identifier) · \(manifest.version) · \(manifest.license)\n\n" + (text ?? "")))
            } else { document = try DocumentCodec.decode(data) }
        case "csv", "tsv":
            guard let text else { throw AutomationError.invalidArgument("CSV/TSV must use UTF-8") }
            document.blocks = [MathBlock(kind: .table, title: title, table: try DelimitedText.decode(text, delimiter: format == "csv" ? "," : "\t"))]
        case "md", "markdown":
            guard let text else { throw AutomationError.invalidArgument("Markdown must use UTF-8") }
            let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            if let decoded = try DocumentTextFormats.readMarkdown(normalized) { document = decoded }
            else {
                let chunks = normalized.components(separatedBy: "$$")
                guard chunks.count % 2 == 1 else { throw AutomationError.invalidArgument("Unclosed display-math delimiter in Markdown") }
                for (index, chunk) in chunks.enumerated() where !chunk.isEmpty {
                    document.blocks.append(MathBlock(kind: index % 2 == 0 ? .note : .expression, source: chunk))
                }
            }
        case "tex", "latex":
            guard let text else { throw AutomationError.invalidArgument("LaTeX must use UTF-8") }
            let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            if let decoded = try DocumentTextFormats.readLaTeX(normalized, mathModules: mathModules) { document = decoded }
            else { document.blocks = try DocumentTextFormats.importForeignLaTeX(normalized, engine: engine([:])) }
        case "mathml", "mml", "xml":
            guard let text else { throw AutomationError.invalidArgument("MathML must use UTF-8") }
            if let json = try MathMarkup.embeddedAxiomJSON(in: text) {
                let decoded = try DocumentCodec.decode(Data(json.utf8))
                let parser = try DocumentTextFormats.parsingEngine(decoded, mathModules: mathModules)
                let expression = try MathMarkup.parseMathML(text, knownFunctions: parser.knownFunctions, customFunctions: parser.customFunctions)
                let generated = try DocumentTextFormats.mathML(decoded, mathModules: mathModules)
                guard expression == (try MathMarkup.parseMathML(generated, knownFunctions: parser.knownFunctions, customFunctions: parser.customFunctions)) else { throw AutomationError.invalidArgument("The MathML representation differs from its embedded Axiom source. Resolve the two edited versions before importing; neither has been discarded.") }
                document = decoded
            } else {
                let parser = try engine([:]), expression = try MathMarkup.parseMathML(text, knownFunctions: parser.functionNames, customFunctions: parser.customFunctionNames)
                _ = try parser.parse(expression)
                document.blocks = [MathBlock(kind: .expression, source: expression)]
            }
        case "png", "jpg", "jpeg", "tiff", "pdf", "svg":
            let mime = ["png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "tiff": "image/tiff", "pdf": "application/pdf", "svg": "image/svg+xml"][format]!
            document.blocks = [MathBlock(kind: .image, title: title, asset: .init(name: path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? title + "." + format, mimeType: mime, data: data))]
        default: throw AutomationError.notSupported("Unsupported import format: \(format)")
        }
        }
        if let destination = try optionalString("destination") { document = try DocumentStore().save(document, to: resolvedURL(destination)) }
        return try .from(document.validated())
    }

    func exportOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        func optionalString(_ key: String) throws -> String? { a[key] == nil ? nil : try a.string(key) }
        let format = try a.string("format").lowercased(), destination = try resolvedURL(a.string("destination"))
        let explicitExpression = try optionalString("expression"), path = try optionalString("path")
        guard a["document"] == nil || path == nil else { throw AutomationError.invalidArgument("Choose one document source: document or path") }
        let document: WorkspaceDocument
        if let data = a["document"] { document = try data.decode(WorkspaceDocument.self).validated() }
        else if let path { document = try DocumentStore().load(from: resolvedURL(path)) }
        else if let explicitExpression { document = WorkspaceDocument(blocks: [MathBlock(kind: .expression, source: explicitExpression)]) }
        else { throw AutomationError.invalidArgument("Provide document, path or expression") }
        let selectedBlock: MathBlock?
        if let text = try optionalString("blockID") {
            guard let id = UUID(uuidString: text), let block = document.blocks.first(where: { $0.id == id }) else { throw AutomationError.invalidArgument("blockID must identify a block in the document") }
            selectedBlock = block
        } else { selectedBlock = nil }
        if let overwrite = a["overwrite"], overwrite.boolValue == nil { throw AutomationError.invalidArgument("overwrite must be a boolean") }
        if FileManager.default.fileExists(atPath: destination.path), a["overwrite"]?.boolValue != true { throw DocumentError.exists(destination.path) }
        let bounds = a["bounds"] == nil ? PlotBounds2D(xMin: document.settings.xMin, xMax: document.settings.xMax, yMin: document.settings.yMin, yMax: document.settings.yMax) : try bounds2D(a)
        let data: Data
        var editable = true, complete = true, scope = "document"
        var included = document.blocks.map { $0.id.uuidString }
        var representation = "Complete editable Axiom document"
        switch format {
        case "axiom", "json": data = try DocumentCodec.encode(document)
        case "csv", "tsv":
            let block = selectedBlock ?? (document.blocks.count == 1 ? document.blocks.first : nil)
            guard let block, block.kind == .table, let table = block.table else { throw AutomationError.invalidArgument("CSV/TSV exports one table. Supply its blockID for a document containing multiple blocks.") }
            if table.columns.isEmpty {
                guard table.rows.isEmpty else { throw AutomationError.notSupported("A table with zero columns and nonzero rows cannot be represented losslessly as CSV/TSV") }
                data = Data()
            } else { data = Data(DelimitedText.encode(table, delimiter: format == "csv" ? "," : "\t").utf8) }
            complete = false; scope = "block"; included = [block.id.uuidString]
            representation = "Selected table cells and headers; document settings and block metadata are not included"
        case "md", "markdown":
            data = Data(try DocumentTextFormats.markdown(document).utf8)
            representation = "Markdown with readable content and the complete editable document in an axiom-json source block"
        case "latex", "tex":
            data = Data(try DocumentTextFormats.latex(document, mathModules: mathModules).utf8)
            representation = "LaTeX prose, tables and expressions; the complete editable document, including graph and image sources, is preserved in JSON comments"
        case "mathml", "mml":
            if let source = explicitExpression ?? selectedBlock?.source {
                let parser = try DocumentTextFormats.parsingEngine(document, mathModules: mathModules, including: source)
                data = Data(MathMarkup.mathML(try parser.parse(source), customFunctions: parser.customFunctions).utf8)
                complete = false; scope = "expression"; included = selectedBlock.map { [$0.id.uuidString] } ?? []
                representation = "One editable mathematical expression in Content MathML"
            } else {
                data = Data(try DocumentTextFormats.mathML(document, mathModules: mathModules).utf8)
                representation = "Content MathML expressions with the complete editable document in an application/vnd.axiom+json annotation"
            }
            guard data.count <= 32_000_000 else { throw AutomationError.invalidArgument("MathML output exceeds the 32 MB import limit; export JSON for large embedded assets") }
        case "svg":
            let block = selectedBlock ?? (document.blocks.count == 1 ? document.blocks.first : nil)
            if explicitExpression == nil, block?.kind == .table, let table = block?.table, table.chart != nil {
                data = Data(try PlotRendering.svg(table: table, title: block?.title ?? "", style: block?.style ?? .init()).utf8)
                scope = "chart"
                representation = "Rendered statistical chart; save an editable document to preserve data and chart settings"
            } else {
                guard let source = explicitExpression ?? block?.source, !source.isEmpty else { throw AutomationError.invalidArgument("SVG exports one 2D graph or configured table chart. Supply expression or select its blockID.") }
                guard explicitExpression != nil || block?.kind == .expression || block?.kind == .plot2D else { throw AutomationError.invalidArgument("SVG graph export requires a 2D expression block or configured table chart") }
                data = Data(try PlotRendering.svg(expression: source, document: document, bounds: bounds, style: block?.style ?? .init(), mathModules: mathModules, primitiveMode: block?.plotKind == "primitive").utf8)
                scope = "graph"
                representation = "Rendered 2D graph; save an editable format to preserve mathematical source"
            }
            editable = false; complete = false; included = block.map { [$0.id.uuidString] } ?? []
        case "png", "pdf":
            if let selectedBlock { included = [selectedBlock.id.uuidString]; scope = "block" }
            if explicitExpression != nil { scope = "graph"; included = selectedBlock.map { [$0.id.uuidString] } ?? [] }
            data = try PlotRendering.rasterOrPDF(format: format, document: document, expression: explicitExpression, bounds: bounds, blockID: selectedBlock?.id, mathModules: mathModules)
            editable = false; complete = false
            representation = "Rendered \(scope); save an editable format to preserve mathematical source, assets and settings"
        default: throw AutomationError.notSupported("Unsupported export format: \(format)")
        }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
        return .object(["path": .string(destination.path), "format": .string(format), "bytes": .number(Double(data.count)), "editableMathematicalSource": .bool(editable), "completeDocument": .bool(complete), "scope": .string(scope), "includedBlockIDs": .array(included.map(JSONValue.string)), "representation": .string(representation)])
    }
}

/// Standard formats retain readable presentations and a documented, plain JSON source.
/// The importer refuses conflicting edits instead of silently replacing either version.
enum DocumentTextFormats {
    static let markdownMarker = "## Editable Axiom source\n\n```axiom-json\n"
    static let latexMarker = "% AXIOM-DOCUMENT-BEGIN\n"
    static let latexEnd = "% AXIOM-DOCUMENT-END"

    static func parsingEngine(_ document: WorkspaceDocument, mathModules: [any MathFunctionModule] = [], including source: String? = nil) throws -> MathParser {
        var engine = MathEngine(angleMode: document.settings.angleMode == "degrees" ? .degrees : .radians)
        NumericalFunctionBridge.install(into: &engine)
        for module in mathModules { try module.install(into: &engine) }
        let functionNames = document.blocks.compactMap(WorkspaceEvaluator.definition).filter { $0.parameters != nil }.map(\.name)
        // Parsing display formulas does not require evaluating table cells or resolving variables.
        // Reserve syntax without installing executable placeholders. One invalid function
        // body must not turn a different function application into implicit multiplication.
        let active = document.blocks.filter(\.enabled).compactMap(WorkspaceEvaluator.definition)
            .filter { $0.parameters != nil }.map(\.name)
        var customFunctions = engine.customFunctionNames.union(active)
        if let source, let own = WorkspaceEvaluator.declaredFunctionName(in: source) { customFunctions.insert(own) }
        return MathParser(knownFunctions: engine.functionNames.union(functionNames).union(customFunctions), customFunctions: customFunctions)
    }

    static func markdownBody(_ document: WorkspaceDocument) -> String {
        var text = "# " + document.title + "\n\n"
        for block in document.blocks {
            if !block.title.isEmpty { text += "### " + block.title + "\n\n" }
            switch block.kind {
            case .note: text += block.source + "\n\n"
            case .expression, .plot2D, .plot3D: text += "$$\n" + block.source + "\n$$\n\n"
            case .table:
                if let table = block.table { text += "```csv\n" + DelimitedText.encode(table).replacingOccurrences(of: "\r\n", with: "\n") + "```\n\n" }
            case .slider:
                if let slider = block.slider { text += slider.sourceDescription + "\n\n" }
            case .image:
                if let asset = block.asset { text += "Image: \(asset.name) (\(asset.mimeType), \(asset.data.count) bytes; original data in editable source)\n\n" }
                if !block.source.isEmpty { text += block.source + "\n\n" }
            default: text += block.kind.rawValue + ": " + block.source + "\n\n"
            }
        }
        return text.replacingOccurrences(of: "\r\n", with: "\n")
    }
    static func markdown(_ document: WorkspaceDocument) throws -> String {
        markdownBody(document) + markdownMarker + String(decoding: try DocumentCodec.encode(document), as: UTF8.self) + "\n```\n"
    }
    static func readMarkdown(_ text: String) throws -> WorkspaceDocument? {
        guard let start = text.range(of: markdownMarker, options: .backwards) else {
            guard !text.contains("```axiom-json") else { throw AutomationError.invalidArgument("Incomplete editable Axiom source block in Markdown") }
            return nil
        }
        guard let end = text[start.upperBound...].range(of: "\n```"), text[end.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AutomationError.invalidArgument("Malformed Axiom source block or unmerged content after it") }
        let document = try DocumentCodec.decode(Data(text[start.upperBound..<end.lowerBound].utf8))
        guard String(text[..<start.lowerBound]) == markdownBody(document) else { throw AutomationError.invalidArgument("The Markdown presentation differs from its embedded Axiom source. Resolve the two edited versions, or remove the source section to import the edited Markdown as new blocks.") }
        return document
    }
    static func escapeTeX(_ text: String) -> String {
        text.map { character -> String in
            switch character {
            case "\\": return "\\textbackslash{}"
            case "{", "}", "#", "$", "%", "&", "_": return "\\" + String(character)
            case "~": return "\\textasciitilde{}"
            case "^": return "\\textasciicircum{}"
            case "\n", "\r\n": return "\\newline{}\n"
            case "\r": return ""
            default: return String(character)
            }
        }.joined()
    }
    static func latexBody(_ document: WorkspaceDocument, mathModules: [any MathFunctionModule] = []) throws -> String {
        let engine = try parsingEngine(document, mathModules: mathModules)
        var text = "\\documentclass[UTF8]{ctexart}\n\\usepackage{amsmath,amssymb,longtable}\n\\begin{document}\n\\section*{" + escapeTeX(document.title) + "}\n"
        for block in document.blocks {
            if !block.title.isEmpty { text += "\\subsection*{" + escapeTeX(block.title) + "}\n" }
            switch block.kind {
            case .note: text += escapeTeX(block.source) + "\n\\par\n"
            case .expression:
                var scoped = engine
                if let own = WorkspaceEvaluator.declaredFunctionName(in: block.source) { scoped.customFunctions.insert(own) }
                if let expression = try? scoped.parse(block.source) { text += "\\[" + MathMarkup.latex(expression, customFunctions: scoped.customFunctions) + "\\]\n" }
                else { text += "\\texttt{" + escapeTeX(block.source) + "}\n\\par\n" }
            case .table:
                if let table = block.table, !table.columns.isEmpty {
                    let width = 0.9 / Double(table.columns.count)
                    text += "\\begin{longtable}{" + Array(repeating: "p{\(width)\\linewidth}", count: table.columns.count).joined() + "}\n"
                    for row in [table.columns] + table.rows { text += row.map(escapeTeX).joined(separator: " & ") + " \\\\" + "\n" }
                    text += "\\end{longtable}\n"
                } else { text += "Empty table.\\par\n" }
            case .image:
                if let asset = block.asset { text += escapeTeX("Image: \(asset.name) (\(asset.mimeType), \(asset.data.count) bytes; original data in editable source comments)") + "\\par\n" }
                if !block.source.isEmpty { text += escapeTeX(block.source) + "\\par\n" }
            case .slider:
                if let slider = block.slider { text += escapeTeX(slider.sourceDescription) + "\\par\n" }
            default: text += "\\texttt{" + escapeTeX(block.kind.rawValue + ": " + block.source) + "}\\par\n"
            }
        }
        return text + "\\end{document}\n"
    }
    static func latex(_ document: WorkspaceDocument, mathModules: [any MathFunctionModule] = []) throws -> String {
        let json = String(decoding: try DocumentCodec.encode(document), as: UTF8.self)
        return try latexBody(document, mathModules: mathModules) + latexMarker + json.components(separatedBy: "\n").map { "% " + $0 }.joined(separator: "\n") + "\n" + latexEnd + "\n"
    }
    static func readLaTeX(_ text: String, mathModules: [any MathFunctionModule] = []) throws -> WorkspaceDocument? {
        guard let start = text.range(of: latexMarker, options: .backwards) else { return nil }
        guard let end = text[start.upperBound...].range(of: "\n" + latexEnd), text[end.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AutomationError.invalidArgument("Malformed editable Axiom source comments in LaTeX") }
        let lines = text[start.upperBound..<end.lowerBound].components(separatedBy: "\n")
        guard lines.allSatisfy({ $0.hasPrefix("% ") }) else { throw AutomationError.invalidArgument("Malformed JSON source comment in LaTeX") }
        let json = lines.map { String($0.dropFirst(2)) }.joined(separator: "\n")
        let document = try DocumentCodec.decode(Data(json.utf8))
        guard String(text[..<start.lowerBound]) == (try latexBody(document, mathModules: mathModules)) else { throw AutomationError.invalidArgument("The LaTeX presentation differs from its embedded Axiom source. Resolve both edited versions, or remove the source comments to import the edited TeX without discarding them.") }
        return document
    }
    static func importForeignLaTeX(_ text: String, engine: MathEngine) throws -> [MathBlock] {
        let regex = try NSRegularExpression(pattern: #"\\\[([\s\S]*?)\\\]|\$\$([\s\S]*?)\$\$"#)
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        if matches.isEmpty {
            if let parsed = try? engine.parse(text) { return [MathBlock(kind: .expression, source: parsed.description)] }
            return text.isEmpty ? [] : [MathBlock(kind: .note, title: "LaTeX source", source: text)]
        }
        var blocks: [MathBlock] = [], cursor = text.startIndex
        for match in matches {
            guard let full = Range(match.range, in: text), let inner = Range(match.range(at: match.range(at: 1).location == NSNotFound ? 2 : 1), in: text) else { continue }
            if cursor < full.lowerBound { blocks.append(MathBlock(kind: .note, source: String(text[cursor..<full.lowerBound]))) }
            let source = String(text[inner])
            if let parsed = try? engine.parse(source) { blocks.append(MathBlock(kind: .expression, source: parsed.description)) }
            else { blocks.append(MathBlock(kind: .note, title: "Unparsed LaTeX display source", source: String(text[full]))) }
            cursor = full.upperBound
        }
        if cursor < text.endIndex { blocks.append(MathBlock(kind: .note, source: String(text[cursor...]))) }
        return blocks
    }
    static func mathML(_ document: WorkspaceDocument, mathModules: [any MathFunctionModule] = []) throws -> String {
        let engine = try parsingEngine(document, mathModules: mathModules)
        let expressions = try document.blocks.filter { $0.kind == .expression && !$0.source.isEmpty }.map { block in
            var scoped = engine
            if let own = WorkspaceEvaluator.declaredFunctionName(in: block.source) { scoped.customFunctions.insert(own) }
            return (expression: try scoped.parse(block.source), customFunctions: scoped.customFunctions)
        }
        return MathMarkup.mathMLDocument(expressions, annotationJSON: String(decoding: try DocumentCodec.encode(document), as: UTF8.self))
    }
}
