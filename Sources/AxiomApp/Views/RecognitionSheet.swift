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
    var insert: (String, NativeFormulaDestination) -> Void
    @State private var image: NSImage?
    @State private var imageData: Data?
    @State private var contentMode = NativeRecognitionContentMode.formula
    @State private var languageChoice = NativeRecognitionLanguageChoice.automatic
    @State private var customLanguages = ""
    @State private var reviewSession = RecognitionReviewSession()
    @State private var notice = "导入公式照片，或用鼠标与触控板书写。识别在本机完成。"
    @State private var isDrawing = false
    @State private var drawing = HandwritingModel()
    @State private var recognitionTask: Task<Void, Never>?
    @State private var recognitionFailure: RecognitionFailure?
    @State private var selectedLayoutID: String?
    @State private var selectedStrokeGroupID: String?
    @State private var proposal: NativeRecognitionProposal?
    @State private var destination = NativeFormulaDestination.expression
    @State private var validation = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("识别与校正公式", systemImage: "text.viewfinder").font(.title2)
                Spacer()
                Button("完成") { deactivateRecognition(); dismiss() }.keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button("打开图片…", systemImage: "photo") { chooseImage() }
                Toggle("手写", isOn: Binding(get: { isDrawing }, set: { value in
                    inputChanged(to: value ? .strokes : .image)
                    isDrawing = value
                })).toggleStyle(.button)
                if !isDrawing, let imageData {
                    Button("识别图片", systemImage: "text.viewfinder") { recognize(.image(imageData)) }
                        .disabled(isRecognizing)
                }
                if isDrawing {
                    Button("清除", systemImage: "eraser") {
                        inputChanged(to: .strokes)
                        drawing.clear()
                    }
                    Menu("笔迹文件", systemImage: "doc") {
                        Button("导入笔迹 JSON…") { importStrokes() }
                        Button("保存笔迹 JSON…") { exportStrokes() }.disabled(drawing.strokes.isEmpty)
                    }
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
                Picker("识别内容", selection: Binding(get: { contentMode }, set: { value in
                    inputChanged(to: isDrawing ? .strokes : .image)
                    contentMode = value
                })) {
                    ForEach(NativeRecognitionContentMode.allCases, id: \.self) { mode in
                        Text(mode.label).tag(mode)
                    }
                }.pickerStyle(.segmented).frame(maxWidth: 320)
            if contentMode == .text {
            HStack(alignment: .firstTextBaseline) {
                Picker("识别语言", selection: Binding(get: { languageChoice }, set: { value in
                    inputChanged(to: isDrawing ? .strokes : .image)
                    languageChoice = value
                })) {
                    ForEach(NativeRecognitionLanguageChoice.allCases, id: \.self) { choice in
                        Text(choice.label).tag(choice)
                    }
                }.pickerStyle(.menu).frame(maxWidth: 260)
                if languageChoice == .custom {
                    TextField("例如 zh-Hant, en-US", text: Binding(get: { customLanguages }, set: { value in
                        inputChanged(to: isDrawing ? .strokes : .image)
                        customLanguages = value
                    }))
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("自定义识别语言，按优先级用逗号分隔")
                }
                Spacer(minLength: 0)
            }
            Text("语言由本机识别引擎验证。自动检测无法运行时，可选择原图实际使用的语言后重试；不会擅自替换为其他语言。")
                .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(isDrawing
                     ? "书写单条公式，保持分数、根号和上下标的位置清晰。原始笔画会保留，请校正识别出的 LaTeX 后再插入。"
                     : "选择正向、清晰的单条公式图片。模型在本机生成可校正的 LaTeX；识别完成不代表公式与原图完全一致。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Group {
                if isDrawing {
                    HandwritingCanvas(model: drawing, highlightedStrokeIDs: highlightedStrokeIDs,
                                      inputChanged: { inputChanged(to: .strokes) })
                }
                else if let image { RecognitionImagePreview(image: image, highlighted: recognitionResult?.source == "vision-image" ? selectedLayout?.bounds : nil) }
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
            if let result = recognitionResult, let resultRequest = reviewSession.resultRequest {
                DisclosureGroup("识别原文与候选") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(result.engineVersion).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            if let formula = result.formula {
                                Text("原始 LaTeX").font(.caption.bold())
                                Text(formula.rawLaTeX).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                                Text("识别耗时：\(formula.elapsedMilliseconds, format: .number.precision(.fractionLength(0))) 毫秒；\(formula.isComplete ? "输出完整" : "输出未完成")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            if let supplement = result.handwritingFormula {
                                HandwritingFormulaReview(supplement: supplement)
                            }
                            if let configuration = result.requestConfiguration {
                                Text(configuration.automaticallyDetectsLanguage ? "本次语言：自动检测" : "本次语言：" + configuration.recognitionLanguages.joined(separator: ", "))
                                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                            ForEach(Array(result.lines.enumerated()), id: \.offset) { lineIndex, line in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(line.text).textSelection(.enabled)
                                        Spacer()
                                        if let confidence = line.confidence { Text(confidence, format: .percent.precision(.fractionLength(0))).font(.caption).foregroundStyle(.secondary) }
                                        Button("使用") { adopt(.line(index: lineIndex), from: resultRequest) }.controlSize(.small)
                                            .disabled(!NativeRecognitionReview.canAdoptWholeResult(result))
                                    }
                                    ForEach(Array(line.alternatives.enumerated()), id: \.offset) { index, alternative in
                                        Button(alternative) { adopt(.alternative(line: lineIndex, index: index), from: resultRequest) }.buttonStyle(.link)
                                            .disabled(!NativeRecognitionReview.canAdoptWholeResult(result))
                                    }
                                }
                            }
                            if result.sourceDrawing != nil {
                                Text("原始笔迹保留在结果中，可保存为开放 JSON，并由 Agent 调用同一识别模块。请核对识别候选与笔迹是否一致。")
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
                    RecognitionLayoutReview(source: result.layoutSource, candidates: candidates,
                                            selectedID: Binding(get: { selectedLayoutID }, set: { value in
                                                guard reviewSession.canReview(resultRequest),
                                                      value == nil || candidates.contains(where: { $0.id == value }) else { return }
                                                selectedLayoutID = value
                                                if value != nil { isDrawing = result.sourceDrawing != nil }
                                            }),
                                            adopt: { adopt(.layoutCandidate(id: $0), from: resultRequest) })
                }
                if let layout = result.strokeLayout {
                    HandwritingGroupReview(layout: layout, highlight: { group in
                        guard reviewSession.canReview(resultRequest) else { return }
                        selectedLayoutID = nil; selectedStrokeGroupID = group.id; isDrawing = true
                    }, adopt: { adopt(.strokeGroup(id: $0), from: resultRequest) })
                }
            }
            Text("确认识别结果").font(.headline)
            Text("文字与二维布局候选都需要校正。选用候选后请核对高亮区域、运算符及括号；数学引擎能计算表达式，但不能证明识别与原图一致。")
                .font(.caption).foregroundStyle(.secondary)
            if let origin = reviewSession.draftOrigin {
                Text(draftSourceNotice(origin)).font(.caption).foregroundStyle(.secondary)
            }
            if reviewSession.requiresConfirmation && !blankDraft {
                let confirmationInputID = reviewSession.inputID
                let confirmationDraft = recognized
                HStack(alignment: .firstTextBaseline) {
                    Text("输入或识别请求已变化。保留的手动校正稿需重新核对后才能插入。")
                        .font(.callout)
                    Spacer(minLength: 8)
                    Button("已核对，使用保留稿") {
                        reviewSession.confirmRetainedDraft(for: confirmationInputID, matching: confirmationDraft)
                    }
                        .disabled(isRecognizing)
                }
            }
            FormulaEditor(source: Binding(get: { recognized }, set: { editDraft($0) }),
                          knownFunctions: WorkspaceEvaluator.functionNames(in: workspace),
                          customFunctions: WorkspaceEvaluator.customFunctionNames(in: workspace))
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor)))
                }
            }
            if !recognized.isEmpty { Text(validation).font(.callout).textSelection(.enabled) }
            HStack {
                Picker("插入为", selection: $destination) {
                    Text("表达式").tag(NativeFormulaDestination.expression)
                    Text("二维图形").tag(NativeFormulaDestination.plot2D)
                }
                .pickerStyle(.segmented).frame(maxWidth: 245).disabled(isRecognizing)
                .accessibilityHint("选择二维图形会把校正后的公式加入文档的同一坐标系。")
                Spacer()
                if let result = recognitionResult {
                    Button("保存校正记录…") { saveCorrection(result) }
                        .disabled(!reviewSession.canSaveCorrection)
                        .help("单独保存识别原文、采用的候选、原始笔画和校正后的公式。工作区只保存校正后的公式。")
                }
                Button(destination == .plot2D ? "插入二维图形" : "插入表达式") { insertReviewedDraft() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!reviewSession.canInsert || (destination == .plot2D && !canPlot))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 760, height: 760)
        .task(id: ValidationInput(source: recognized, destination: destination, workspace: workspace)) { await validate() }
        .onDisappear { deactivateRecognition() }
    }

    private struct ValidationInput: Equatable {
        var source: String
        var destination: NativeFormulaDestination
        var workspace: WorkspaceDocument
    }

    private var recognized: String { reviewSession.draft }
    private var recognitionResult: RecognitionResult? { reviewSession.result }
    private var isRecognizing: Bool { reviewSession.isRecognizing }

    private var selectedLayout: RecognitionLayoutCandidate? {
        recognitionResult?.layoutCandidates?.first { $0.id == selectedLayoutID }
    }

    private var highlightedStrokeIDs: Set<UUID> {
        if let selectedLayout { return Set(selectedLayout.sourceStrokeIDs ?? []) }
        return Set(recognitionResult?.strokeLayout?.groups.first { $0.id == selectedStrokeGroupID }?.strokeIDs ?? [])
    }

    private var blankDraft: Bool { reviewSession.isBlank }
    private var canPlot: Bool { NativePlotWorkflow.canPlot(recognized) }

    private func adopt(_ selected: NativeRecognitionProposal, from request: RecognitionReviewSession.Request) {
        guard reviewSession.resultRequest == request,
              let result = recognitionResult, let text = selected.text(in: result),
              reviewSession.adopt(text, from: request) else { return }
        proposal = selected
    }

    private func inputChanged(to kind: RecognitionReviewSession.InputKind) {
        recognitionTask?.cancel()
        recognitionTask = nil
        reviewSession.changeInput(to: kind)
        recognitionFailure = nil
        proposal = nil
        selectedLayoutID = nil
        selectedStrokeGroupID = nil
        validation = ""
        notice = reviewSession.requiresConfirmation
            ? "输入已改变；旧候选已失效，手动校正稿保留供重新核对。"
            : "输入已改变，请重新识别或手动输入公式。"
    }

    private func draftSourceNotice(_ origin: RecognitionReviewSession.DraftOrigin) -> String {
        let input = origin.inputKind == .strokes ? "手写笔迹" : "导入图片"
        let source = origin.recognitionSource.map { "识别候选（\($0)）" } ?? "手动输入"
        let earlier = reviewSession.draftIsFromEarlierInput ? "先前的" : "当前的"
        let retained = origin.requestID != nil && origin.requestID != reviewSession.resultRequest?.id ? "（保留稿）" : ""
        let correction = reviewSession.draftWasEdited ? "；已手动校正" : ""
        return "草稿来源：\(earlier)\(input) · \(source)\(retained)\(correction)"
    }

    private func editDraft(_ text: String) {
        reviewSession.editDraft(text)
        if reviewSession.draftOrigin?.requestID == nil ||
            reviewSession.draftOrigin?.requestID != reviewSession.resultRequest?.id {
            proposal = nil
        }
    }

    private func deactivateRecognition() {
        reviewSession.deactivate()
        recognitionTask?.cancel()
        recognitionTask = nil
    }

    private func insertReviewedDraft() {
        guard reviewSession.canInsert, destination != .plot2D || canPlot else { return }
        insert(recognized, destination)
        reviewSession.deactivate()
        dismiss()
    }

    private func validate() async {
        validation = ""
        guard !blankDraft else { return }
        do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
        if destination == .plot2D {
            guard canPlot else { validation = "请检查图形公式。定义、回归和逻辑比较可作为表达式插入。"; return }
            let source = recognized, snapshot = workspace
            let worker = Task.detached(priority: .userInitiated) {
                Result { try NativePlotWorkflow.preview(source, in: snapshot) }
            }
            let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, workspace == snapshot, recognized == source, destination == .plot2D else { return }
            switch result {
            case .success(let message): validation = message
            case .failure(let error): validation = "预览：" + error.localizedDescription
            }
            return
        }
        let originalWorkspace = workspace
        var candidate = originalWorkspace
        let expression = MathBlock(kind: .expression, source: recognized)
        candidate.blocks.append(expression)
        let snapshot = candidate
        let worker = Task.detached(priority: .userInitiated) { WorkspaceEvaluator.evaluate(snapshot).results[expression.id] }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled, workspace == originalWorkspace, recognized == expression.source,
              destination == .expression, let result else { return }
        validation = result.error ?? (["计算：" + result.text] + result.notes).joined(separator: "\n")
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard reviewSession.isActive, response == .OK, let url = panel.url else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 64 * 1024 * 1024 else { throw RecognitionError.resourceLimit("识别图片不能超过 64 MiB。") }
                let data = try Data(contentsOf: url)
                inputChanged(to: .image)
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

    private func saveCorrection(_ result: RecognitionResult) {
        guard reviewSession.canSaveCorrection,
              let record = NativeRecognitionCorrection(recognition: result, proposal: proposal, correctedSource: recognized,
                                                        destination: destination) else {
            notice = "校正内容与当前识别结果不符。请重新核对候选和公式。"
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Axiom-Correction.json"
        panel.message = "记录包括识别原文、候选、校正后的公式和可用的原始笔画。原图片不会写入记录。"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(record).write(to: url, options: .atomic)
                notice = "已单独保存校正记录。插入后，工作区只保留校正后的公式。"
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
            guard reviewSession.isActive, response == .OK, let url = panel.url else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 64 * 1024 * 1024 else { throw RecognitionError.resourceLimit("笔迹文件不能超过 64 MiB。") }
                let value = try JSONDecoder().decode(StrokeDrawing.self, from: Data(contentsOf: url)).validated()
                inputChanged(to: .strokes)
                drawing.load(value)
                isDrawing = true
                notice = "已载入 \(value.strokes.count) 个原始笔画。"
            } catch { notice = error.localizedDescription }
        }
    }

    private func exportStrokes() {
        let exportedDrawing = drawing.portableDrawing
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Axiom-Strokes.json"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(exportedDrawing.validated()).write(to: url, options: .atomic)
                notice = "笔迹已保存为开放 JSON，包含坐标、时间和笔画标识。"
            } catch { notice = error.localizedDescription }
        }
    }

    private enum Source: Sendable { case image(Data), strokes(StrokeDrawing) }

    private func recognize(_ source: Source) {
        let selectedContentMode = contentMode
        let languages: [String]
        do {
            if selectedContentMode == .formula { languages = [] }
            else { languages = try languageChoice.hints(custom: customLanguages) }
        }
        catch { notice = error.localizedDescription; return }
        recognitionTask?.cancel()
        guard let token = reviewSession.beginRecognition() else { return }
        proposal = nil
        recognitionFailure = nil
        selectedLayoutID = nil
        selectedStrokeGroupID = nil
        validation = ""
        recognitionTask = Task {
            do {
                let result: RecognitionResult
                switch source {
                case .image(let data):
                    if selectedContentMode == .formula { result = try await AxiomRecognitionEngine.recognizeFormulaImage(data) }
                    else { result = try await AxiomRecognitionEngine.recognizeImage(data, languages: languages) }
                case .strokes(let value):
                    if selectedContentMode == .formula { result = try await AxiomRecognitionEngine.recognizeFormulaDrawing(value) }
                    else { result = try await AxiomRecognitionEngine.recognizeStrokes(value, languages: languages) }
                }
                guard !Task.isCancelled,
                      reviewSession.complete(token, result: result,
                                             initialDraft: NativeRecognitionReview.initialExpression(result)) else { return }
                proposal = reviewSession.draftOrigin?.requestID == token.id && !recognized.isEmpty ? .wholeResult : nil
                if let formula = result.formula {
                    notice = NativeRecognitionReview.formulaNotice(formula)
                    recognitionFailure = formula.nativeFailure
                } else if let supplement = result.handwritingFormula {
                    notice = NativeRecognitionReview.handwritingFormulaNotice(supplement)
                    recognitionFailure = supplement.failure
                } else if result.text.isEmpty, result.layoutSource?.tokens.isEmpty == false {
                    notice = result.sourceDrawing != nil
                        ? "整段文字未返回，但有真实笔画分组结果。可查看二维候选或分组，手动校正后插入。"
                        : "主要文字识别没有返回文字，但辅助字符识别仍有结果。可查看二维候选并手动校正。"
                } else {
                    notice = result.text.isEmpty
                        ? (result.sourceDrawing != nil ? "系统未返回文字。可重新书写或手动输入；未识别笔画仍保留在结果中。" : "系统未返回文字。请检查图片清晰度或手动输入公式。")
                        : "识别已返回文字候选，请校对公式的符号与布局后插入。"
                }
            } catch is CancellationError {
                guard reviewSession.finishWithoutResult(token) else { return }
                notice = "识别已取消。"
            } catch {
                guard reviewSession.finishWithoutResult(token) else { return }
                if case RecognitionError.nativeFailure(let failure) = error {
                    recognitionFailure = failure
                    notice = selectedContentMode == .formula
                        ? "本机公式识别未能完成。原始输入保留，可查看诊断后重试或手动校正。"
                        : languages.isEmpty
                        ? "本机自动语言识别未能完成。可选择明确的语言后重试；实际算法错误保留在识别诊断中。"
                        : "本机文字识别未能完成。实际算法版本、语言配置与错误保留在识别诊断中。"
                } else { notice = error.localizedDescription }
            }
            recognitionTask = nil
        }
    }

    private func cancelRecognition() {
        let wasRecognizing = isRecognizing
        reviewSession.cancelRecognition()
        recognitionTask?.cancel()
        recognitionTask = nil
        if wasRecognizing { notice = "识别已取消。" }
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

private struct HandwritingFormulaReview: View {
    var supplement: HandwritingFormulaSupplement

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("本机公式模型的补充结果").font(.caption.bold())
            Text("来自原始笔画生成的图片，独立于上方笔迹文字识别结果。请核对原笔迹后选择候选并校正。")
                .font(.caption).foregroundStyle(.secondary)
            if let formula = supplement.formula {
                Text("模型原始 LaTeX").font(.caption.bold())
                Text(formula.rawLaTeX).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                Text(formula.isComplete ? "模型输出完整；仍需人工核对。" : "模型输出未完成；原文保留供校正。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let raster = supplement.rasterization {
                Text("原始笔画：\(raster.strokeCount)；采样点：\(raster.pointCount)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            DisclosureGroup("公式模型来源与诊断") {
                VStack(alignment: .leading, spacing: 5) {
                    Text(supplement.engineVersion).textSelection(.enabled)
                    if let error = supplement.parsingError { Text(error).textSelection(.enabled) }
                    if let failure = supplement.failure { Text(failure.summary).textSelection(.enabled) }
                    ForEach(Array(supplement.notes.enumerated()), id: \.offset) { _, note in
                        Text(note).textSelection(.enabled)
                    }
                }.font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct RecognitionLayoutReview: View {
    var source: RecognitionLayoutSource?
    var candidates: [RecognitionLayoutCandidate]
    @Binding var selectedID: String?
    var adopt: (String) -> Void
    @State private var expanded = true
    var body: some View {
        DisclosureGroup("二维布局候选（需校正）", isExpanded: $expanded) {
            Text(contextNotice)
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(candidates) { candidate in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(kindName(candidate.kind)).font(.headline)
                                Spacer()
                                Button("查看区域") { selectedID = candidate.id }.controlSize(.small)
                                Button("采用候选并校正") { selectedID = candidate.id; adopt(candidate.id) }.controlSize(.small)
                            }
                            Text(sourceName(candidate)).font(.caption).foregroundStyle(.secondary)
                            Text(candidate.expression).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                            DisclosureGroup("来源与识别依据") {
                                VStack(alignment: .leading, spacing: 5) {
                                    if let evidence = candidate.formulaEvidence {
                                        Text(evidence.formula.modelName).textSelection(.enabled)
                                        Text("原始笔画 \(evidence.raster.strokeCount) 笔，共 \(evidence.raster.pointCount) 个采样点")
                                        Text("原始 LaTeX  " + evidence.formula.rawLaTeX).textSelection(.enabled)
                                    }

                                    if let version = candidate.engineVersion { Text(version).textSelection(.enabled) }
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
    private var contextNotice: String {
        if candidates.contains(where: { $0.source == "coreml-formula-drawing" }) {
            return "每项候选均注明识别来源。公式模型候选覆盖原始笔迹，请查看模型原文与高亮笔画后选择并校正；候选不会自动替换上方原文。"
        }
        return source?.recognitionLevel == "stroke-subsets"
            ? "候选由真实笔画子集的识别文字和墨迹范围提出，只覆盖高亮笔画。分组可能有误，置信度不可用；不会自动替换整段原文。"
            : "候选只描述框选区域，可能只覆盖完整公式的一部分。字符布局来自独立的快速识别结果，不会自动替换上方原文。"
    }
    private func sourceName(_ candidate: RecognitionLayoutCandidate) -> String {
        if candidate.source == "coreml-formula-drawing" { return "来源：本机公式模型 · 原始手写笔迹" }
        if let name = candidate.source { return "来源：" + name }
        return source?.recognitionLevel == "stroke-subsets"
            ? "来源：笔画分组文字与几何布局" : "来源：图片字符位置与几何布局"
    }
    private func kindName(_ kind: String) -> String {
        ["fraction": "可能的分数", "superscript": "可能的上标", "subscript": "可能的下标", "radical": "可能的根式", "matrix": "可能的矩阵", "piecewise": "可能的分段函数", "formula": "可能的公式"][kind] ?? kind
    }
}

private struct HandwritingGroupReview: View {
    var layout: HandwritingRecognitionLayout
    var highlight: (HandwritingStrokeGroup) -> Void
    var adopt: (String) -> Void

    var body: some View {
        DisclosureGroup("笔画分组与未识别内容") {
            Text("分组按真实笔画几何提出，可能拆开或合并字符。系统不提供置信度；未返回文字的组也保留原始笔画。")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(layout.groups) { group in
                        HStack(alignment: .top) {
                            Text(group.recognitionAttempted ? (group.text ?? "系统未返回文字") : "本组尚未查询（识别预算限制）")
                                .font(.caption).textSelection(.enabled)
                            Spacer()
                            Text("\(group.strokeIDs.count) 笔").font(.caption).foregroundStyle(.secondary)
                            Button("高亮笔画") { highlight(group) }.controlSize(.small)
                            if let text = group.text, !text.isEmpty {
                                Button("采用并校正") { adopt(group.id) }.controlSize(.small)
                            }
                        }
                    }
                }
            }.frame(maxHeight: 120)
        }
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
    var highlightedStrokeIDs: Set<UUID> = []
    var inputChanged: () -> Void
    var body: some View {
        Canvas { context, _ in
            for stroke in model.strokes { draw(stroke.points, highlighted: highlightedStrokeIDs.contains(stroke.id), in: context) }
            draw(model.current, highlighted: false, in: context)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
            if model.current.isEmpty { inputChanged() }
            model.append(value.location, at: value.time)
        }.onEnded { value in
            if model.current.isEmpty { inputChanged() }
            model.append(value.location, at: value.time)
            model.finish()
        })
        .clipped()
        .accessibilityLabel("手写公式区域")
        .accessibilityValue("\(model.strokes.count) 个笔画，高亮 \(model.strokes.filter { highlightedStrokeIDs.contains($0.id) }.count) 个")
        .accessibilityHint("可用鼠标或触控板书写；也可选择打开图片、导入笔迹 JSON 或直接输入公式。")
    }

    private func draw(_ points: [RecognitionPoint], highlighted: Bool, in context: GraphicsContext) {
        guard let first = points.first else { return }
        if points.count == 1 {
            if highlighted { context.fill(Path(ellipseIn: CGRect(x: first.x - 4, y: first.y - 4, width: 8, height: 8)), with: .color(.accentColor.opacity(0.35))) }
            context.fill(Path(ellipseIn: CGRect(x: first.x - 1.25, y: first.y - 1.25, width: 2.5, height: 2.5)), with: .color(.primary))
        } else {
            var path = Path()
            path.move(to: CGPoint(x: first.x, y: first.y))
            for point in points.dropFirst() { path.addLine(to: CGPoint(x: point.x, y: point.y)) }
            if highlighted { context.stroke(path, with: .color(.accentColor.opacity(0.35)), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round)) }
            context.stroke(path, with: .color(.primary), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
    }
}
#endif
