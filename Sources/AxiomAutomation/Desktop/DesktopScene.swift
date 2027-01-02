import Foundation
import AxiomDocument
import AxiomMath
import AxiomPlot

/// Only retained mathematical samples cross the pipe. The desktop maps world
/// coordinates to physical pixels, and never samples a function in C++.
struct DesktopScene: Encodable {
    struct Row: Encodable {
        let id: UUID
        let kind: BlockKind
        let title: String
        let source: String
        let plotKind: String?
        let enabled: Bool
        let style: BlockStyle
        let interval: Double?
        var ast: MathExpression?
        var value: String?
        var exact: Bool?
        var error: String?
        var range: SourceSpan?
        var notes: [String] = []
        var slider: ResolvedSlider?
        var table: TableData?
        var assetName: String?
        var chart: TableChartResult?
        var interaction: PlotInteractionDescription?

        init(_ block: MathBlock, evaluation: BlockEvaluation?, parser: MathTypesettingContext) {
            id = block.id; kind = block.kind; title = block.title; enabled = block.enabled
            style = block.style; plotKind = block.plotKind; interval = block.timerInterval
            value = evaluation?.text; error = evaluation?.error; range = evaluation?.sourceRange
            exact = evaluation?.value?.isExact; notes = evaluation?.notes ?? []
            table = block.table; assetName = block.asset?.name
            if let table { source = DelimitedText.encode(table, delimiter: "\t") }
            else if let slider = block.slider { source = slider.variable }
            else { source = block.source }
            if [.expression,.plot2D,.plot3D].contains(kind), source.utf8.count <= 16_384 {
                ast = try? parser.expression(source)
            }
        }
    }

    let revision: UUID
    let selected: UUID?
    let path: String?
    let title: String
    let dirty: Bool
    let canUndo: Bool
    let canRedo: Bool
    let playing: Bool
    let mode: WorkspaceMode
    let settings: WorkspaceSettings
    let camera: CameraConfiguration?
    var rows: [Row] = []
    var layers: [DesktopLayer] = []
    var diagnostics: [String]
    var features: [FunctionFeaturePoint] = []
    var analysisError: String?
    var derivative: String?
    var conditions: [String]?

    /// Match only inputs that determine a retained plot. Never reuse engines,
    /// AST contexts, or sampled vertices across changes to data or definitions.
    static func compatible(_ before: WorkspaceDocument, _ after: WorkspaceDocument) -> Bool {
        var s = before.settings, t = after.settings
        s.camera3D = nil; t.camera3D = nil
        s.showGrid = true; t.showGrid = true
        let data: (MathBlock) -> Bool = { ![.plot2D,.plot3D,.note,.image].contains($0.kind) }
        return before.id == after.id && before.variables == after.variables && before.mode == after.mode &&
            before.actionState == after.actionState && s == t && before.blocks.filter(data) == after.blocks.filter(data)
    }

    init(_ snapshot: WorkspaceSessionSnapshot, selected: UUID?, pristine: UUID,
         service: AutomationService, reuse: (WorkspaceDocument, DesktopScene)? = nil, recovered: Bool = false) {
        let doc = snapshot.document
        revision = doc.revision; path = snapshot.path; title = doc.title
        dirty = recovered || snapshot.dirty && doc.revision != pristine
        canUndo = snapshot.canUndo; canRedo = snapshot.canRedo
        playing = snapshot.sliderRunning || snapshot.timerRunning
        mode = doc.mode; settings = doc.settings; self.selected = selected
        var view = try? WorkspaceCameras.get(in: doc).camera
        if let active = view { view?.orientation = try? WorkspaceCameras.orientation(for: active) }
        camera = view
        let evaluation = WorkspaceEvaluator.evaluate(doc)
        diagnostics = evaluation.diagnostics + [snapshot.lastSliderError,snapshot.lastTimerError].compactMap { $0 }
        let context = MathTypesettingContext(document: doc)
        let planar = PlotBounds2D(xMin: settings.xMin, xMax: settings.xMax, yMin: settings.yMin, yMax: settings.yMax)
        let spatial = PlotBounds3D(xMin: settings.xMin, xMax: settings.xMax, yMin: settings.yMin, yMax: settings.yMax,
                                   zMin: settings.zMin, zMax: settings.zMax)
        let previous = reuse.flatMap { Self.compatible($0.0, doc) ? $0 : nil }
        for block in doc.blocks {
            if [.plot2D, .plot3D].contains(block.kind), let (old, rendered) = previous,
               old.blocks.contains(block), let row = rendered.rows.first(where: { $0.id == block.id }) {
                rows.append(row); layers += rendered.layers.filter { $0.id == block.id }
                continue
            }
            var row = Row(block, evaluation: evaluation.results[block.id], parser: context)
            defer { rows.append(row) }
            guard block.enabled, row.error == nil else { continue }
            do {
                switch block.kind {
                case .slider:
                    row.slider = try WorkspaceSliders.resolve(blockID: block.id, in: doc)
                case .plot2D, .plot3D:
                    if !block.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        layers += try DesktopLayer.plots(block, doc: doc, viewport: planar, space: spatial, row: &row)
                    }
                case .table:
                    if let table = block.table, table.chart != nil {
                        let chart = try TableChartEvaluator.evaluate(table)
                        row.chart = chart
                        var layer = DesktopLayer(id: block.id)
                        layer.add(try StatisticalDataMarks.region(chart, maximumVertices: 1_000_000))
                        layers.append(layer)
                    }
                case .geometry:
                    let group = try WorkspaceGeometryEvaluator.evaluate(blockID: block.id, in: doc)
                    for node in group.geometry.nodes {
                        guard let value = group.values[node.id] else { continue }
                        do {
                            var layer = DesktopLayer(id: block.id)
                            let rendered = try PlanarPrimitiveGeometry.render(value, bounds: planar)
                            try layer.add(rendered)
                            layer.node = node.id; layer.label = node.label
                            if case .freePoint = node.construction { layer.movable = true }
                            layers.append(layer)
                        } catch { row.notes.append(node.label + " · " + error.localizedDescription) }
                    }
                default: break
                }
            } catch { row.error = error.localizedDescription }
        }
        // A selection on a note/slider must not remove intersections from the
        // canvas. Start with the active ordinary graph, or the first visible one.
        guard !playing else { return }
        let graphRows = rows.filter { $0.kind == .plot2D && $0.enabled && $0.chart == nil && $0.error == nil }
        guard let graph = graphRows.first(where: { $0.id == selected }) ?? graphRows.first else { return }
        do {
            let info = try service.analyze(["document": .from(doc), "blockID": .string(graph.id.uuidString)])
            let report = try info.decode(FunctionFeatureAnalysis.self)
            features = report.comparisons.flatMap(\.points) + report.keyPoints
            derivative = report.derivative
            conditions = report.domainConditions
            if let issue = report.comparisons.compactMap(\.diagnostic).first { analysisError = issue }
        } catch { analysisError = error.localizedDescription }
    }
}
