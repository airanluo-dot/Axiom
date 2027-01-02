#if os(macOS)
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AxiomDocument
import AxiomAutomation

struct ExportWorkspaceSheet: View {
    @Environment(\.dismiss) private var dismiss
    var workspace: WorkspaceDocument
    var selectedBlock: MathBlock?
    @State private var format = "axiom"
    @State private var exporting = false
    @State private var message: String?
    @State private var renderScope = "workspace"
    @State private var exportTask: Task<Void, Never>?
    @State private var exportToken = UUID()
    @State private var savePanel: NSSavePanel?

    private let formats: [(String, String)] = [
        ("axiom", "Axiom 文档 · 完整可编辑"), ("json", "JSON · 完整可编辑"),
        ("markdown", "Markdown · 含完整可编辑源数据"), ("latex", "LaTeX · 含完整可编辑源数据"),
        ("mathml", "MathML · 当前表达式"), ("csv", "CSV · 当前数据表"), ("tsv", "TSV · 当前数据表"),
        ("svg", "SVG · 当前二维图形或统计图"), ("pdf", "PDF · 工作区或当前图形"), ("png", "PNG · 工作区或当前图形")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("导出工作区").font(.title2)
            Picker("格式", selection: $format) {
                ForEach(formats, id: \.0) { Text($0.1).tag($0.0) }
            }.disabled(exporting)
            if ["pdf", "png"].contains(format) {
                Picker("导出范围", selection: $renderScope) {
                    Text("完整工作区").tag("workspace")
                    Text("当前二维图形").tag("selection")
                }.pickerStyle(.segmented).disabled(exporting)
            }
            Text(["svg", "pdf", "png"].contains(format)
                 ? "图形输出用于展示和打印，不保留可计算的文档结构。请同时保存 Axiom 或 JSON 文档以继续编辑。"
                 : "通用格式的范围显示在格式名称中。Axiom、JSON 和带源数据的 Markdown、LaTeX 可保留完整工作区。")
                .font(.callout).foregroundStyle(.secondary)
            if needsExpression {
                Text("当前表达式：\(renderExpression ?? "请先选择一条表达式或二维图像")")
                    .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
            }
            if format == "svg", let chartTable {
                Text("当前统计图：\(chartTable.title.isEmpty ? "数据表" : chartTable.title)")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if ["csv", "tsv"].contains(format) {
                Text(exportTable.map { $0.title.isEmpty ? "当前表格：\($0.table?.rows.count ?? 0) 行" : "当前表格：\($0.title)" }
                     ?? "请先在工作区选择要导出的数据表。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if let message { Text(message).font(.callout).textSelection(.enabled) }
            HStack {
                Button("取消") { cancelExport(); dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if exporting { ProgressView().controlSize(.small) }
                Button("选择保存位置…") { save() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(exporting || (needsExpression && renderExpression == nil)
                              || (["csv", "tsv"].contains(format) && exportTable == nil))
            }
        }
        .padding(24).frame(width: 580)
        .onDisappear { cancelExport() }
    }

    private var renderExpression: String? {
        if let block = selectedBlock, [.expression, .plot2D].contains(block.kind), !block.source.isEmpty { return block.source }
        guard workspace.blocks.count == 1, let block = workspace.blocks.first,
              [.expression, .plot2D].contains(block.kind), !block.source.isEmpty else { return nil }
        return block.source
    }
    private var needsExpression: Bool {
        format == "mathml" || (format == "svg" && chartTable == nil) || (["pdf", "png"].contains(format) && renderScope == "selection")
    }
    private var renderBlockID: UUID? {
        guard needsExpression else { return nil }
        if let block = selectedBlock, [.expression, .plot2D].contains(block.kind), !block.source.isEmpty { return block.id }
        return workspace.blocks.count == 1 ? workspace.blocks.first?.id : nil
    }

    private var exportTable: MathBlock? {
        if let block = selectedBlock, block.kind == .table, block.table != nil { return block }
        guard workspace.blocks.count == 1, let block = workspace.blocks.first,
              block.kind == .table, block.table != nil else { return nil }
        return block
    }

    private var chartTable: MathBlock? {
        guard let block = exportTable, block.table?.chart != nil else { return nil }
        return block
    }

    private func save() {
        guard !exporting else { return }
        // Freeze the selected document, format and block together before the
        // save panel opens, so its extension always describes the actual export.
        let snapshot = workspace, selectedFormat = format, expression = needsExpression ? renderExpression : nil
        let blockID = ["csv", "tsv"].contains(format) ? exportTable?.id : format == "svg" && chartTable != nil ? chartTable?.id : renderBlockID
        let token = UUID()
        exportToken = token; exporting = true; message = nil
        let fileExtension = ["markdown":"md", "latex":"tex", "mathml":"mml"][format] ?? format
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (workspace.title == "Untitled" ? "Axiom" : workspace.title) + "." + fileExtension
        panel.allowedContentTypes = [UTType(filenameExtension: fileExtension) ?? .data]
        panel.canCreateDirectories = true
        savePanel = panel
        panel.begin { response in
            guard exportToken == token else { return }
            savePanel = nil
            guard response == .OK, let url = panel.url else { exporting = false; return }
            exportTask = Task {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let worker = Task.detached(priority: .userInitiated) {
                    Result {
                        var arguments: [String: JSONValue] = ["format": .string(selectedFormat), "destination": .string(url.path),
                            "document": try .from(snapshot), "overwrite": .bool(true),
                            "bounds": .object(["xMin": .number(snapshot.settings.xMin), "xMax": .number(snapshot.settings.xMax),
                                               "yMin": .number(snapshot.settings.yMin), "yMax": .number(snapshot.settings.yMax)])]
                        if ["svg", "pdf", "png", "mathml"].contains(selectedFormat), let expression { arguments["expression"] = .string(expression) }
                        if let blockID { arguments["blockID"] = .string(blockID.uuidString) }
                        return try AutomationService().execute(AutomationRequest(operation: "export", arguments: arguments))
                    }
                }
                let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, exportToken == token else { return }
                exportTask = nil; exporting = false
                switch result {
                case .success: dismiss()
                case .failure(is CancellationError): break
                case .failure(let error): message = error.localizedDescription
                }
            }
        }
    }

    private func cancelExport() {
        exportToken = UUID()
        exportTask?.cancel()
        exportTask = nil
        let panel = savePanel
        savePanel = nil
        panel?.cancel(nil)
        exporting = false
    }
}
#endif
