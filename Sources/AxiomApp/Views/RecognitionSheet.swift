#if os(macOS)
import SwiftUI
import AppKit
import ImageIO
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
    @State private var imageData: Data?
    @State private var languageChoice = NativeRecognitionLanguageChoice.automatic
    @State private var customLanguages = ""
    @State private var recognized = ""
    @State private var notice = "导入公式照片，或用鼠标与触控板书写。识别在本机完成。"
    @State private var isRecognizing = false
    @State private var isDrawing = false
    @State private var drawing = HandwritingModel()
    @State private var recognitionToken = UUID()
    @State private var recognitionTask: Task<Void, Never>?
    @State private var recognitionResult: RecognitionResult?
    @State private var recognitionFailure: RecognitionFailure?
    @State private var selectedLayoutID: String?
    @State private var validation = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("识别与校正公式", systemImage: "text.viewfinder").font(.title2)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button("打开图片…", systemImage: "photo") { chooseImage() }.disabled(isRecognizing)
                Toggle("手写", isOn: $isDrawing).toggleStyle(.button).disabled(isRecognizing)
                if !isDrawing, let imageData {
                    Button("识别图片", systemImage: "text.viewfinder") { recognize(.image(imageData)) }
                        .disabled(isRecognizing)
                }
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
            HStack(alignment: .firstTextBaseline) {
                Picker("识别语言", selection: $languageChoice) {
                    ForEach(NativeRecognitionLanguageChoice.allCases, id: \.self) { choice in
                        Text(choice.label).tag(choice)
                    }
                }.pickerStyle(.menu).frame(maxWidth: 260)
                if languageChoice == .custom {
                    TextField("例如 zh-Hant, en-US", text: $customLanguages)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("自定义识别语言，按优先级用逗号分隔")
                }
                Spacer(minLength: 0)
            }.disabled(isRecognizing)
            Text("语言由本机识别引擎验证。自动检测无法运行时，可选择原图实际使用的语言后重试；不会擅自替换为其他语言。")
                .font(.caption).foregroundStyle(.secondary)
            Group {
                if isDrawing { HandwritingCanvas(model: drawing).allowsHitTesting(!isRecognizing) }
                else if let image { RecognitionImagePreview(image: image, highlighted: selectedLayout?.bounds) }
                else { ContentUnavailableView("导入公式图片", systemImage: "photo", description: Text("支持 PNG、JPEG、HEIC 等系统图片格式。")) }
            }
            .frame(maxWidth: .infinity, minHeight: 220, maxHeight: 280)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            Text(notice).font(.callout).foregroundStyle(.secondary)
            if let failure = recognitionFailure {
                DisclosureGroup("识别诊断") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(failure.summary).font(.caption).textSelection(.enabled)
                        Button("保存识别诊断 JSON…") { saveRecognitionFailure(failure) }
                    }
                }
            }
            if let result = recognitionResult {
                DisclosureGroup("识别原文与候选") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(result.engineVersion).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            if let configuration = result.requestConfiguration {
                                Text(configuration.automaticallyDetectsLanguage ? "本次语言：自动检测" : "本次语言：" + configuration.recognitionLanguages.joined(separator: ", "))
                                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            }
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
                            ForEach(Array(result.notes.enumerated()), id: \.offset) { _, note in
                                Text(note).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                            Button("保存识别结果 JSON…") { saveRecognitionResult(result) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 130)
                }
                if let candidates = result.layoutCandidates, !candidates.isEmpty {
                    RecognitionLayoutReview(source: result.layoutSource, candidates: candidates, selectedID: $selectedLayoutID, recognized: $recognized)
                }
            }
            Text("确认识别结果").font(.headline)
            Text("文字与二维布局候选都需要校正。选用候选后请核对高亮区域、运算符及括号；数学引擎能计算表达式，但不能证明识别与原图一致。")
                .font(.caption).foregroundStyle(.secondary)
            FormulaEditor(source: $recognized)
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor)))
                }
            }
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
        .frame(width: 760, height: 760)
        .task(id: recognized) { await validate() }
        .task(id: workspace.revision) { await validate() }
        .onDisappear { cancelRecognition() }
    }

    private var selectedLayout: RecognitionLayoutCandidate? {
        recognitionResult?.layoutCandidates?.first { $0.id == selectedLayoutID }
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
                image = Self.orientedPreview(data)
                imageData = data
                isDrawing = false
                recognize(.image(data))
            } catch { notice = error.localizedDescription }
        }
    }

    private static func orientedPreview(_ data: Data) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let preview = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2_048
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: preview, size: NSSize(width: CGFloat(preview.width), height: CGFloat(preview.height)))
    }

    private func saveRecognitionResult(_ result: RecognitionResult) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Axiom-Recognition.json"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(result).write(to: url, options: .atomic)
                notice = "识别原文、真实位置、布局候选与推断依据已保存；原图片未嵌入此 JSON。"
            } catch { notice = error.localizedDescription }
        }
    }

    private func saveRecognitionFailure(_ failure: RecognitionFailure) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Axiom-Recognition-Diagnostic.json"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(failure).write(to: url, options: .atomic)
                notice = "已保存真实算法版本、语言配置和失败链；原图片未嵌入此 JSON。"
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
        let languages: [String]
        do { languages = try languageChoice.hints(custom: customLanguages) }
        catch { notice = error.localizedDescription; return }
        recognitionTask?.cancel()
        isRecognizing = true
        recognitionResult = nil
        recognitionFailure = nil
        selectedLayoutID = nil
        recognized = ""
        validation = ""
        let token = UUID()
        recognitionToken = token
        recognitionTask = Task {
            do {
                let result: RecognitionResult
                switch source {
                case .image(let data): result = try await AxiomRecognitionEngine.recognizeImage(data, languages: languages)
                case .strokes(let value): result = try await AxiomRecognitionEngine.recognizeStrokes(value, languages: languages)
                }
                guard !Task.isCancelled, recognitionToken == token else { return }
                recognitionResult = result
                recognized = result.text
                notice = result.text.isEmpty ? "未识别到文字。请检查图片清晰度或重新书写。" : "识别已返回文字候选，请校对公式的符号与布局后插入。"
            } catch is CancellationError {
                if recognitionToken == token { notice = "识别已取消。" }
            } catch {
                if recognitionToken == token {
                    if case RecognitionError.nativeFailure(let failure) = error {
                        recognitionFailure = failure
                        notice = languages.isEmpty
                            ? "本机自动语言识别未能完成。可选择明确的语言后重试；实际算法错误保留在识别诊断中。"
                            : "本机文字识别未能完成。实际算法版本、语言配置与错误保留在识别诊断中。"
                    } else { notice = error.localizedDescription }
                }
            }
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

private struct RecognitionImagePreview: View {
    var image: NSImage
    var highlighted: RecognitionBounds?
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Image(nsImage: image).resizable().scaledToFit().frame(width: proxy.size.width, height: proxy.size.height)
                if let highlighted {
                    Canvas { context, size in
                        guard image.size.width > 0, image.size.height > 0 else { return }
                        let scale = min(size.width / image.size.width, size.height / image.size.height)
                        let width = image.size.width * scale, height = image.size.height * scale
                        let frame = CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
                        let box = CGRect(x: frame.minX + CGFloat(highlighted.x) * frame.width,
                                         y: frame.minY + CGFloat(1 - highlighted.y - highlighted.height) * frame.height,
                                         width: CGFloat(highlighted.width) * frame.width, height: CGFloat(highlighted.height) * frame.height)
                        context.fill(Path(box), with: .color(.accentColor.opacity(0.12)))
                        context.stroke(Path(box), with: .color(.accentColor), style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                    }.allowsHitTesting(false).accessibilityHidden(true)
                }
            }
        }.clipped().accessibilityLabel("待识别公式图片；选中的布局候选区域以虚线框标记")
    }
}

private struct RecognitionLayoutReview: View {
    var source: RecognitionLayoutSource?
    var candidates: [RecognitionLayoutCandidate]
    @Binding var selectedID: String?
    @Binding var recognized: String
    @State private var expanded = true
    var body: some View {
        DisclosureGroup("二维布局候选（需校正）", isExpanded: $expanded) {
            Text("候选只描述框选区域，可能只覆盖完整公式的一部分。字符布局来自独立的快速识别结果，不会自动替换上方原文。")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(candidates) { candidate in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(kindName(candidate.kind)).font(.headline)
                                Spacer()
                                Button("查看区域") { selectedID = candidate.id }.controlSize(.small)
                                Button("采用候选并校正") { selectedID = candidate.id; recognized = candidate.expression }.controlSize(.small)
                            }
                            Text(candidate.expression).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                            DisclosureGroup("推断依据与原始文字") {
                                VStack(alignment: .leading, spacing: 5) {
                                    ForEach(Array(candidate.evidence.enumerated()), id: \.offset) { _, item in Text(item) }
                                    ForEach(Array(candidate.limitations.enumerated()), id: \.offset) { _, item in Text(item).foregroundStyle(.secondary) }
                                    if let source {
                                        ForEach(candidate.sourceObservationIndices, id: \.self) { index in
                                            if source.observations.indices.contains(index) { Text("字符识别原文：" + source.observations[index].text).textSelection(.enabled) }
                                        }
                                    }
                                }.font(.caption)
                            }
                        }
                        .padding(10)
                        .background(selectedID == candidate.id ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                    }
                }
            }.frame(maxHeight: 190)
        }
    }
    private func kindName(_ kind: String) -> String {
        ["fraction": "可能的分数", "superscript": "可能的上标", "subscript": "可能的下标", "radical": "可能的根式", "matrix": "可能的矩阵"][kind] ?? kind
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
