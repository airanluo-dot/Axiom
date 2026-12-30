import Foundation
import AxiomMath
import AxiomDocument
import AxiomPlot

extension AutomationService {
    func importOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        let path = a["path"]?.stringValue
        let format = try a.string("format", default: path.map { URL(fileURLWithPath: $0).pathExtension.lowercased() } ?? "markdown").lowercased()
        let data: Data
        if let text = a["text"]?.stringValue { data = Data(text.utf8) }
        else if let path { data = try Data(contentsOf: resolvedURL(path)) }
        else { throw AutomationError.invalidArgument("import requires text or path") }
        let title = try a.string("title", default: path.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent } ?? "Imported")
        var document = WorkspaceDocument(title: title)
        let text = String(data: data, encoding: .utf8)
        switch format {
        case "axiom", "json": document = try DocumentCodec.decode(data)
        case "csv", "tsv":
            guard let text else { throw AutomationError.invalidArgument("CSV/TSV must use UTF-8") }
            document.blocks = [MathBlock(kind: .table, title: title, table: try DelimitedText.decode(text, delimiter: format == "csv" ? "," : "\t"))]
        case "md", "markdown":
            guard let text else { throw AutomationError.invalidArgument("Markdown must use UTF-8") }
            if let start = text.range(of: "```axiom-json\n"), let end = text[start.upperBound...].range(of: "\n```") {
                document = try DocumentCodec.decode(Data(text[start.upperBound..<end.lowerBound].utf8))
            } else {
                let chunks = text.components(separatedBy: "$$")
                for (index, chunk) in chunks.enumerated() where !chunk.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    document.blocks.append(MathBlock(kind: index % 2 == 0 ? .note : .expression, source: chunk.trimmingCharacters(in: .whitespacesAndNewlines)))
                }
                guard chunks.count % 2 == 1 else { throw AutomationError.invalidArgument("Unclosed display-math delimiter in Markdown") }
            }
        case "tex", "latex":
            guard let text else { throw AutomationError.invalidArgument("LaTeX must use UTF-8") }
            let regex = try NSRegularExpression(pattern: #"\\\[(.*?)\\\]"#, options: .dotMatchesLineSeparators)
            let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            let sources = matches.isEmpty ? [text] : matches.compactMap { Range($0.range(at: 1), in: text).map { String(text[$0]) } }
            document.blocks = try sources.map { source in
                let parsed = try MathEngine().parse(source)
                return MathBlock(kind: .expression, source: parsed.description)
            }
        case "mathml", "mml", "xml":
            guard let text else { throw AutomationError.invalidArgument("MathML must use UTF-8") }
            let expression = try MathMarkup.parseMathML(text); _ = try MathEngine().parse(expression)
            document.blocks = [MathBlock(kind: .expression, source: expression)]
        case "png", "jpg", "jpeg", "tiff", "pdf", "svg":
            let mime = ["png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "tiff": "image/tiff", "pdf": "application/pdf", "svg": "image/svg+xml"][format]!
            document.blocks = [MathBlock(kind: .image, title: title, asset: .init(name: path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? title + "." + format, mimeType: mime, data: data))]
        default: throw AutomationError.notSupported("Unsupported import format: \(format)")
        }
        if let path = a["destination"]?.stringValue { document = try DocumentStore().save(document, to: resolvedURL(path)) }
        return try .from(document.validated())
    }

    func exportOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        let format = try a.string("format").lowercased(), destination = try resolvedURL(a.string("destination"))
        let document: WorkspaceDocument
        if let data = a["document"] { document = try data.decode(WorkspaceDocument.self).validated() }
        else if let path = a["path"]?.stringValue { document = try DocumentStore().load(from: resolvedURL(path)) }
        else if let expression = a["expression"]?.stringValue { document = WorkspaceDocument(blocks: [MathBlock(kind: .expression, source: expression)]) }
        else { throw AutomationError.invalidArgument("Provide document, path or expression") }
        if FileManager.default.fileExists(atPath: destination.path), a["overwrite"]?.boolValue != true { throw DocumentError.exists(destination.path) }
        let data: Data
        var editable = true
        switch format {
        case "axiom", "json": data = try DocumentCodec.encode(document)
        case "csv", "tsv":
            guard let table = document.blocks.compactMap(\.table).first else { throw AutomationError.invalidArgument("The document has no table to export") }
            data = Data(DelimitedText.encode(table, delimiter: format == "csv" ? "," : "\t").utf8)
        case "md", "markdown":
            var markdown = "# " + document.title + "\n\n"
            for block in document.blocks {
                switch block.kind {
                case .note: markdown += block.source + "\n\n"
                case .expression, .plot2D, .plot3D: markdown += "$$\n" + block.source + "\n$$\n\n"
                case .table: if let table = block.table { markdown += "```csv\n" + DelimitedText.encode(table) + "```\n\n" }
                default: markdown += (block.title.isEmpty ? block.kind.rawValue : block.title) + "\n\n"
                }
            }
            markdown += "## Editable Axiom source\n\n```axiom-json\n" + String(decoding: try DocumentCodec.encode(document), as: UTF8.self) + "\n```\n"
            data = Data(markdown.utf8)
        case "latex", "tex":
            let (engine, _) = try WorkspaceEvaluator.makeEngine(document)
            let expressions = try document.blocks.filter { $0.kind == .expression && !$0.source.isEmpty }.map { "\\[" + MathMarkup.latex(try engine.parse($0.source)) + "\\]" }
            data = Data(("\\documentclass{article}\n\\usepackage{amsmath,amssymb}\n\\begin{document}\n" + expressions.joined(separator: "\n") + "\n\\end{document}\n").utf8)
        case "mathml", "mml":
            let source = a["expression"]?.stringValue ?? document.blocks.first(where: { $0.kind == .expression })?.source
            guard let source else { throw AutomationError.invalidArgument("MathML export needs an expression") }
            let (engine, _) = try WorkspaceEvaluator.makeEngine(document)
            data = Data(MathMarkup.mathML(try engine.parse(source)).utf8)
        case "svg":
            let source = a["expression"]?.stringValue ?? document.blocks.first(where: { $0.kind == .plot2D || $0.kind == .expression })?.source
            guard let source else { throw AutomationError.invalidArgument("SVG export needs a 2D expression") }
            data = Data(try PlotRendering.svg(expression: source, document: document, bounds: bounds2D(a)).utf8); editable = false
        case "png", "pdf":
            data = try PlotRendering.rasterOrPDF(format: format, document: document, expression: a["expression"]?.stringValue, bounds: bounds2D(a)); editable = false
        default: throw AutomationError.notSupported("Unsupported export format: \(format)")
        }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
        return .object(["path": .string(destination.path), "format": .string(format), "bytes": .number(Double(data.count)), "editableMathematicalSource": .bool(editable)])
    }
}
