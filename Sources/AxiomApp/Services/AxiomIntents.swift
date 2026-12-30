#if os(macOS)
import AppIntents
import UniformTypeIdentifiers
import Foundation
import AxiomAutomation
import AxiomDocument

struct CalculateExpressionIntent: AppIntent {
    static let title: LocalizedStringResource = "使用 Axiom 计算"
    static let description = IntentDescription("离线计算表达式，并返回同一数学引擎生成的结果。")
    static let openAppWhenRun = false

    @Parameter(title: "表达式") var expression: String

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let result = try AutomationService().execute(AutomationRequest(operation: "evaluate", arguments: ["expression": .string(expression)]))
        let text = try result["text"].stringValue ?? result.json()
        return .result(value: text)
    }
}

struct ExecuteAxiomRequestIntent: AppIntent {
    static let title: LocalizedStringResource = "执行 Axiom 运算请求"
    static let description = IntentDescription("执行文档、数学、绘图、导入导出或批量操作的结构化请求。请求与 CLI、MCP 使用相同的 operation 和 arguments。")
    static let openAppWhenRun = false

    @Parameter(title: "请求 JSON") var requestJSON: String

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let request = try JSONDecoder().decode(AutomationRequest.self, from: Data(requestJSON.utf8))
        let value = try AutomationService().execute(request)
        return .result(value: try value.json(pretty: true))
    }
}

struct CreateAxiomDocumentIntent: AppIntent {
    static let title: LocalizedStringResource = "创建 Axiom 文档"
    static let description = IntentDescription("创建可编辑的数学文档文件，可传给快捷指令中的存储文件或共享操作。")
    static let openAppWhenRun = false

    @Parameter(title: "标题", default: "未命名") var documentTitle: String
    @Parameter(title: "初始表达式", default: "") var expression: String

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        var document = WorkspaceDocument(title: documentTitle)
        if !expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            document.blocks.append(MathBlock(kind: .expression, source: expression))
        }
        let safeName = documentTitle.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return .result(value: IntentFile(data: try DocumentCodec.encode(document), filename: (safeName.isEmpty ? "Axiom" : safeName) + ".axiom", type: .axiomWorkspace))
    }
}

struct AppendAxiomExpressionIntent: AppIntent {
    static let title: LocalizedStringResource = "向 Axiom 文档添加表达式"
    static let description = IntentDescription("读取工作区文件，添加表达式，返回修改后的可编辑文件。")
    static let openAppWhenRun = false

    @Parameter(title: "Axiom 文档", supportedContentTypes: [.json, .axiomWorkspace]) var input: IntentFile
    @Parameter(title: "表达式") var expression: String

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let url = input.fileURL
        let access = url?.startAccessingSecurityScopedResource() ?? false
        defer { if access { url?.stopAccessingSecurityScopedResource() } }
        var document = try DocumentCodec.decode(input.data)
        document.blocks.append(MathBlock(kind: .expression, source: expression))
        document.revision = UUID()
        return .result(value: IntentFile(data: try DocumentCodec.encode(document), filename: input.filename, type: .axiomWorkspace))
    }
}

struct AxiomShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CalculateExpressionIntent(), phrases: ["使用 \(.applicationName) 计算"],
                    shortTitle: "计算表达式", systemImageName: "function")
        AppShortcut(intent: CreateAxiomDocumentIntent(), phrases: ["创建 \(.applicationName) 文档"],
                    shortTitle: "创建数学文档", systemImageName: "doc.badge.plus")
    }
}
#endif
