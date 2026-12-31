import Foundation
import AxiomAutomation
import AxiomDocument
import AxiomMath
import AxiomPlot

/// The user chooses the role. Editing, reviewing or loading an equation never
/// changes the role of an existing document block implicitly.
enum NativeFormulaDestination: String, Codable, Sendable {
    case expression, plot2D

    func block(source: String, column: Int, in document: WorkspaceDocument) -> MathBlock {
        var block = MathBlock(kind: self == .plot2D ? .plot2D : .expression, source: source, column: column)
        // Pick a distinct initial color before editing. Subsequent conversions
        // and opening a saved file must leave the chosen style untouched.
        let palette = ["#0A84FF", "#FF9500", "#AF52DE", "#248A3D", "#E5484D", "#008C95"]
        let assigned = document.blocks.filter { $0.kind == .plot2D || $0.kind == .expression }
        let used = Set(assigned.map { String($0.style.color.prefix(7)).uppercased() })
        block.style.color = palette.first { !used.contains($0) } ?? palette[assigned.count % palette.count]
        return block
    }
}

enum NativePlotWorkflow {
    enum Inspection: Sendable {
        case function(FunctionFeatureAnalysis)
        case points(PlotInteractionDescription)
        case statistics(PlotSeries<StatisticalPlotGeometry>)
    }

    /// A fixed point is a location, not a scalar function. Ask the same
    /// document-aware interaction service used by the visible graph and
    /// helpers, preserving list paths, inferred targets and locked axes.
    static func inspect(_ block: MathBlock, in document: WorkspaceDocument) throws -> Inspection {
        if block.kind == .plot2D, WorkspacePlotter.relation(block.source) == nil {
            let prepared = try WorkspaceStatisticalPlotter.prepare(source: block.source, document: document)
            if let plan = prepared.statisticalPlan {
                return .statistics(try WorkspaceStatisticalPlotter.series2D(plan: plan,
                    options: StatisticalPlotOptions(configuration: block.statisticalPlot)))
            }
            let details = try? WorkspacePlotInteractions.describe(blockID: block.id, in: document, preparedEngine: prepared.engine)
            try Task.checkCancellation()
            if let details, !details.members.isEmpty, details.members.allSatisfy({ $0.point != nil }) {
                return .points(details)
            }
        }
        return .function(try analysis(for: block.id, in: document))
    }

    static func statisticalTitle(_ kind: MathStatisticalPlot.Kind, bilingual: Bool) -> String {
        switch kind {
        case .histogram: return bilingual ? "直方图 / Histogram" : "直方图"
        case .dotplot: return bilingual ? "点图 / Dot plot" : "点图"
        case .boxplot: return bilingual ? "箱线图 / Box plot" : "箱线图"
        }
    }

    /// A one-axis keyboard gesture must not reproject either coordinate
    /// through screen pixels. In particular, the other axis can be exact.
    static func keyboardDestination(_ point: Point2D, x: Double, y: Double, bounds: PlotBounds2D) -> Point2D {
        Point2D(x: x == 0 ? point.x : point.x + x * (bounds.xMax - bounds.xMin) / 100,
                y: y == 0 ? point.y : point.y + y * (bounds.yMax - bounds.yMin) / 100)
    }

    /// Offer an explicit transfer to the shared plotter without consuming a
    /// variable definition, a function declaration or a Boolean equality.
    /// The plotter reports syntax, domain and sampling errors itself.
    static func converted(_ block: MathBlock) -> MathBlock? {
        guard block.kind == .expression, block.enabled, block.isValueDefinition != true,
              canPlot(block.source) else { return nil }
        var graph = block
        graph.kind = .plot2D
        graph.isValueDefinition = nil
        return graph
    }

    static func canPlot(_ source: String) -> Bool {
        // Inline fits can publish parameters used by other blocks even
        // without an assignment. Keep them in WorkspaceRegressions.
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !source.contains("~"), !source.contains("∼"), !source.contains("\\sim") else { return false }
        guard let relation = WorkspacePlotter.relation(source) else { return true }
        guard !relation.lhs.isEmpty, !relation.rhs.isEmpty, !relation.rhs.hasPrefix("="),
              !relation.lhs.hasSuffix("!"), relation.op != "==" else { return false }
        guard relation.op == "=" else { return true }
        if let name = try? MathEngine.validatedIdentifier(relation.lhs) {
            return ["x", "y", "r"].contains(name)
        }
        return WorkspaceEvaluator.declaredFunctionName(in: source) == nil
    }

    private static func isActiveGraph(_ block: MathBlock) -> Bool {
        block.enabled && block.kind == .plot2D &&
            !block.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func restoredSelection(_ selectedID: UUID?, in document: WorkspaceDocument) -> UUID? {
        if let selectedID, document.blocks.contains(where: { $0.id == selectedID }) { return selectedID }
        return document.blocks.first(where: isActiveGraph)?.id ?? (selectedID == nil ? nil : document.blocks.first?.id)
    }

    /// A fresh window with only graphs can show them immediately. An explicit
    /// scene choice, including notebook view, always wins over this default.
    static func opensInPlotView(_ document: WorkspaceDocument) -> Bool {
        document.blocks.allSatisfy { $0.kind == .plot2D } && document.blocks.contains(where: isActiveGraph)
    }

    /// Use the same operation, captured bindings, limits and original
    /// equations as CLI and MCP. No intersections are inferred from pixels.
    static func analysis(for blockID: UUID, in document: WorkspaceDocument) throws -> FunctionFeatureAnalysis {
        let value = try AutomationService().execute(AutomationRequest(operation: "analyze", arguments: [
            "document": try .from(document), "blockID": .string(blockID.uuidString)
        ]))
        return try value.decode(FunctionFeatureAnalysis.self)
    }

    static func graphAnalysisJSON(_ index: Int, in document: WorkspaceDocument) throws -> String {
        let graphs = document.blocks.filter(isActiveGraph)
        guard index > 0, index <= graphs.count else {
            throw AutomationError.invalidArgument("请选择文档中已启用的非空二维图形。序号从 1 开始。")
        }
        let report = try analysis(for: graphs[index - 1].id, in: document)
        return try JSONValue.from(report).json(pretty: true)
    }

    /// Review graph drafts as graph input, instead of evaluating y or x as a
    /// missing scalar variable. This bounded preview never edits the document.
    static func preview(_ source: String, in document: WorkspaceDocument,
                        statisticalConfiguration: StatisticalPlotConfiguration? = nil) throws -> String {
        let settings = document.settings
        let options = try StatisticalPlotOptions(configuration: statisticalConfiguration)
        let result = try AutomationService().execute(AutomationRequest(operation: "plot2d", arguments: [
            "document": try .from(document), "expression": .string(source), "statisticalOptions": try .from(options),
            "bounds": .object(["xMin": .number(settings.xMin), "xMax": .number(settings.xMax),
                               "yMin": .number(settings.yMin), "yMax": .number(settings.yMax)]),
            "samples": .number(64), "resolution": .number(32), "maximumEvaluations": .number(50_000)
        ]))
        if result["kind"].stringValue == "statistical" {
            let geometry = try result["statistical"].decode(StatisticalPlotGeometry.self)
            return "已读取 \(geometry.source.data.count) 个观测值，生成\(statisticalTitle(geometry.source.kind, bilingual: false))。请对照原稿核对数据。"
        }
        if let segments = result["curve"]["segments"].arrayValue {
            let count = segments.reduce(0) { $0 + ($1.arrayValue?.count ?? 0) }
            return count == 0 ? "当前范围内未得到曲线采样点。" : "当前范围内已采样 \(count) 个点。请对照原稿核对公式。"
        }
        if let polygons = result["region"]["polygons"].arrayValue {
            return "当前范围内采样得到 \(polygons.count) 个填充区域片段。请核对不等号。"
        }
        let series = result["kind"].stringValue == "primitiveSeries" ? result["primitive"]["series"] : result["series"]
        guard let members = series["members"].arrayValue else {
            throw AutomationError.invalidArgument("无法读取二维图形预览结果。")
        }
        let available = members.filter { $0["geometry"] != .null }.count
        let summary = "已得到 \(available)/\(members.count) 个图形分量的几何数据。"
        if let failure = members.first(where: { $0["geometry"] == .null }) {
            let diagnostic = failure["componentError"]["message"].stringValue ?? failure["diagnostics"].arrayValue?.first?.stringValue
            return summary + (diagnostic ?? "部分分量未得到采样数据。")
        }
        return summary
    }
}
