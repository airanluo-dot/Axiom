#if os(macOS)
import SwiftUI
import AxiomDocument
import AxiomAutomation
import AxiomPlot

private struct RenderedCurve: Sendable {
    var block: MathBlock
    var curve: Curve2D
    var polygons: [[Point2D]] = []
    var strictBoundary = false
}

private struct PlotSnapshot2D: Sendable {
    var curves: [RenderedCurve] = []
    var errors: [String] = []
}

struct Plot2DView: View {
    var workspace: WorkspaceDocument
    var setBounds: (PlotBounds2D, String) -> Void
    @State private var snapshot = PlotSnapshot2D()
    @State private var isRendering = false
    @State private var trace: Point2D?
    @State private var traceLabel = ""
    @State private var audioEnabled = false
    @State private var tone = TraceTonePlayer()
    @State private var graphSize = CGSize(width: 600, height: 500)
    @State private var traceIndex = 0
    @State private var dragOffset = CGSize.zero
    @State private var gestureScale: CGFloat = 1

    private var bounds: PlotBounds2D {
        PlotBounds2D(xMin: workspace.settings.xMin, xMax: workspace.settings.xMax,
                     yMin: workspace.settings.yMin, yMax: workspace.settings.yMax)
    }
    private var validViewport: Bool { (try? bounds.validate()) != nil }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let trace {
                    Text("\(traceLabel)  (\(AxiomFormatting.number(trace.x)), \(AxiomFormatting.number(trace.y)))")
                        .monospacedDigit().textSelection(.enabled)
                } else { Text("拖动平移 · 双指缩放 · 移动指针追踪坐标").foregroundStyle(.secondary) }
                Spacer()
                if isRendering { ProgressView().controlSize(.small) }
                Toggle("声音追踪", systemImage: "waveform", isOn: $audioEnabled)
                    .toggleStyle(.button).controlSize(.small)
                Button("缩小", systemImage: "minus.magnifyingglass") { zoom(1.5) }
                    .labelStyle(.iconOnly)
                Button("放大", systemImage: "plus.magnifyingglass") { zoom(1 / 1.5) }
                    .labelStyle(.iconOnly)
                Button("重置坐标", systemImage: "scope") { setBounds(PlotBounds2D(), "重置坐标") }
                    .labelStyle(.iconOnly)
            }
            .font(.callout).padding(10)
            Divider()
            GeometryReader { geometry in
                Canvas { context, size in
                    guard validViewport else { return }
                    context.clip(to: Path(CGRect(origin: .zero, size: size)))
                    drawGrid(&context, size: size)
                    for item in snapshot.curves {
                        for polygon in item.polygons where !polygon.isEmpty {
                            var fill = Path()
                            fill.move(to: project(polygon[0], size: size))
                            for point in polygon.dropFirst() { fill.addLine(to: project(point, size: size)) }
                            fill.closeSubpath()
                            context.fill(fill, with: .color(Color(axiomHex: item.block.style.color).opacity(item.block.style.opacity * 0.18)))
                        }
                        var path = Path()
                        for segment in item.curve.segments {
                            guard let first = segment.first else { continue }
                            path.move(to: project(first, size: size))
                            for point in segment.dropFirst() { path.addLine(to: project(point, size: size)) }
                        }
                        context.stroke(path, with: .color(Color(axiomHex: item.block.style.color).opacity(item.block.style.opacity)),
                                       style: StrokeStyle(lineWidth: item.block.style.lineWidth, lineCap: .round, lineJoin: .round,
                                                          dash: item.strictBoundary ? [6, 5] : []))
                    }
                    if let trace {
                        let point = project(trace, size: size)
                        context.fill(Path(ellipseIn: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)), with: .color(.primary))
                    }
                }
                .background(Color(nsColor: .textBackgroundColor))
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let location) = phase { updateTrace(location, size: geometry.size) }
                }
                .gesture(DragGesture(minimumDistance: 3)
                    .onChanged { dragOffset = $0.translation }
                    .onEnded { value in
                        guard validViewport, geometry.size.width > 0, geometry.size.height > 0 else { return }
                        let dx = -Double(value.translation.width / geometry.size.width) * (bounds.xMax - bounds.xMin)
                        let dy = Double(value.translation.height / geometry.size.height) * (bounds.yMax - bounds.yMin)
                        dragOffset = .zero
                        setBounds(PlotBounds2D(xMin: bounds.xMin + dx, xMax: bounds.xMax + dx,
                                               yMin: bounds.yMin + dy, yMax: bounds.yMax + dy), "平移图像")
                    })
                .simultaneousGesture(MagnifyGesture().onChanged { gestureScale = $0.magnification }
                    .onEnded { value in gestureScale = 1; zoom(1 / Double(value.magnification)) })
                .onAppear { graphSize = geometry.size }
                .onChange(of: geometry.size) { _, value in graphSize = value }
                .focusable()
                .onKeyPress(.leftArrow) { moveTrace(-1); return .handled }
                .onKeyPress(.rightArrow) { moveTrace(1); return .handled }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("二维数学图像，\(snapshot.curves.count) 条曲线")
                .accessibilityValue(traceDescription)
                .accessibilityHint("使用左右方向键或调整操作追踪第一条曲线。声音追踪可将高度映射为音调。")
                .accessibilityAdjustableAction { direction in moveTrace(direction == .increment ? 1 : -1) }
                .overlay(alignment: .bottomLeading) {
                    if !snapshot.errors.isEmpty {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(snapshot.errors, id: \.self) { Text($0).font(.caption).textSelection(.enabled) }
                            }.padding(10)
                        }
                        .frame(maxHeight: 120)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .padding(10)
                    }
                }
            }
        }
        .task(id: workspace.revision) { await render() }
        .onChange(of: audioEnabled) { _, enabled in if !enabled { tone.stop() } }
        .onDisappear { tone.stop() }
    }

    private var traceDescription: String {
        guard let trace else { return "尚未选择追踪点" }
        return "\(traceLabel)，x 等于 \(AxiomFormatting.number(trace.x))，y 等于 \(AxiomFormatting.number(trace.y))"
    }

    private func render() async {
        isRendering = true
        let document = workspace, bounds = bounds
        let worker = Task.detached(priority: .userInitiated) {
            var result = PlotSnapshot2D()
            do { try bounds.validate() }
            catch { result.errors.append(error.localizedDescription); return result }
            for block in document.blocks where block.enabled && block.kind == .plot2D && !block.source.isEmpty {
                if Task.isCancelled { break }
                do {
                    if let relation = WorkspacePlotter.relation(block.source), ["<", "<=", ">", ">="].contains(relation.op) {
                        let region = try WorkspacePlotter.region2D(source: block.source, document: document, bounds: bounds)
                        result.curves.append(RenderedCurve(block: block, curve: region.boundary, polygons: region.polygons,
                                                           strictBoundary: relation.op == "<" || relation.op == ">"))
                    } else {
                        result.curves.append(RenderedCurve(block: block,
                            curve: try WorkspacePlotter.curve2D(source: block.source, document: document, bounds: bounds)))
                    }
                    if let curve = result.curves.last, curve.block.id == block.id {
                        result.errors.append(contentsOf: curve.curve.warnings.map { "\(block.title.isEmpty ? block.source : block.title)：\($0)" })
                    }
                } catch { result.errors.append("\(block.title.isEmpty ? block.source : block.title)：\(error.localizedDescription)") }
            }
            return result
        }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        if !Task.isCancelled { snapshot = result; isRendering = false }
    }

    private func project(_ point: Point2D, size: CGSize) -> CGPoint {
        let x = CGFloat((point.x - bounds.xMin) / (bounds.xMax - bounds.xMin)) * size.width
        let y = CGFloat((bounds.yMax - point.y) / (bounds.yMax - bounds.yMin)) * size.height
        return CGPoint(x: (x - size.width / 2) * gestureScale + size.width / 2 + dragOffset.width,
                       y: (y - size.height / 2) * gestureScale + size.height / 2 + dragOffset.height)
    }

    private func drawGrid(_ context: inout GraphicsContext, size: CGSize) {
        guard validViewport else { return }
        let dx = tickStep(bounds.xMax - bounds.xMin), dy = tickStep(bounds.yMax - bounds.yMin)
        guard dx > 0, dy > 0, dx.isFinite, dy.isFinite else { return }
        if workspace.settings.showGrid {
            var grid = Path()
            for index in 0...20 {
                let x = ceil(bounds.xMin / dx) * dx + Double(index) * dx
                if x <= bounds.xMax {
                    grid.move(to: project(Point2D(x: x, y: bounds.yMin), size: size))
                    grid.addLine(to: project(Point2D(x: x, y: bounds.yMax), size: size))
                }
                let y = ceil(bounds.yMin / dy) * dy + Double(index) * dy
                if y <= bounds.yMax {
                    grid.move(to: project(Point2D(x: bounds.xMin, y: y), size: size))
                    grid.addLine(to: project(Point2D(x: bounds.xMax, y: y), size: size))
                }
            }
            context.stroke(grid, with: .color(.secondary.opacity(0.15)), lineWidth: 0.5)
        }
        var axes = Path()
        if bounds.xMin <= 0, bounds.xMax >= 0 {
            axes.move(to: project(Point2D(x: 0, y: bounds.yMin), size: size))
            axes.addLine(to: project(Point2D(x: 0, y: bounds.yMax), size: size))
        }
        if bounds.yMin <= 0, bounds.yMax >= 0 {
            axes.move(to: project(Point2D(x: bounds.xMin, y: 0), size: size))
            axes.addLine(to: project(Point2D(x: bounds.xMax, y: 0), size: size))
        }
        context.stroke(axes, with: .color(.secondary.opacity(0.7)), lineWidth: 1)
        for index in 0...20 {
            let x = ceil(bounds.xMin / dx) * dx + Double(index) * dx
            if x <= bounds.xMax {
                let location = project(Point2D(x: x, y: 0), size: size)
                context.draw(Text(AxiomFormatting.number(x, digits: 5)).font(.caption2).foregroundStyle(.secondary),
                             at: CGPoint(x: location.x + 3, y: min(size.height - 12, max(12, location.y + 12))), anchor: .leading)
            }
            let y = ceil(bounds.yMin / dy) * dy + Double(index) * dy
            if y <= bounds.yMax, abs(y) > dy * 1e-6 {
                let location = project(Point2D(x: 0, y: y), size: size)
                context.draw(Text(AxiomFormatting.number(y, digits: 5)).font(.caption2).foregroundStyle(.secondary),
                             at: CGPoint(x: min(size.width - 25, max(5, location.x + 6)), y: location.y), anchor: .leading)
            }
        }
    }

    private func tickStep(_ span: Double) -> Double {
        let raw = span / 10
        let magnitude = pow(10, floor(log10(raw)))
        let normalized = raw / magnitude
        return (normalized < 2 ? 1 : normalized < 5 ? 2 : 5) * magnitude
    }

    private func zoom(_ factor: Double) {
        guard factor.isFinite, factor > 0 else { return }
        guard validViewport else { return }
        let cx = bounds.xMin / 2 + bounds.xMax / 2, cy = bounds.yMin / 2 + bounds.yMax / 2
        let rx = (bounds.xMax - bounds.xMin) * factor / 2, ry = (bounds.yMax - bounds.yMin) * factor / 2
        guard rx > 1e-12, ry > 1e-12, rx < 1e150, ry < 1e150 else { return }
        setBounds(PlotBounds2D(xMin: cx - rx, xMax: cx + rx, yMin: cy - ry, yMax: cy + ry), "缩放图像")
    }

    private func updateTrace(_ location: CGPoint, size: CGSize) {
        guard validViewport else { return }
        var nearest: (Point2D, String, Double)?
        for curve in snapshot.curves {
            for point in curve.curve.segments.joined() {
                let projected = project(point, size: size)
                let distance = pow(projected.x - location.x, 2) + pow(projected.y - location.y, 2)
                if nearest == nil || distance < nearest!.2 { nearest = (point, curve.block.title.isEmpty ? curve.block.source : curve.block.title, distance) }
            }
        }
        if let nearest, nearest.2 < 2500 { trace = nearest.0; traceLabel = nearest.1; playTrace() }
    }

    private func moveTrace(_ step: Int) {
        guard let curve = snapshot.curves.first else { return }
        let points = Array(curve.curve.segments.joined())
        guard !points.isEmpty else { return }
        traceIndex = max(0, min(points.count - 1, traceIndex + step))
        trace = points[traceIndex]
        traceLabel = curve.block.title.isEmpty ? curve.block.source : curve.block.title
        playTrace()
    }

    private func playTrace() {
        guard audioEnabled, validViewport, let trace else { return }
        do { try tone.play(normalizedY: (trace.y - bounds.yMin) / (bounds.yMax - bounds.yMin),
                           normalizedX: (trace.x - bounds.xMin) / (bounds.xMax - bounds.xMin)) }
        catch { snapshot.errors.append("声音追踪：\(error.localizedDescription)"); audioEnabled = false }
    }
}
#endif
