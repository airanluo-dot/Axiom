#if os(macOS)
import SwiftUI
import AxiomDocument
import AxiomAutomation
import AxiomPlot

private struct RenderedCurve: Sendable {
    var block: MathBlock
    var curve: Curve2D
    var colors: NativePlotColorMapping
    var drawing: NativePlotDrawing2D
    var polygons: [[Point2D]] = []
    var strictBoundary = false
    var path: [Int] = []
    var fillOpacityScale = 0.18
    var interaction: PlotInteractionMember?

    var id: NativePlotMemberID { .init(blockID: block.id, path: path) }
    var label: String { id.label(title: block.title.isEmpty ? block.source : block.title) }
}

private struct PlotSnapshot2D: Sendable {
    var curves: [RenderedCurve] = []
    var errors: [String] = []
    var warnings = NativePlotMessages()
    var bounds: PlotBounds2D?
}

struct Plot2DView: View {
    var workspace: WorkspaceDocument
    var setBounds: (PlotBounds2D, String) -> Void
    var beginInteraction: (String) -> UUID
    var updateInteraction: (UUID, WorkspaceDocument, WorkspaceDocument) -> Bool
    var endInteraction: (UUID) -> Void
    var commitInteraction: (WorkspaceDocument, String, WorkspaceDocument) -> Bool
    @State private var renderState = NativePlotSnapshotState<WorkspaceDocument, PlotSnapshot2D>()
    @State private var showsSamplingDetails = false
    @FocusState private var canvasFocused: Bool
    @State private var trace: Point2D?
    @State private var traceLabel = ""
    @State private var audioEnabled = false
    @State private var tone = TraceTonePlayer()
    @State private var traceIndex = 0
    @State private var traceSelection: NativePlotMemberID?
    @State private var lastTracedMember: NativePlotMemberID?
    @State private var dragOffset = CGSize.zero
    @State private var gestureScale: CGFloat = 1
    @State private var draggedMember: NativePlotMemberID?
    @State private var pointDragToken: UUID?
    @State private var interactionWorker: Task<Void, Never>?
    @State private var interactionError: String?
    @State private var gestureIsPan = false

    private var bounds: PlotBounds2D {
        PlotBounds2D(xMin: workspace.settings.xMin, xMax: workspace.settings.xMax,
                     yMin: workspace.settings.yMin, yMax: workspace.settings.yMax)
    }
    private var validViewport: Bool { (try? bounds.validate()) != nil }
    private var snapshot: PlotSnapshot2D { renderState.current(for: workspace) ?? PlotSnapshot2D() }
    private var hasCurrentSnapshot: Bool { renderState.current(for: workspace) != nil }
    private var isRendering: Bool { renderState.isPending(for: workspace) }
    private var currentTrace: Point2D? { hasCurrentSnapshot ? trace : nil }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let trace = currentTrace {
                    Text("\(traceLabel)  (\(AxiomFormatting.number(trace.x)), \(AxiomFormatting.number(trace.y)))")
                        .monospacedDigit().lineLimit(1).textSelection(.enabled).help(traceDescription)
                } else {
                    // The hint yields horizontal space to the actual controls.
                    // Its former fixed-size candidates contributed their ideal
                    // width when a reopened multi-plot window was measured.
                    Text("拖动点或平移 · 双指缩放 · 指针追踪")
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(minWidth: 0, alignment: .leading)
                        .layoutPriority(-1)
                        .foregroundStyle(.secondary)
                        .help("拖动点或平移 · 双指缩放 · 指针追踪")
                }
                Spacer(minLength: 4)
                if snapshot.curves.count > 1 { tracePicker }
                if isRendering {
                    ProgressView().controlSize(.small)
                        .accessibilityIdentifier("workspace.plot2d.rendering")
                }
                Toggle("声音追踪", systemImage: "waveform", isOn: $audioEnabled)
                    .toggleStyle(.button).controlSize(.small)
                    .help("纵坐标越高，提示音越高。横坐标决定声音的左右位置。")
                    .accessibilityIdentifier("workspace.plot2d.audio")
                    .accessibilityHint("纵坐标决定音高，横坐标决定左右声道。")
                Button("缩小", systemImage: "minus.magnifyingglass") { zoom(1.5) }
                    .labelStyle(.iconOnly)
                Button("放大", systemImage: "plus.magnifyingglass") { zoom(1 / 1.5) }
                    .labelStyle(.iconOnly)
                Button("重置坐标", systemImage: "scope") { setBounds(PlotBounds2D(), "重置坐标") }
                    .labelStyle(.iconOnly)
            }
            .font(.callout).controlSize(.small)
            .padding(.horizontal, 10).padding(.vertical, 4)
            Divider()
            GeometryReader { geometry in
                Canvas { context, size in
                    guard validViewport else { return }
                    context.clip(to: Path(CGRect(origin: .zero, size: size)))
                    drawGrid(&context, size: size)
                    for item in snapshot.curves where snapshot.bounds == bounds {
                        for (index, polygon) in item.polygons.enumerated() where !polygon.isEmpty {
                            var fill = Path()
                            fill.move(to: project(polygon[0], size: size))
                            for point in polygon.dropFirst() { fill.addLine(to: project(point, size: size)) }
                            fill.closeSubpath()
                            context.fill(fill, with: .color(item.colors.additional[index].color(opacityScale: item.fillOpacityScale)))
                        }
                        drawCurve(item, context: &context, size: size)
                    }
                    if let trace = currentTrace, contains(trace) {
                        let point = project(trace, size: size)
                        context.fill(Path(ellipseIn: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)), with: .color(.primary))
                    }
                }
                .background(Color(nsColor: .textBackgroundColor))
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let location) = phase { updateTrace(location, size: geometry.size) }
                }
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !canvasFocused { canvasFocused = true }
                        guard hypot(value.translation.width, value.translation.height) >= 3 else { return }
                        guard gestureScale == 1 else { return }
                        guard pointDragToken != nil || hasCurrentSnapshot else { return }
                        if !gestureIsPan, draggedMember == nil, pointDragToken == nil,
                           let item = hit(value.startLocation, size: geometry.size, pointOnly: true) {
                            draggedMember = item.id
                            pointDragToken = beginInteraction("拖动图形点")
                            dragOffset = .zero
                        }
                        if let member = draggedMember, let token = pointDragToken {
                            queuePointDrag(member, token: token, location: value.location, size: geometry.size, final: false)
                            return
                        }
                        gestureIsPan = true
                        if value.translation.width.isFinite, value.translation.height.isFinite { dragOffset = value.translation }
                    }
                    .onEnded { value in
                        canvasFocused = true
                        let wasPan = gestureIsPan
                        gestureIsPan = false
                        if let member = draggedMember, let token = pointDragToken {
                            queuePointDrag(member, token: token, location: value.location, size: geometry.size, final: true)
                            return
                        }
                        if hypot(value.translation.width, value.translation.height) < 3 {
                            if let item = hit(value.location, size: geometry.size, pointOnly: false), item.interaction?.canClick == true { click(item.id) }
                            return
                        }
                        guard wasPan, hasCurrentSnapshot, validViewport, geometry.size.width > 0, geometry.size.height > 0 else { dragOffset = .zero; return }
                        let dx = -Double(value.translation.width / geometry.size.width) * (bounds.xMax - bounds.xMin)
                        let dy = Double(value.translation.height / geometry.size.height) * (bounds.yMax - bounds.yMin)
                        dragOffset = .zero
                        let next = PlotBounds2D(xMin: bounds.xMin + dx, xMax: bounds.xMax + dx,
                                                yMin: bounds.yMin + dy, yMax: bounds.yMax + dy)
                        if (try? next.validate()) != nil { setBounds(next, "平移图像") }
                    })
                .simultaneousGesture(MagnifyGesture().onChanged { value in
                    if let token = pointDragToken { interactionWorker?.cancel(); finishPointDrag(token) }
                    if value.magnification.isFinite { gestureScale = min(10_000, max(0.0001, value.magnification)) }
                }
                    .onEnded { value in gestureScale = 1; zoom(1 / Double(value.magnification)) })
                .focusable(interactions: .edit)
                .focused($canvasFocused)
                .onKeyPress(.leftArrow, phases: [.down, .repeat]) { press in
                    if press.modifiers.contains(.option) { nudge(x: -1, y: 0) } else { moveTrace(-1) }
                    return .handled
                }
                .onKeyPress(.rightArrow, phases: [.down, .repeat]) { press in
                    if press.modifiers.contains(.option) { nudge(x: 1, y: 0) } else { moveTrace(1) }
                    return .handled
                }
                .onKeyPress(.upArrow, phases: [.down, .repeat]) { press in
                    guard press.modifiers.contains(.option) else { return .ignored }
                    nudge(x: 0, y: 1); return .handled
                }
                .onKeyPress(.downArrow, phases: [.down, .repeat]) { press in
                    guard press.modifiers.contains(.option) else { return .ignored }
                    nudge(x: 0, y: -1); return .handled
                }
                .onKeyPress(.return) {
                    guard let member = traceSelection ?? lastTracedMember else { return .ignored }
                    click(member); return .handled
                }
                .accessibilityHidden(true)
                .background {
                    NativePlotTraceAccessibility(
                        label: "二维数学图像，\(snapshot.curves.count) 个图形分量",
                        value: traceDescription, step: moveTrace, actions: traceActions
                    )
                }
            }
            if !snapshot.errors.isEmpty || !snapshot.warnings.immediate.isEmpty
                || !snapshot.warnings.samplingDetails.isEmpty || interactionError != nil {
                Divider()
                diagnostics
            }
        }
        .task(id: workspace) { await render() }
        .onChange(of: workspace) { _, _ in tone.stop() }
        .onChange(of: audioEnabled) { _, enabled in
            if enabled { playTrace() } else { tone.stop() }
        }
        .onChange(of: traceSelection) { _, selected in
            trace = nil; traceLabel = ""; traceIndex = 0
            lastTracedMember = selected
            tone.stop()
        }
        .onDisappear {
            renderState.cancel()
            tone.stop(); interactionWorker?.cancel()
            if let token = pointDragToken { finishPointDrag(token) }
            interactionWorker = nil; gestureIsPan = false; dragOffset = .zero; gestureScale = 1
        }
    }

    /// Reserve a compact, scrollable area outside the plot. No point,
    /// tick label or drag target should sit beneath a warning material.
    private var diagnostics: some View {
        let details = snapshot.warnings.samplingDetails
        let messages = snapshot.errors + snapshot.warnings.immediate + (showsSamplingDetails ? details : [])
        let count = messages.count + (interactionError == nil ? 0 : 1)
        return VStack(alignment: .leading, spacing: 0) {
            if !details.isEmpty {
                Button {
                    showsSamplingDetails.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "info.circle")
                        ViewThatFits(in: .horizontal) {
                            Text("有限采样不能证明曲线连续，也可能遗漏局部细节。").fixedSize()
                            Text("有限采样的局限")
                        }
                        Spacer(minLength: 0)
                        Image(systemName: showsSamplingDetails ? "chevron.up" : "chevron.down")
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .accessibilityIdentifier("workspace.plot2d.sampling")
                .accessibilityLabel("有限采样不能证明曲线连续，也可能遗漏局部细节。")
                .accessibilityValue(showsSamplingDetails ? "已展开" : "已收起")
                .help("查看每条曲线的采样说明")
            }
            if count > 0 {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        if let interactionError {
                            Text(interactionError).foregroundStyle(.red)
                                .accessibilityIdentifier("workspace.plot2d.interaction-error")
                        }
                        ForEach(Array(messages.enumerated()), id: \.offset) { _, message in
                            Text(verbatim: message)
                                .accessibilityIdentifier("workspace.plot2d.diagnostic")
                        }
                    }
                    .font(.caption).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 3)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: CGFloat(min(4, count) * 30 + 6))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("workspace.plot2d.errors")
    }

    private var tracePicker: some View {
        Picker("追踪图形", selection: $traceSelection) {
            Text("自动选择").tag(Optional<NativePlotMemberID>.none)
            ForEach(snapshot.curves, id: \.id) { curve in
                Text(curve.label).tag(Optional(curve.id))
            }
        }
        .pickerStyle(.menu).labelsHidden().controlSize(.small)
        .frame(minWidth: 88, maxWidth: 160)
        .accessibilityLabel("追踪图形")
        .accessibilityHint("选择文档中的一个图形或列表分量，以便键盘、坐标与声音追踪。")
    }

    private var traceActions: [(String, () -> Void)] {
        guard hasCurrentSnapshot, pointDragToken == nil,
              let member = traceSelection ?? lastTracedMember,
              let interaction = snapshot.curves.first(where: { $0.id == member })?.interaction else { return [] }
        var result: [(String, () -> Void)] = []
        if interaction.canClick {
            result.append(("执行所选图形点击动作", { click(member) }))
        }
        if interaction.dragAxes.contains("x") {
            result.append(("向左移动所选点", { nudge(x: -1, y: 0) }))
            result.append(("向右移动所选点", { nudge(x: 1, y: 0) }))
        }
        if interaction.dragAxes.contains("y") {
            result.append(("向上移动所选点", { nudge(x: 0, y: 1) }))
            result.append(("向下移动所选点", { nudge(x: 0, y: -1) }))
        }
        return result
    }

    private var traceDescription: String {
        guard let trace = currentTrace else { return "尚未选择追踪点" }
        return "\(traceLabel)，x 等于 \(AxiomFormatting.number(trace.x))，y 等于 \(AxiomFormatting.number(trace.y))"
    }

    private func render() async {
        guard !Task.isCancelled else { return }
        let request = renderState.begin(workspace)
        trace = nil; traceLabel = ""; traceIndex = 0
        tone.stop()
        do { try await NativeFormulaTextView.waitForTypingPause() } catch { return }
        let document = request.input, bounds = bounds
        let worker = Task.detached(priority: .userInitiated) {
            var result = PlotSnapshot2D()
            do { try bounds.validate() }
            catch { result.errors.append(error.localizedDescription); return result }
            result.bounds = bounds
            let graphs = document.blocks.filter { $0.enabled && $0.kind == .plot2D && !$0.source.isEmpty }
            guard !graphs.isEmpty else { return result }
            // One captured set of definitions per render, shared by every
            // block. Never cache it across revisions or other documents.
            let definitions = Result { try WorkspaceEvaluator.makeEngine(document).0 }
            for block in graphs {
                if Task.isCancelled { break }
                do {
                    let title = block.title.isEmpty ? block.source : block.title
                    let prepared = try WorkspaceStatisticalPlotter.prepare(source: block.source, document: document, preparedEngine: definitions.get())
                    let interaction: PlotInteractionDescription?
                    do { interaction = try WorkspacePlotInteractions.describe(blockID: block.id, in: document, preparedEngine: prepared.engine) }
                    catch {
                        interaction = nil
                        if block.interaction != nil { result.errors.append(title + "：" + error.localizedDescription) }
                    }
                    let start = result.curves.count
                    let warnings: [String]
                    let isPrimitive: Bool
                    if prepared.statisticalPlan != nil { isPrimitive = false }
                    else if block.plotKind == "primitive" { isPrimitive = true }
                    else { isPrimitive = try WorkspacePrimitivePlotter.matches(source: block.source, document: document, preparedEngine: prepared.engine) }
                    if let plan = prepared.statisticalPlan {
                        let options = try StatisticalPlotOptions(configuration: block.statisticalPlot)
                        let series = try WorkspaceStatisticalPlotter.series2D(plan: plan, options: options)
                        let regions = WorkspaceStatisticalPlotter.regionSeries(series)
                        let presentation = try NativePlotSeriesColors.region2D(regions, style: block.style, document: document, preparedEngine: prepared.engine)
                        for member in presentation.visibleMembers {
                            do {
                                let region = member.geometry
                                let drawing = try NativePlotColors.drawing2D(region.boundary, colors: member.colors, bounds: bounds, singleVertexDotsOnly: true)
                                // Resolve the original marks and their colors before viewport clipping.
                                let polygons = try region.polygons.map { try PlotRendering.clipPolygon($0, bounds: bounds) }
                                result.curves.append(RenderedCurve(block: block, curve: region.boundary, colors: member.colors,
                                    drawing: drawing, polygons: polygons, path: member.path, fillOpacityScale: 1))
                            } catch {
                                let identity = NativePlotMemberID(blockID: block.id, path: member.path)
                                result.errors.append(identity.label(title: title) + "：" + error.localizedDescription)
                            }
                        }
                        warnings = presentation.diagnostics
                    } else if isPrimitive {
                        let primitives = try WorkspacePrimitivePlotter.evaluate(source: block.source, document: document, dimension: 2, bounds2D: bounds, preparedEngine: prepared.engine)
                        let presentation = try NativePrimitivePlotColors.twoDimensional(primitives.series, style: block.style, document: document, preparedEngine: prepared.engine)
                        for member in presentation.visibleMembers {
                            do {
                                let region = member.geometry
                                let drawing = try NativePlotColors.drawing2D(region.boundary, colors: member.colors, bounds: bounds)
                                // Fill colors belong to the original polygons.
                                // Keep an empty slot when clipping removes one.
                                let polygons = try region.polygons.map { try PlotRendering.clipPolygon($0, bounds: bounds) }
                                result.curves.append(RenderedCurve(block: block, curve: region.boundary, colors: member.colors,
                                    drawing: drawing, polygons: polygons, path: member.path, fillOpacityScale: 1))
                            } catch {
                                let identity = NativePlotMemberID(blockID: block.id, path: member.path)
                                result.errors.append(identity.label(title: title) + "：" + error.localizedDescription)
                            }
                        }
                        warnings = presentation.diagnostics
                    } else if let relation = WorkspacePlotter.relation(block.source), ["<", "<=", ">", ">="].contains(relation.op) {
                        let series = try WorkspacePlotter.regionSeries2D(source: block.source, document: document, bounds: bounds, preparedEngine: prepared.engine)
                        let presentation = try NativePlotSeriesColors.region2D(series, style: block.style, document: document, preparedEngine: prepared.engine)
                        for member in presentation.visibleMembers {
                            do {
                                let region = member.geometry
                                let drawing = try NativePlotColors.drawing2D(region.boundary, colors: member.colors, bounds: bounds)
                                result.curves.append(RenderedCurve(block: block, curve: region.boundary, colors: member.colors,
                                    drawing: drawing, polygons: region.polygons,
                                    strictBoundary: relation.op == "<" || relation.op == ">", path: member.path))
                            } catch {
                                let identity = NativePlotMemberID(blockID: block.id, path: member.path)
                                result.errors.append(identity.label(title: title) + "：" + error.localizedDescription)
                            }
                        }
                        warnings = presentation.diagnostics
                    } else {
                        let series = try WorkspacePlotter.curveSeries2D(source: block.source, document: document, bounds: bounds, preparedEngine: prepared.engine)
                        let presentation = try NativePlotSeriesColors.curve2D(series, style: block.style, document: document, preparedEngine: prepared.engine)
                        for member in presentation.visibleMembers {
                            do {
                                let drawing = try NativePlotColors.drawing2D(member.geometry, colors: member.colors, bounds: bounds)
                                result.curves.append(RenderedCurve(block: block, curve: member.geometry, colors: member.colors,
                                    drawing: drawing, path: member.path))
                            } catch {
                                let identity = NativePlotMemberID(blockID: block.id, path: member.path)
                                result.errors.append(identity.label(title: title) + "：" + error.localizedDescription)
                            }
                        }
                        warnings = presentation.diagnostics
                    }
                    for warning in warnings {
                        result.warnings.append(warning, for: title)
                    }
                    for index in start..<result.curves.count {
                        let path = result.curves[index].path
                        result.curves[index].interaction = interaction?.members.first { $0.path == path }
                    }
                } catch { result.errors.append("\(block.title.isEmpty ? block.source : block.title)：\(error.localizedDescription)") }
            }
            return result
        }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        if !Task.isCancelled, renderState.complete(result, for: request) {
            if let selected = traceSelection, !result.curves.contains(where: { $0.id == selected }) { traceSelection = nil }
            if let previous = lastTracedMember, !result.curves.contains(where: { $0.id == previous }) { lastTracedMember = nil }
            trace = nil; traceLabel = ""; traceIndex = 0
            tone.stop()
        }
    }

    private func hit(_ location: CGPoint, size: CGSize, pointOnly: Bool) -> RenderedCurve? {
        guard hasCurrentSnapshot, snapshot.bounds == bounds else { return nil }
        for item in snapshot.curves.reversed() {
            if pointOnly {
                guard let point = item.interaction?.point, item.interaction?.dragAxes.isEmpty == false else { continue }
                let pixel = project(point, size: size)
                if hypot(pixel.x - location.x, pixel.y - location.y) <= 12 { return item }
            } else {
                guard item.interaction?.canClick == true else { continue }
                for dot in item.drawing.dots {
                    let pixel = project(dot.point, size: size)
                    if hypot(pixel.x - location.x, pixel.y - location.y) <= 10 { return item }
                }
                for group in item.drawing.groups {
                    for edge in group {
                        let a = project(edge.start, size: size), b = project(edge.end, size: size)
                        let dx = b.x - a.x, dy = b.y - a.y, norm = dx * dx + dy * dy
                        let t = norm > 0 ? min(1, max(0, ((location.x - a.x) * dx + (location.y - a.y) * dy) / norm)) : 0
                        if hypot(location.x - a.x - t * dx, location.y - a.y - t * dy) <= CGFloat(max(6, item.block.style.lineWidth)) { return item }
                    }
                }
                for polygon in item.polygons where !polygon.isEmpty {
                    var shape = Path(); shape.move(to: project(polygon[0], size: size))
                    for point in polygon.dropFirst() { shape.addLine(to: project(point, size: size)) }
                    shape.closeSubpath()
                    if shape.contains(location) { return item }
                }
            }
        }
        return nil
    }

    private func queuePointDrag(_ member: NativePlotMemberID, token: UUID, location: CGPoint, size: CGSize, final: Bool) {
        guard validViewport, size.width > 0, size.height > 0 else { return }
        let position = Point2D(x: bounds.xMin + Double(location.x / size.width) * (bounds.xMax - bounds.xMin),
                               y: bounds.yMax - Double(location.y / size.height) * (bounds.yMax - bounds.yMin))
        queuePointDrag(member, token: token, position: position, final: final)
    }

    private func queuePointDrag(_ member: NativePlotMemberID, token: UUID, position: Point2D, final: Bool) {
        interactionWorker?.cancel()
        let original = workspace
        interactionWorker = Task {
            let worker = Task.detached(priority: .userInitiated) {
                Result { try WorkspacePlotInteractions.drag(blockID: member.blockID, path: member.path, to: position, in: original) }
            }
            let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, pointDragToken == token else { return }
            switch result {
            case .success(let changed):
                if updateInteraction(token, changed, original) { interactionError = nil }
                else { interactionError = "文档已发生其他编辑，本次拖动已停止。"; finishPointDrag(token); return }
            case .failure(let error): interactionError = error.localizedDescription
            }
            if final { finishPointDrag(token) }
        }
    }

    private func finishPointDrag(_ token: UUID) {
        endInteraction(token); pointDragToken = nil; draggedMember = nil; dragOffset = .zero
    }

    private func click(_ member: NativePlotMemberID) {
        guard pointDragToken == nil, hasCurrentSnapshot,
              snapshot.curves.first(where: { $0.id == member })?.interaction?.canClick == true else { return }
        interactionWorker?.cancel()
        let original = workspace
        interactionWorker = Task {
            let worker = Task.detached(priority: .userInitiated) {
                Result { try WorkspacePlotInteractions.click(blockID: member.blockID, path: member.path, in: original) }
            }
            let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let changed): interactionError = commitInteraction(changed, "点击图形动作", original) ? nil : "文档已改变，请重新点击。"
            case .failure(let error): interactionError = error.localizedDescription
            }
        }
    }

    private func nudge(x: Double, y: Double) {
        guard pointDragToken == nil, hasCurrentSnapshot,
              let member = traceSelection ?? lastTracedMember,
              let point = snapshot.curves.first(where: { $0.id == member })?.interaction?.point else { return }
        let token = beginInteraction("移动图形点")
        pointDragToken = token; draggedMember = member
        let target = NativePlotWorkflow.keyboardDestination(point, x: x, y: y, bounds: bounds)
        queuePointDrag(member, token: token, position: target, final: true)
    }

    private func drawCurve(_ item: RenderedCurve, context: inout GraphicsContext, size: CGSize) {
        let width = CGFloat(item.block.style.lineWidth)
        for dot in item.drawing.dots {
            let point = project(dot.point, size: size), diameter = max(6, width * 2)
            let marker = Path(ellipseIn: CGRect(x: point.x - diameter / 2, y: point.y - diameter / 2,
                                               width: diameter, height: diameter))
            if item.strictBoundary { context.stroke(marker, with: .color(dot.color.color()), lineWidth: width) }
            else { context.fill(marker, with: .color(dot.color.color())) }
        }
        for group in item.drawing.groups {
            guard let first = group.first else { continue }
            if group.allSatisfy({ $0.first == first.first && $0.second == first.first }) {
                var path = Path()
                path.move(to: project(first.start, size: size))
                for edge in group { path.addLine(to: project(edge.end, size: size)) }
                context.stroke(path, with: .color(first.first.color()),
                               style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round,
                                                  dash: item.strictBoundary ? [6, 5] : []))
                continue
            }
            var traveled: CGFloat = 0
            for line in group {
                let from = project(line.start, size: size), to = project(line.end, size: size)
                let length = hypot(to.x - from.x, to.y - from.y)
                guard length.isFinite, length > 0 else { continue }
                var edge = Path()
                edge.move(to: from); edge.addLine(to: to)
                // Carry the screen-space dash phase across sampled edges. A
                // phase reset on every short edge would fill excluded borders.
                context.stroke(edge, with: .linearGradient(AnyGradient(Gradient(colors: [line.first.color(), line.second.color()])),
                                                           startPoint: from, endPoint: to),
                               style: StrokeStyle(lineWidth: width, lineCap: .butt,
                                                  dash: item.strictBoundary ? [6, 5] : [],
                                                  dashPhase: traveled.truncatingRemainder(dividingBy: 11)))
                traveled = (traveled + length).truncatingRemainder(dividingBy: 11)
            }
        }
    }

    private func project(_ point: Point2D, size: CGSize) -> CGPoint {
        let x = CGFloat((point.x - bounds.xMin) / (bounds.xMax - bounds.xMin)) * size.width
        let y = CGFloat((bounds.yMax - point.y) / (bounds.yMax - bounds.yMin)) * size.height
        return CGPoint(x: (x - size.width / 2) * gestureScale + size.width / 2 + dragOffset.width,
                       y: (y - size.height / 2) * gestureScale + size.height / 2 + dragOffset.height)
    }

    private func contains(_ point: Point2D) -> Bool {
        point.isFinite && validViewport && (bounds.xMin...bounds.xMax).contains(point.x) && (bounds.yMin...bounds.yMax).contains(point.y)
    }

    private func drawGrid(_ context: inout GraphicsContext, size: CGSize) {
        guard validViewport else { return }
        let dx = tickStep(bounds.xMax - bounds.xMin), dy = tickStep(bounds.yMax - bounds.yMin)
        guard dx > 0, dy > 0, dx.isFinite, dy.isFinite else { return }
        if workspace.settings.showGrid {
            var grid = Path()
            for index in 0...20 {
                let x = ceil(bounds.xMin / dx) * dx + Double(index) * dx
                if x.isFinite, x >= bounds.xMin, x <= bounds.xMax {
                    grid.move(to: project(Point2D(x: x, y: bounds.yMin), size: size))
                    grid.addLine(to: project(Point2D(x: x, y: bounds.yMax), size: size))
                }
                let y = ceil(bounds.yMin / dy) * dy + Double(index) * dy
                if y.isFinite, y >= bounds.yMin, y <= bounds.yMax {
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
            if x.isFinite, x >= bounds.xMin, x <= bounds.xMax {
                let location = project(Point2D(x: x, y: min(bounds.yMax, max(bounds.yMin, 0))), size: size)
                context.draw(Text(AxiomFormatting.number(x, digits: 5)).font(.caption2).foregroundStyle(.secondary),
                             at: CGPoint(x: location.x + 3, y: min(size.height - 12, max(12, location.y + 12))), anchor: .leading)
            }
            let y = ceil(bounds.yMin / dy) * dy + Double(index) * dy
            if y.isFinite, y >= bounds.yMin, y <= bounds.yMax, abs(y) > dy * 1e-6 {
                let location = project(Point2D(x: min(bounds.xMax, max(bounds.xMin, 0)), y: y), size: size)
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
        if let token = pointDragToken { interactionWorker?.cancel(); finishPointDrag(token) }
        let cx = bounds.xMin / 2 + bounds.xMax / 2, cy = bounds.yMin / 2 + bounds.yMax / 2
        let rx = ((bounds.xMax - bounds.xMin) / 2) * factor, ry = ((bounds.yMax - bounds.yMin) / 2) * factor
        let next = PlotBounds2D(xMin: cx - rx, xMax: cx + rx, yMin: cy - ry, yMax: cy + ry)
        if (try? next.validate()) != nil { setBounds(next, "缩放图像") }
    }

    private func updateTrace(_ location: CGPoint, size: CGSize) {
        guard validViewport, hasCurrentSnapshot, snapshot.bounds == bounds else { return }
        var nearest: (point: Point2D, label: String, distance: Double, id: NativePlotMemberID, index: Int)?
        for curve in snapshot.curves where traceSelection == nil || curve.id == traceSelection {
            var pointIndex = 0
            for point in curve.curve.segments.joined() where contains(point) {
                let projected = project(point, size: size)
                let distance = pow(projected.x - location.x, 2) + pow(projected.y - location.y, 2)
                if nearest == nil || distance < nearest!.distance { nearest = (point, curve.label, distance, curve.id, pointIndex) }
                pointIndex += 1
            }
        }
        if let nearest, nearest.distance < 2500 {
            trace = nearest.point; traceLabel = nearest.label
            traceIndex = nearest.index; lastTracedMember = nearest.id
            playTrace()
        } else if trace != nil {
            // Keep the chosen curve for the next arrow key, but never report
            // a stale coordinate when the pointer has moved into empty space.
            trace = nil; traceLabel = ""; traceIndex = 0
            tone.stop()
        }
    }

    @discardableResult
    private func moveTrace(_ step: Int) -> Bool {
        guard hasCurrentSnapshot, snapshot.bounds == bounds else { return false }
        let preferred = traceSelection ?? lastTracedMember
        let chosen = preferred.flatMap { identity in snapshot.curves.first { $0.id == identity } } ?? snapshot.curves.first
        guard let curve = chosen else { return false }
        let points = curve.curve.segments.joined().filter(contains)
        guard !points.isEmpty else { return false }
        if trace == nil || lastTracedMember != curve.id {
            traceIndex = step < 0 ? points.count - 1 : 0
        } else {
            traceIndex = max(0, min(points.count - 1, traceIndex + step))
        }
        trace = points[traceIndex]
        traceLabel = curve.label
        lastTracedMember = curve.id
        playTrace()
        return true
    }

    private func playTrace() {
        guard audioEnabled, validViewport, let trace = currentTrace, contains(trace) else { return }
        do { try tone.play(normalizedY: (trace.y - bounds.yMin) / (bounds.yMax - bounds.yMin),
                           normalizedX: (trace.x - bounds.xMin) / (bounds.xMax - bounds.xMin)) }
        catch { interactionError = "声音追踪：\(error.localizedDescription)"; audioEnabled = false }
    }
}
#endif
