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

    private let formats: [(String, String)] = [
        ("axiom", "Axiom 文档 · 完整可编辑"), ("json", "JSON · 完整可编辑"),
        ("markdown", "Markdown · 含完整可编辑源数据"), ("latex", "LaTeX · 数学表达式"),
        ("mathml", "MathML · 当前表达式"), ("csv", "CSV · 当前数据表"), ("tsv", "TSV · 当前数据表"),
        ("svg", "SVG · 当前二维图形"), ("pdf", "PDF · 当前二维图形"), ("png", "PNG · 当前二维图形")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("导出工作区").font(.title2)
            Picker("格式", selection: $format) {
                ForEach(formats, id: \.0) { Text($0.1).tag($0.0) }
            }
            Text(["svg", "pdf", "png"].contains(format)
                 ? "图形输出用于展示和打印，不保留可计算的文档结构。请同时保存 Axiom 或 JSON 文档以继续编辑。"
                 : "通用格式的范围显示在格式名称中。Axiom、JSON 和带源数据的 Markdown 可保留完整工作区。")
                .font(.callout).foregroundStyle(.secondary)
            if ["svg", "pdf", "png", "mathml"].contains(format) {
                Text("当前表达式：\(renderExpression ?? "请先选择一条表达式或二维图像")")
                    .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
            }
            if ["csv", "tsv"].contains(format) {
                Text(exportTable.map { $0.title.isEmpty ? "当前表格：\($0.table?.rows.count ?? 0) 行" : "当前表格：\($0.title)" }
                     ?? "请先在工作区选择要导出的数据表。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if let message { Text(message).font(.callout).textSelection(.enabled) }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if exporting { ProgressView().controlSize(.small) }
                Button("选择保存位置…") { save() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(exporting || (["svg", "pdf", "png", "mathml"].contains(format) && renderExpression == nil)
                              || (["csv", "tsv"].contains(format) && exportTable == nil))
            }
        }
        .padding(24).frame(width: 580)
    }

    private var renderExpression: String? {
        if let block = selectedBlock, [.expression, .plot2D].contains(block.kind), !block.source.isEmpty { return block.source }
        guard workspace.blocks.count == 1, let block = workspace.blocks.first,
              [.expression, .plot2D].contains(block.kind), !block.source.isEmpty else { return nil }
        return block.source
    }

    private var exportTable: MathBlock? {
        if let block = selectedBlock, block.kind == .table, block.table != nil { return block }
        guard workspace.blocks.count == 1, let block = workspace.blocks.first,
              block.kind == .table, block.table != nil else { return nil }
        return block
    }

    private func save() {
        let fileExtension = ["markdown":"md", "latex":"tex", "mathml":"mml"][format] ?? format
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (workspace.title == "Untitled" ? "Axiom" : workspace.title) + "." + fileExtension
        panel.allowedContentTypes = [UTType(filenameExtension: fileExtension) ?? .data]
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let snapshot = workspace, selectedFormat = format, expression = renderExpression, tableID = exportTable?.id
            exporting = true
            Task {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let result = await Task.detached(priority: .userInitiated) {
                    Result {
                        var arguments: [String: JSONValue] = ["format": .string(selectedFormat), "destination": .string(url.path),
                            "document": try .from(snapshot), "overwrite": .bool(true),
                            "bounds": .object(["xMin": .number(snapshot.settings.xMin), "xMax": .number(snapshot.settings.xMax),
                                               "yMin": .number(snapshot.settings.yMin), "yMax": .number(snapshot.settings.yMax)])]
                        if ["svg", "pdf", "png", "mathml"].contains(selectedFormat), let expression { arguments["expression"] = .string(expression) }
                        if ["csv", "tsv"].contains(selectedFormat), let tableID { arguments["blockID"] = .string(tableID.uuidString) }
                        return try AutomationService().execute(AutomationRequest(operation: "export", arguments: arguments))
                    }
                }.value
                switch result {
                case .success: dismiss()
                case .failure(let error): message = error.localizedDescription
                }
                exporting = false
            }
        }
    }
}
#endif
