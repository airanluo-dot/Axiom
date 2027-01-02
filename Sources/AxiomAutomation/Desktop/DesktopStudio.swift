import Foundation
import AxiomDocument
import AxiomMath
import AxiomPlot
import AxiomVersion

/// A private, sequential stdio session per native desktop window. The client
/// sends edit intents, never a lossy reconstruction of the saved document.
package actor DesktopStudio {
    typealias Arguments = [String: JSONValue]
    private let service: AutomationService
    private let registry = WorkspaceSessionRegistry()
    private var current: UUID
    private var pristine: UUID
    private var selected: UUID?
    private var scene: DesktopScene?
    private var recognition: (id: UUID, document: UUID, payload: JSONValue)?
    private var recovered = false

    package init(rootURL: URL? = nil) throws {
        service = AutomationService(rootURL: rootURL)
        let initial = try registry.open(WorkspaceDocument())
        current = initial.id
        pristine = initial.document.revision
    }

    private struct Response: Encodable {
        var ok = true
        var workspace: DesktopScene?
        var document: WorkspaceDocument?
        var result: JSONValue?
    }

    package func respond(_ line: String) async throws -> Data {
        let args = try JSONDecoder().decode(Arguments.self, from: Data(line.utf8))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let reply: Response
        if args["op"]?.stringValue == "recognize" {
            var params = args["arguments"]?.objectValue ?? [:]
            let sourceSession = current
            let original = try registry.get(current).document
            let sourceID = try Self.identifier(args, in: original, fallback: selected)
            if args["asset"]?.boolValue == true {
                guard let asset = original.blocks.first(where: { $0.id == sourceID && $0.kind == .image })?.asset else {
                    throw AutomationError.invalidArgument("Select an image attachment")
                }
                params["imageBase64"] = .string(asset.data.base64EncodedString())
            }
            let record = try await service.executeAsync(.init(operation: "recognize", arguments: params))
            guard current == sourceSession else {
                throw AutomationError.invalidArgument("The document changed while recognizing. Review the original in its source document.")
            }
            let id = UUID()
            var captured: Arguments = ["sourceResult": record]
            if args["asset"]?.boolValue == true, let sourceID { captured["imageBlockID"] = .string(sourceID.uuidString) }
            recognition = (id, sourceSession, .object(captured))
            var result = record.objectValue ?? [:]
            result["recognitionID"] = .string(id.uuidString)
            reply = Response(result: .object(result))
        } else { reply = try execute(args) }
        var data = try encoder.encode(reply)
        data.append(0x0a)
        return data
    }

    private func execute(_ a: Arguments) throws -> Response {
        let command = try a.string("op")
        let old = try registry.get(current)
        let doc = old.document
        let requested = try Self.identifier(a, in: doc, fallback: selected)
        // A native window can style or drag a peer while its editor remains on
        // another row. The mutation target and visible selection are distinct.
        let retainedSelection = try a["selectionID"]?.decode(UUID.self)
        var focus = requested
        let snapshot: WorkspaceSessionSnapshot
        var result: JSONValue?
        switch command {
        case "updates":
            guard let channel = UpdateChannel(rawValue: try a.string("channel")),
                  let records = a["releases"]?.arrayValue else {
                throw AutomationError.invalidArgument("Choose a stable or beta release feed.")
            }
            let releases = records.compactMap { raw -> ReleaseCandidate? in
                guard raw["draft"].boolValue == false, let tag = raw["tag_name"].stringValue,
                      let prerelease = raw["prerelease"].boolValue, let location = raw["html_url"].stringValue,
                      let url = URL(string: location) else { return nil }
                return .init(tag: tag, prerelease: prerelease, url: url)
            }
            let candidate = UpdateSelector.newestWindows(releases, installed: ReleaseVersion.current.semanticVersion, channel: channel)
            return Response(result: try .from(candidate))
        case "orbitPreview":
            let preview = try WorkspaceCameras.move(in: doc, horizontalDegrees: a.number("dx"), verticalDegrees: a.number("dy"))
            var orientation = try WorkspaceCameras.get(in: preview).camera
            orientation.orientation = try WorkspaceCameras.orientation(for: orientation)
            return Response(result: try .from(orientation))
        case "new", "open", "example", "restore", "recover":
            guard (!recovered && (!old.dirty || doc.revision == pristine)) || a["discard"]?.boolValue == true else {
                throw AutomationError.invalidArgument("Save or discard the current changes before opening another document.")
            }
            var file: URL?
            var incoming: WorkspaceDocument
            if command == "restore" {
                guard let raw = a["document"] else { throw AutomationError.invalidArgument("Missing confirmed document snapshot") }
                incoming = try raw.decode(WorkspaceDocument.self)
            } else if command == "new" {
                incoming = WorkspaceDocument(title: try a.string("title", default: "Untitled"))
            } else {
                let path = try a.string("path")
                let url = try service.resolvedURL(path)
                if url.pathExtension.lowercased() == "axiom" {
                    incoming = try DocumentStore().load(from: url)
                    if command == "open" { file = url }
                } else {
                    incoming = try service.importOperation(["path": .string(path)]).decode(WorkspaceDocument.self)
                }
                if command == "example" { incoming.id = UUID(); incoming.revision = UUID() }
            }
            let next = try registry.open(incoming, at: file)
            try registry.close(current, discardUnsaved: true)
            current = next.id; pristine = incoming.revision
            recovered = command == "restore" || command == "recover"
            snapshot = next; focus = incoming.blocks.first?.id; scene = nil; recognition = nil
        case "save":
            let location = try a["path"].map { _ in try service.resolvedURL(a.string("path")) }
            snapshot = try registry.save(current, to: location)
            pristine = snapshot.document.revision
            recovered = false
        case "export":
            let destination = try a.string("path")
            let format = try a.string("format", default: URL(fileURLWithPath: destination).pathExtension).lowercased()
            guard ["tex","latex","md","markdown","svg","mathml","mml","csv","tsv","json","pdf","png"].contains(format) else {
                throw AutomationError.invalidArgument("Unknown export format")
            }
            var options: Arguments = ["document": try .from(doc), "destination": .string(destination),
                                      "format": .string(format), "overwrite": .bool(a["overwrite"]?.boolValue == true)]
            if let id = requested, ["svg","csv","tsv"].contains(format) {
                options["blockID"] = .string(id.uuidString)
            }
            return Response(result: try service.exportOperation(options))
        case "import":
            let saved = try service.importOperation(["path": .string(a.string("path"))]).decode(WorkspaceDocument.self)
            snapshot = try registry.edit(current, expectedRevision: doc.revision) { before in
                var after = before
                for var block in saved.blocks {
                    block.id = UUID()
                    block.column = nil
                    after.blocks.append(block); focus = block.id
                }
                return after
            }
        case "adopt":
            guard let observation = recognition, observation.document == current,
                  observation.id.uuidString == a["recognitionID"]?.stringValue else {
                throw AutomationError.invalidArgument("The source proposal changed. Review the current observation first.")
            }
            let corrected = try a.string("source")
            let raw = observation.payload["sourceResult"]
            let formula = raw["formula"]
            let requiresSelection = formula != .null && (formula["isComplete"].boolValue != true ||
                formula["requiresRegionSelection"].boolValue == true)
            guard a["reviewed"]?.boolValue == true, !corrected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !requiresSelection || raw["text"].stringValue != corrected else {
                throw AutomationError.invalidArgument("Review and select or correct a complete expression before adopting it.")
            }
            guard let kind = BlockKind(rawValue: try a.string("kind")), [.expression,.plot2D,.plot3D,.note].contains(kind) else {
                throw AutomationError.invalidArgument("Choose a formula, graph or note for the reviewed input.")
            }
            var fields = observation.payload.objectValue ?? [:]
            fields["reviewedSource"] = .string(corrected)
            let data = try JSONEncoder().encode(JSONValue.object(fields))
            let asset = DocumentAsset(name: "Recognition-" + observation.id.uuidString + ".json",
                mimeType: "application/vnd.axiom.recognition+json", data: data)
            snapshot = try registry.edit(current, expectedRevision: doc.revision) { before in
                var after = before
                let block = MathBlock(kind: kind, source: corrected,
                    style: .init(color: Self.palette[after.blocks.count % Self.palette.count], lineWidth: 2.6), asset: asset)
                after.blocks.append(block); focus = block.id
                return after
            }
            recognition = nil
        case "checkpoint":
            // Recovery writes preserve the active document and revision in
            // memory. Saving the actual document remains an explicit action.
            let url = try service.resolvedURL(a.string("path"))
            guard url.pathExtension.lowercased() == "axiom", url.path != old.path else {
                throw AutomationError.invalidArgument("Use a separate recovery file.")
            }
            let regular = try a["recoveryRevision"]?.decode(UUID.self)
            var recovery = doc
            if let draft = a["draft"]?.stringValue, !draft.isEmpty {
                recovery.blocks.append(MathBlock(kind: .note, title: "草稿 · 未应用", source: draft))
            }
            let saved = try DocumentStore().save(recovery, to: url, expectedRevision: regular)
            return Response(result: .object(["revision": .string(saved.revision.uuidString)]))
        case "asset":
            guard let asset = doc.blocks.first(where: { $0.id == requested })?.asset else {
                throw AutomationError.invalidArgument("Select an image block")
            }
            return Response(result: try .from(asset))
        case "tool":
            let name = try a.string("name")
            guard ["evaluate","parse","natural","natural.interpret","simplify","expand","factor","solve",
                   "explain.solve","explain.algebra","limit.analyze","integrate.improper","ode","statistics.diagram",
                   "regression.fit","statistics.chart","series","series.analyze",
                   "analyze","differentiate","explain.differentiate","integrate","limit","learning.terms",
                   "matrix","convert","statistics","regression","distribution","solve.system","licenses"].contains(name) else {
                throw AutomationError.unknownOperation(name)
            }
            var parameters = a["arguments"]?.objectValue ?? [:]
            for key in ["path","destination","plugins","functions","document"] { parameters.removeValue(forKey: key) }
            parameters["document"] = try .from(doc)
            if let input = a["tableColumns"] {
                guard let table = doc.blocks.first(where: { $0.id == requested && $0.kind == .table })?.table,
                      let positions = input.arrayValue, (1...2).contains(positions.count),
                      name == "statistics" || name == "regression" else {
                    throw AutomationError.invalidArgument("Select one or two numeric table columns.")
                }
                let keys = positions.count == 1 ? ["data"] : ["x","y"]
                for (key, position) in zip(keys,positions) {
                    let index = try ["column":position].integer("column", range: 1...10000)
                    parameters[key] = try .from(table.numericColumn(index - 1))
                }
            }
            if let source = a["source"]?.stringValue {
                parameters[name.hasPrefix("natural") ? "text" : "expression"] = .string(source)
            }
            if name == "evaluate", doc.mode == .professional, doc.settings.precision > 15 {
                parameters["digits"] = .number(Double(doc.settings.precision))
            }
            return Response(result: try service.execute(.init(operation: name, arguments: parameters)))
        case "tableDraft":
            // Forms describe the visible draft without creating a row,
            // replacing the document, or changing the active selection.
            let table = try DelimitedText.decode(a.string("source"),
                delimiter: a["delimiter"]?.stringValue == "," ? "," : "\t")
            return Response(result: try .from(table))
        case "preview":
            let input = try a.string("source")
            let formula = try MathTypesettingContext(document: doc).expression(input)
            return Response(result: .object(["ast": try .from(formula), "source": .string(input)]))
        case "undo", "redo":
            snapshot = try registry.undo(current, redo: command == "redo")
        case "play", "stop":
            guard let id = requested, let block = doc.blocks.first(where: { $0.id == id }) else {
                throw AutomationError.invalidArgument("Select a slider or an action")
            }
            if command == "stop" {
                snapshot = try old.sliderRunning ? registry.stopSlider(current) : registry.stopTimer(current)
            } else if block.kind == .slider {
                snapshot = try registry.startSlider(current, blockID: id, interval: 0.06)
            } else if block.kind == .action {
                snapshot = try registry.startTimer(current, expression: block.source, interval: block.timerInterval ?? 1)
            } else { throw AutomationError.invalidArgument("Select a slider or an action") }
        case "state","select": snapshot = old
        case "features":
            guard let id = requested else { throw AutomationError.invalidArgument("Select a graph") }
            return Response(result: try service.analyze(["document": .from(doc), "blockID": .string(id.uuidString)]))
        default:
            snapshot = try registry.edit(current, expectedRevision: doc.revision) { value in
                try Self.mutate(value, command: command, args: a, focus: &focus, result: &result)
            }
        }
        let updated = snapshot.document
        if let retainedSelection, updated.blocks.contains(where: { $0.id == retainedSelection }) {
            focus = retainedSelection
        }
        selected = updated.blocks.contains(where: { $0.id == focus }) ? focus : updated.blocks.first?.id
        if scene?.revision != updated.revision || scene?.selected != selected || scene?.dirty != (recovered || snapshot.dirty && updated.revision != pristine) ||
           scene?.playing != (snapshot.timerRunning || snapshot.sliderRunning) {
            let reuse = scene.flatMap { $0.revision == doc.revision && !$0.playing ? (doc, $0) : nil }
            scene = DesktopScene(snapshot, selected: selected, pristine: pristine, service: service, reuse: reuse, recovered: recovered)
        }
        return Response(workspace: scene, document: updated, result: result)
    }

    private static func identifier(_ args: Arguments, in doc: WorkspaceDocument, fallback: UUID?) throws -> UUID? {
        guard let raw = args["id"] else { return fallback }
        guard let id = raw.stringValue.flatMap(UUID.init(uuidString:)), doc.blocks.contains(where: { $0.id == id }) else {
            throw AutomationError.invalidArgument("The selected block no longer exists.")
        }
        return id
    }
}

extension DesktopStudio {
    private static let palette = ["#0078D4","#D34A2C","#00866E","#8353CB","#C3377B","#B57600","#2763B2"]
    static func mutate(_ original: WorkspaceDocument, command: String, args a: Arguments,
                       focus: inout UUID?, result: inout JSONValue?) throws -> WorkspaceDocument {
        var doc = original
        func number(_ key: String, _ current: Double) throws -> Double { try a.number(key, default: current) }
        switch command {
        case "settings":
            var s = doc.settings
            s.xMin = try number("xMin", s.xMin); s.xMax = try number("xMax", s.xMax)
            s.yMin = try number("yMin", s.yMin); s.yMax = try number("yMax", s.yMax)
            s.zMin = try number("zMin", s.zMin); s.zMax = try number("zMax", s.zMax)
            s.showGrid = a["showGrid"]?.boolValue ?? s.showGrid
            s.angleMode = try a.string("angleMode", default: s.angleMode)
            s.precision = try a.integer("precision", default: s.precision, range: 1...256)
            doc.settings = s
            if let mode = a["mode"]?.stringValue {
                guard let parsed = WorkspaceMode(rawValue: mode) else { throw AutomationError.invalidArgument("Unknown mode") }
                doc.mode = parsed
            }
            doc.title = try a.string("title", default: doc.title)
            return doc
        case "orbit":
            if a["reset"]?.boolValue == true { return try WorkspaceCameras.reset(in: doc) }
            return try WorkspaceCameras.move(in: doc, horizontalDegrees: number("dx", 0), verticalDegrees: number("dy", 0),
                                             rollDegrees: number("roll", 0), zoomFactor: number("zoom", 1))
        case "add":
            guard let kind = BlockKind(rawValue: try a.string("kind", default: "expression")), kind != .image else {
                throw AutomationError.invalidArgument("Choose a supported block or import an image.")
            }
            let index = doc.blocks.count
            let style = BlockStyle(color: palette[index % palette.count], lineWidth: 2.6)
            var block = MathBlock(kind: kind, style: style)
            try configure(&block, a)
            doc.blocks.append(block); focus = block.id
            result = .object(["blockID": .string(block.id.uuidString)])
            return doc
        case "construct":
            return try construct(doc, args: a, focus: &focus)
        default: break
        }
        guard let index = doc.blocks.firstIndex(where: { $0.id == focus }) else {
            throw AutomationError.invalidArgument("Select a block first.")
        }
        var block = doc.blocks[index]
        switch command {
        case "update":
            try configure(&block, a)
            result = .object(["blockID": .string(block.id.uuidString)])
        case "toggle": block.enabled.toggle()
        case "style":
            block.style.color = try a.string("color", default: block.style.color)
            block.style.lineWidth = try number("lineWidth", block.style.lineWidth)
            block.style.opacity = try number("opacity", block.style.opacity)
            if let expression = a["colorExpression"]?.stringValue {
                block.style.colorExpression = expression.isEmpty ? nil : expression
            }
        case "delete":
            doc.blocks.remove(at: index)
            focus = doc.blocks.isEmpty ? nil : doc.blocks[min(doc.blocks.count-1, index)].id
            return doc
        case "duplicate":
            block.id = UUID(); focus = block.id; doc.blocks.insert(block, at: index+1)
            return doc
        case "move":
            let to = try a.integer("index", range: 0...(doc.blocks.count - 1))
            doc.blocks.remove(at: index); doc.blocks.insert(block, at: to)
            return doc
        case "drag","click":
            let path = try a["path"]?.decode([Int].self) ?? []
            if command == "click" { return try WorkspacePlotInteractions.click(blockID: block.id, path: path, in: doc) }
            if block.kind == .geometry {
                let geometry = try WorkspaceGeometryBindings.decode(block)
                let moved = try WorkspaceGeometryEvaluator.movingPoint(a.string("node"),
                    to: .init(x: a.number("x"), y: a.number("y")), in: geometry, workspace: doc, blockID: block.id)
                block.source = try WorkspaceGeometryBindings.encode(moved)
            } else {
                return try WorkspacePlotInteractions.drag(blockID: block.id, path: path,
                    to: .init(x: a.number("x"), y: a.number("y")), in: doc)
            }
        case "slider":
            let slider = try WorkspaceSliders.resolve(blockID: block.id, in: doc)
            let target = try a.number("value")
            guard (slider.minimum...slider.maximum).contains(target) else { throw AutomationError.invalidArgument("Outside slider range") }
            return try WorkspaceEvaluator.replacingVariable(slider.variable, value: target, in: doc)
        case "run":
            guard block.kind == .action else { throw AutomationError.invalidArgument("Select an action") }
            return try WorkspaceEvaluator.performAction(block.source, in: doc)
        case "chart":
            guard var table = block.table else { throw AutomationError.invalidArgument("Select a table") }
            let raw = try a.string("kind")
            if raw == "none" { table.chart = nil }
            else {
                guard let kind = StatisticalChartConfiguration.Kind(rawValue: raw) else {
                    throw AutomationError.invalidArgument("Unsupported chart")
                }
                var chart = table.chart ?? .init()
                chart.kind = kind
                chart.binWidth = try number("width", chart.binWidth)
                chart.column = try a.integer("column", default: chart.column)
                chart.scale = try a.string("scale", default: chart.scale)
                table.chart = chart
                result = try .from(TableChartEvaluator.evaluate(table))
            }
            block.table = table
        default: throw AutomationError.unknownOperation(command)
        }
        doc.blocks[index] = block
        return doc
    }

    private static func configure(_ block: inout MathBlock, _ args: Arguments) throws {
        block.title = try args.string("title", default: block.title)
        if let raw = args["kind"]?.stringValue, let desired = BlockKind(rawValue: raw), desired != block.kind {
            let formulas: [BlockKind] = [.expression,.plot2D,.plot3D,.note]
            guard formulas.contains(block.kind), formulas.contains(desired),
                  block.interaction == nil, block.isValueDefinition != true, block.statisticalPlot == nil else {
                throw AutomationError.invalidArgument("Create a new block to preserve the current data and interaction settings.")
            }
            block.kind = desired; block.plotKind = nil
        }
        let text = try args.string("source", default: block.source)
        switch block.kind {
        case .table:
            let config = block.table?.chart
            var table = try DelimitedText.decode(text, delimiter: args["delimiter"]?.stringValue == "," ? "," : "\t")
            table.chart = config
            block.table = table
        case .slider:
            var s = block.slider ?? SliderConfiguration()
            if !text.isEmpty { s.variable = text.trimmingCharacters(in: .whitespacesAndNewlines) }
            s.value = try args.number("value", default: s.value)
            s.minimum = try args.number("minimum", default: s.minimum)
            s.maximum = try args.number("maximum", default: s.maximum)
            s.step = try args.number("step", default: s.step)
            s.period = try args.number("period", default: s.period)
            block.slider = s
        case .image: throw AutomationError.invalidArgument("Import the original image as a new block.")
        default:
            if let kind = args["plotKind"]?.stringValue { block.plotKind = kind == "auto" ? nil : kind }
            if block.kind == .action, args["interval"] != nil { block.timerInterval = try args.number("interval") }
            block.source = text
        }
    }
}
