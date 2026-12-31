#if os(macOS)
import AppIntents
import UniformTypeIdentifiers
import Foundation
import AxiomAutomation
import AxiomDocument
import AxiomRecognition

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
        let value = try await AutomationService().executeAsync(request)
        return .result(value: try value.json(pretty: true))
    }
}

struct RecognizeAxiomImageIntent: AppIntent {
    static let title: LocalizedStringResource = "使用 Axiom 识别图片文字"
    static let description = IntentDescription("在本机识别图片文字，返回包含候选、位置、实际置信度和引擎版本的 JSON。二维公式布局需要校正，计算必须单独执行。")
    static let openAppWhenRun = false

    @Parameter(title: "图片", supportedContentTypes: [.image]) var input: IntentFile

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let url = input.fileURL
        let access = url?.startAccessingSecurityScopedResource() ?? false
        defer { if access { url?.stopAccessingSecurityScopedResource() } }
        let result = try await AxiomRecognitionEngine.recognizeImage(input.data)
        return .result(value: try JSONValue.from(result).json(pretty: true))
    }
}

struct RecognizeAxiomFormulaImageIntent: AppIntent {
    static let title: LocalizedStringResource = "使用 Axiom 识别公式图片"
    static let description = IntentDescription("使用随应用提供的离线模型生成公式 LaTeX 候选。返回原始 token、完成状态、模型来源和校正提示的 JSON；多条公式需要选定区域，计算必须单独执行。")
    static let openAppWhenRun = false

    @Parameter(title: "公式图片", supportedContentTypes: [.image]) var input: IntentFile

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let url = input.fileURL
        let access = url?.startAccessingSecurityScopedResource() ?? false
        defer { if access { url?.stopAccessingSecurityScopedResource() } }
        let result = try await AxiomRecognitionEngine.recognizeFormulaImage(input.data)
        return .result(value: try JSONValue.from(result).json(pretty: true))
    }
}

struct RecognizeAxiomStrokesIntent: AppIntent {
    static let title: LocalizedStringResource = "使用 Axiom 识别手写笔迹"
    static let description = IntentDescription("使用 PencilKit 识别开放 JSON 笔迹。分组文字缺失的分式可由本机公式模型另行识别，结果保留笔迹和候选来源，使用前需校正。")
    static let openAppWhenRun = false

    @Parameter(title: "笔迹 JSON", supportedContentTypes: [.json]) var input: IntentFile

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let url = input.fileURL
        let access = url?.startAccessingSecurityScopedResource() ?? false
        defer { if access { url?.stopAccessingSecurityScopedResource() } }
        let drawing = try JSONDecoder().decode(StrokeDrawing.self, from: input.data)
        let result = try await AxiomRecognitionEngine.recognizeStrokes(drawing)
        return .result(value: try JSONValue.from(result).json(pretty: true))
    }
}

struct RecognizeAxiomFormulaDrawingIntent: AppIntent {
    static let title: LocalizedStringResource = "使用 Axiom 识别手写公式"
    static let description = IntentDescription("从开放 JSON 笔迹原生绘制公式图像，再用随应用提供的离线模型返回 LaTeX 候选。返回完整原始笔迹、实际绘制与模型来源、token 和停止状态 JSON。结果必须校正，计算另行执行；此操作不会替代 PencilKit 文字识别。")
    static let openAppWhenRun = false

    @Parameter(title: "公式笔迹 JSON", supportedContentTypes: [.json]) var input: IntentFile
    @Parameter(title: "最大解码步数", default: 1024) var maxSteps: Int
    @Parameter(title: "模型计算时限（秒）", default: 120.0) var timeoutSeconds: Double

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let url = input.fileURL
        let access = url?.startAccessingSecurityScopedResource() ?? false
        defer { if access { url?.stopAccessingSecurityScopedResource() } }
        let drawing = try JSONDecoder().decode(JSONValue.self, from: input.data)
        let request = AutomationRequest(operation: "recognize", arguments: [
            "drawing": drawing, "imageMode": .string("formula"),
            "maxSteps": .number(Double(maxSteps)), "timeoutSeconds": .number(timeoutSeconds)
        ])
        let result = try await AutomationService().executeAsync(request)
        return .result(value: try result.json(pretty: true))
    }
}

struct AnalyzeAxiomGraphIntent: AppIntent {
    static let title: LocalizedStringResource = "分析 Axiom 文档中的函数图形"
    static let description = IntentDescription("按文档顺序选择已启用的二维图形，在保存的范围内分析定义域、零点、极值和与其他函数的交点，返回结构化 JSON。")
    static let openAppWhenRun = false

    @Parameter(title: "Axiom 文档", supportedContentTypes: [.json]) var input: IntentFile
    @Parameter(title: "图形序号（从 1 开始）", default: 1) var graphNumber: Int

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let url = input.fileURL
        let access = url?.startAccessingSecurityScopedResource() ?? false
        defer { if access { url?.stopAccessingSecurityScopedResource() } }
        let document = try DocumentCodec.decode(input.data)
        return .result(value: try NativePlotWorkflow.graphAnalysisJSON(graphNumber, in: document))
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

    // Metadata extraction requires a framework-defined type here. Axiom's
    // exported workspace type conforms to JSON in both UTType and Info.plist.
    @Parameter(title: "Axiom 文档", supportedContentTypes: [.json]) var input: IntentFile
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
