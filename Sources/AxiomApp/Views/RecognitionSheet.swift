#if os(macOS)
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import Observation
import AxiomDocument
import AxiomAutomation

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
                Toggle("手写", isOn: $isDrawing).toggleStyle(.button)
                if isDrawing {
                    Button("清除笔迹", systemImage: "eraser") { drawing.strokes = []; drawing.current = [] }
                    Button("识别笔迹", systemImage: "text.viewfinder") {
                        if let data = drawing.pngData() { recognize(data) }
                    }.disabled(drawing.strokes.isEmpty || isRecognizing)
                }
                Spacer()
                if isRecognizing { ProgressView().controlSize(.small) }
            }
            Group {
                if isDrawing { HandwritingCanvas(model: drawing) }
                else if let image { Image(nsImage: image).resizable().scaledToFit() }
                else { ContentUnavailableView("导入公式图片", systemImage: "photo", description: Text("支持 PNG、JPEG、HEIC 等系统图片格式。")) }
            }
            .frame(maxWidth: .infinity, minHeight: 220, maxHeight: 280)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            Text(notice).font(.callout).foregroundStyle(.secondary)
            Text("确认识别结果").font(.headline)
            Text("文字识别可能丢失分数线、上下标和空间结构。请在插入前校正。")
                .font(.caption).foregroundStyle(.secondary)
            FormulaEditor(source: $recognized)
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor)))
            HStack {
                if !recognized.isEmpty {
                    Text(validation).font(.callout).textSelection(.enabled)
                }
                Spacer()
                Button("插入表达式") { insert(recognized); dismiss() }
                    .buttonStyle(.borderedProminent)
                    .disabled(recognized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 720)
        .task(id: recognized) { await validate() }
        .task(id: workspace.revision) { await validate() }
        .onDisappear { recognitionToken = UUID() }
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
                let data = try Data(contentsOf: url)
                image = NSImage(data: data)
                isDrawing = false
                recognize(data)
            } catch { notice = error.localizedDescription }
        }
    }

    private func recognize(_ data: Data) {
        isRecognizing = true
        let token = UUID()
        recognitionToken = token
        Task {
            do {
                let lines = try await FormulaRecognition.recognize(data: data)
                guard recognitionToken == token else { return }
                recognized = lines.map(\.text).joined(separator: "\n")
                notice = lines.isEmpty ? "未识别到文字。请尝试清晰、对焦完整的图片。" : "已识别 \(lines.count) 行。请校对公式后插入。"
            } catch { if recognitionToken == token { notice = error.localizedDescription } }
            guard recognitionToken == token else { return }
            isRecognizing = false
        }
    }
}

@MainActor @Observable
final class HandwritingModel {
    var strokes: [[CGPoint]] = []
    var current: [CGPoint] = []
    var canvasSize = CGSize(width: 660, height: 260)

    func pngData() -> Data? {
        let width = max(1, Int(canvasSize.width * 2)), height = max(1, Int(canvasSize.height * 2))
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let cg = context.cgContext
        cg.setFillColor(NSColor.white.cgColor)
        cg.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        cg.translateBy(x: 0, y: CGFloat(height))
        cg.scaleBy(x: 2, y: -2)
        cg.setStrokeColor(NSColor.black.cgColor)
        cg.setLineWidth(2.5)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        for stroke in strokes where !stroke.isEmpty {
            cg.beginPath()
            cg.move(to: stroke[0])
            for point in stroke.dropFirst() { cg.addLine(to: point) }
            cg.strokePath()
        }
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:])
    }
}

private struct HandwritingCanvas: View {
    var model: HandwritingModel
    var body: some View {
        GeometryReader { geometry in
            Canvas { context, _ in
                for stroke in model.strokes + [model.current] where !stroke.isEmpty {
                    var path = Path()
                    path.move(to: stroke[0])
                    for point in stroke.dropFirst() { path.addLine(to: point) }
                    context.stroke(path, with: .color(.primary), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                model.current.append(value.location)
            }.onEnded { _ in
                if !model.current.isEmpty { model.strokes.append(model.current); model.current = [] }
            })
            .onAppear { model.canvasSize = geometry.size }
            .onChange(of: geometry.size) { _, size in model.canvasSize = size }
            .accessibilityLabel("手写公式区域")
            .accessibilityHint("可用鼠标或触控板书写；也可选择打开图片或直接输入公式。")
        }
    }
}
#endif
