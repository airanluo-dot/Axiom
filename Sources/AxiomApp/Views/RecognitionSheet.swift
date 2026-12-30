#if os(macOS)
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import Observation
import AxiomDocument
import AxiomAutomation
import AxiomRecognition

struct RecognitionSheet: View {
    @Environment(\.dismiss) private var dismiss
    var workspace: WorkspaceDocument
    var insert: (String) -> Void
    @State private var image: NSImage?
    @State private var recognized = ""
    @State private var notice = "导入公式照片，或用鼠标与触控板书写。识别在本机完成。"
    @State private var isRecognizing = false
    @State private var isDrawing = false
    @State private var drawing = HandwritingModel()
    @State private var recognitionToken = UUID()
    @State private var recognitionTask: Task<Void, Never>?
    @State private var recognitionResult: RecognitionResult?
    @State private var validation = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("识别与校正公式", systemImage: "text.viewfinder").font(.title2)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack {
                Button("打开图片…", systemImage: "photo") { chooseImage() }.disabled(isRecognizing)
                Toggle("手写", isOn: $isDrawing).toggleStyle(.button).disabled(isRecognizing)
                if isDrawing {
                    Button("清除", systemImage: "eraser") { drawing.clear() }.disabled(isRecognizing)
                    Menu("笔迹文件", systemImage: "doc") {
                        Button("导入笔迹 JSON…") { importStrokes() }
                        Button("保存笔迹 JSON…") { exportStrokes() }.disabled(drawing.strokes.isEmpty)
                    }.disabled(isRecognizing)
                    Button("识别笔迹", systemImage: "text.viewfinder") {
                        recognize(.strokes(drawing.portableDrawing))
                    }.disabled(drawing.strokes.isEmpty || isRecognizing)
                }
                Spacer()
                if isRecognizing {
                    ProgressView().controlSize(.small)
                    Button("取消") { cancelRecognition() }
                }
            }
            Group {
                if isDrawing { HandwritingCanvas(model: drawing).allowsHitTesting(!isRecognizing) }
                else if let image { Image(nsImage: image).resizable().scaledToFit() }
                else { ContentUnavailableView("导入公式图片", systemImage: "photo", description: Text("支持 PNG、JPEG、HEIC 等系统图片格式。")) }
            }
            .frame(maxWidth: .infinity, minHeight: 220, maxHeight: 280)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            Text(notice).font(.callout).foregroundStyle(.secondary)
            if let result = recognitionResult {
                DisclosureGroup("识别原文与候选") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(result.engineVersion).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            ForEach(Array(result.lines.enumerated()), id: \.offset) { _, line in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(line.text).textSelection(.enabled)
                                        Spacer()
                                        if let confidence = line.confidence { Text(confidence, format: .percent.precision(.fractionLength(0))).font(.caption).foregroundStyle(.secondary) }
                                        Button("使用") { recognized = line.text }.controlSize(.small)
                                    }
                                    ForEach(Array(line.alternatives.enumerated()), id: \.offset) { _, alternative in
                                        Button(alternative) { recognized = alternative }.buttonStyle(.link)
                                    }
                                }
                            }
                            if result.sourceDrawing != nil {
                                Text("系统未提供笔迹文字的置信度。原始笔迹可保存为开放 JSON，并由 Agent 调用同一识别模块。")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 130)
                }
            }
            Text("确认识别结果").font(.headline)
            Text("文字识别可能丢失分数线、上下标和空间结构。请在插入前校正；计算结果由数学引擎独立验证。")
                .font(.caption).foregroundStyle(.secondary)
            FormulaEditor(source: $recognized)
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor)))
            HStack {
                if !recognized.isEmpty { Text(validation).font(.callout).textSelection(.enabled) }
                Spacer()
                Button("插入表达式") { insert(recognized); dismiss() }
                    .buttonStyle(.borderedProminent)
                    .disabled(recognized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isRecognizing)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 760)
        .task(id: recognized) { await validate() }
        .task(id: workspace.revision) { await validate() }
        .onDisappear { cancelRecognition() }
    }

    private func validate() async {
        guard !recognized.isEmpty else { validation = ""; return }
        do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
        var candidate = workspace
        let expression = MathBlock(kind: .expression, source: recognized)
        candidate.blocks.append(expression)
        let snapshot = candidate
        let worker = Task.detached(priority: .userInitiated) { WorkspaceEvaluator.evaluate(snapshot).results[expression.id] }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled, workspace.revision == snapshot.revision, recognized == expression.source, let result else { return }
        validation = result.error ?? (["计算：" + result.text] + result.notes).joined(separator: "\n")
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 64 * 1024 * 1024 else { throw RecognitionError.resourceLimit("识别图片不能超过 64 MiB。") }
                let data = try Data(contentsOf: url)
                image = NSImage(data: data)
                isDrawing = false
                recognize(.image(data))
            } catch { notice = error.localizedDescription }
        }
    }

    private func importStrokes() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 64 * 1024 * 1024 else { throw RecognitionError.resourceLimit("笔迹文件不能超过 64 MiB。") }
                let value = try JSONDecoder().decode(StrokeDrawing.self, from: Data(contentsOf: url)).validated()
                drawing.load(value)
                isDrawing = true
                notice = "已载入 \(value.strokes.count) 个原始笔画。"
            } catch { notice = error.localizedDescription }
        }
    }

    private func exportStrokes() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Axiom-Strokes.json"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(drawing.portableDrawing.validated()).write(to: url, options: .atomic)
                notice = "笔迹已保存为开放 JSON，包含坐标、时间和笔画标识。"
            } catch { notice = error.localizedDescription }
        }
    }

    private enum Source: Sendable { case image(Data), strokes(StrokeDrawing) }

    private func recognize(_ source: Source) {
        recognitionTask?.cancel()
        isRecognizing = true
        let token = UUID()
        recognitionToken = token
        recognitionTask = Task {
            do {
                let result: RecognitionResult
                switch source {
                case .image(let data): result = try await AxiomRecognitionEngine.recognizeImage(data)
                case .strokes(let value): result = try await AxiomRecognitionEngine.recognizeStrokes(value)
                }
                guard !Task.isCancelled, recognitionToken == token else { return }
                recognitionResult = result
                recognized = result.text
                notice = result.text.isEmpty ? "未识别到文字。请检查图片清晰度或重新书写。" : "识别已返回文字候选，请校对公式的符号与布局后插入。"
            } catch is CancellationError {
                if recognitionToken == token { notice = "识别已取消。" }
            } catch { if recognitionToken == token { notice = error.localizedDescription } }
            guard recognitionToken == token else { return }
            isRecognizing = false
            recognitionTask = nil
        }
    }

    private func cancelRecognition() {
        recognitionToken = UUID()
        recognitionTask?.cancel()
        recognitionTask = nil
        if isRecognizing { notice = "识别已取消。" }
        isRecognizing = false
    }
}

@MainActor @Observable
final class HandwritingModel {
    var strokes: [RecognitionStroke] = []
    var current: [RecognitionPoint] = []
    private var currentStart: Date?
    var portableDrawing: StrokeDrawing { StrokeDrawing(strokes: strokes) }

    func append(_ location: CGPoint, at date: Date) {
        if currentStart == nil { currentStart = date }
        let elapsed = max(current.last?.time ?? 0, date.timeIntervalSince(currentStart ?? date))
        current.append(RecognitionPoint(x: Double(location.x), y: Double(location.y), time: max(0, elapsed)))
    }

    func finish() {
        if !current.isEmpty { strokes.append(RecognitionStroke(createdAt: currentStart, points: current)) }
        current = []
        currentStart = nil
    }

    func clear() { strokes = []; current = []; currentStart = nil }
    func load(_ drawing: StrokeDrawing) { strokes = drawing.strokes; current = []; currentStart = nil }
}

private struct HandwritingCanvas: View {
    var model: HandwritingModel
    var body: some View {
        Canvas { context, _ in
            for stroke in model.strokes.map(\.points) + [model.current] where !stroke.isEmpty {
                if stroke.count == 1, let point = stroke.first {
                    context.fill(Path(ellipseIn: CGRect(x: point.x - 1.25, y: point.y - 1.25, width: 2.5, height: 2.5)), with: .color(.primary))
                } else {
                    var path = Path()
                    path.move(to: CGPoint(x: stroke[0].x, y: stroke[0].y))
                    for point in stroke.dropFirst() { path.addLine(to: CGPoint(x: point.x, y: point.y)) }
                    context.stroke(path, with: .color(.primary), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
            model.append(value.location, at: value.time)
        }.onEnded { value in
            model.append(value.location, at: value.time)
            model.finish()
        })
        .clipped()
        .accessibilityLabel("手写公式区域")
        .accessibilityValue("\(model.strokes.count) 个笔画")
        .accessibilityHint("可用鼠标或触控板书写；也可选择打开图片、导入笔迹 JSON 或直接输入公式。")
    }
}
#endif
