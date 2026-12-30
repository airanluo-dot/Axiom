#if os(macOS)
import SwiftUI
import AxiomGeometry
import AxiomDocument
import AxiomPlot

struct GeometryEditor: View {
    @Binding var source: String
    var settings: WorkspaceSettings
    @State private var scene = GeometryDocument()
    @State private var values: [String: GeometryValue] = [:]
    @State private var selected: [String] = []
    @State private var tool = ConstructionTool.select
    @State private var message = "选择“点”后点击画布，或拖动已有的自由点。"
    @State private var dragging: String?
    @State private var dragOriginalSource: String?
    @State private var dragChanged = false
    @State private var pendingDragScene: GeometryDocument?
    @State private var parameter = 1.0
    @State private var secondParameter = 0.0
    @State private var showsSource = false
    @State private var sourceError: String?
    @State private var constraintResidual: Double?
    private var validViewport: Bool {
        (try? PlotBounds2D(xMin: settings.xMin, xMax: settings.xMax, yMin: settings.yMin, yMax: settings.yMax).validate()) != nil
    }

    private enum ConstructionTool: String, CaseIterable {
        case select = "选择", point = "点", line = "直线", segment = "线段", ray = "射线", circle = "圆", midpoint = "中点"
        case perpendicular = "垂线", parallel = "平行线", perpendicularBisector = "垂直平分线", intersection = "交点"
        case polygon = "多边形", circumcircle = "三点圆", angleBisector = "角平分线", arc = "圆弧"
        case translate = "平移", rotate = "旋转", reflect = "轴对称", dilate = "位似"

        var required: Int {
            switch self {
            case .select, .point, .polygon: return 0
            case .translate: return 1
            case .circumcircle, .angleBisector, .arc: return 3
            default: return 2
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("工具", selection: $tool) {
                    ForEach(ConstructionTool.allCases, id: \.rawValue) { Text($0.rawValue).tag($0) }
                }.frame(width: 210).disabled(sourceError != nil)
                if [.translate, .rotate, .dilate].contains(tool) {
                    TextField(tool == .rotate ? "弧度" : tool == .dilate ? "比例" : "Δx", value: $parameter, format: .number)
                        .frame(width: 100)
                    if tool == .translate { TextField("Δy", value: $secondParameter, format: .number).frame(width: 100) }
                }
                if tool == .polygon {
                    Button("完成多边形") { construct() }.disabled(selected.count < 3)
                }
                Spacer()
                Menu("约束") {
                    Button("水平") { addConstraint(GeometryConstraint.horizontal) }.disabled(selected.count != 2)
                    Button("竖直") { addConstraint(GeometryConstraint.vertical) }.disabled(selected.count != 2)
                    Button("重合") { addConstraint(GeometryConstraint.coincident) }.disabled(selected.count != 2)
                    Button("平行") { addConstraint(GeometryConstraint.parallel) }.disabled(selected.count != 2)
                    Button("垂直") { addConstraint(GeometryConstraint.perpendicular) }.disabled(selected.count != 2)
                }.menuStyle(.borderlessButton).fixedSize().disabled(sourceError != nil)
                if !scene.constraints.isEmpty { Button("求解约束") { solveConstraints() }.disabled(sourceError != nil) }
                Toggle("数据", isOn: $showsSource).toggleStyle(.button).controlSize(.small)
            }
            Text(message).font(.callout).foregroundStyle(.secondary)
            if let sourceError { Text(sourceError).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
            if pendingDragScene != nil {
                VStack(alignment: .leading, spacing: 6) {
                    Text(sourceError == nil ? "拖动期间源文档发生了另一项更改。当前画布显示文档版本，拖动版本已另行保留。" : "拖动期间源文档发生了另一项更改。当前源数据无法解析，拖动版本已另行保留。")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("应用保留的拖动版本") {
                            guard let preserved = pendingDragScene else { return }
                            do {
                                let checked = try preserved.evaluate()
                                let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                                let saved = String(decoding: try encoder.encode(preserved), as: UTF8.self)
                                scene = preserved; values = checked; sourceError = nil; pendingDragScene = nil; source = saved
                                message = "已应用保留的拖动；可通过撤销恢复此前文档版本。"
                            } catch { message = error.localizedDescription }
                        }
                        Button("保留当前文档版本") { pendingDragScene = nil }
                    }.controlSize(.small)
                }
            }
            if !validViewport { Text("请先在检查器设置有限且递增的坐标范围。").font(.caption).foregroundStyle(.red) }
            HSplitView {
                GeometryReader { geometry in
                    Canvas { context, size in
                        guard validViewport else { return }
                        context.clip(to: Path(CGRect(origin: .zero, size: size)))
                        var axes = Path()
                        axes.move(to: project(GeometryPoint(x: settings.xMin, y: 0), size))
                        axes.addLine(to: project(GeometryPoint(x: settings.xMax, y: 0), size))
                        axes.move(to: project(GeometryPoint(x: 0, y: settings.yMin), size))
                        axes.addLine(to: project(GeometryPoint(x: 0, y: settings.yMax), size))
                        context.stroke(axes, with: .color(.secondary.opacity(0.25)), lineWidth: 1)
                        for node in scene.nodes {
                            guard let value = values[node.id] else { continue }
                            draw(value, label: node.label, selected: selected.contains(node.id), context: &context, size: size)
                        }
                    }
                    .background(Color(nsColor: .textBackgroundColor))
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { tap in clicked(tap.location, geometry.size) })
                    .simultaneousGesture(DragGesture(minimumDistance: 3).onChanged { drag in
                        guard sourceError == nil, validViewport, pendingDragScene == nil else { return }
                        if dragging == nil {
                            dragging = nearestPoint(drag.startLocation, geometry.size)
                            dragOriginalSource = source; dragChanged = false
                        }
                        guard let dragging else { return }
                        guard dragOriginalSource == source else { message = "文档在拖动期间改变；松开后可选择保留哪个版本。"; return }
                        do {
                            let before = scene
                            try scene.movePoint(id: dragging, to: unproject(drag.location, geometry.size))
                            values = try scene.evaluate()
                            if scene != before { dragChanged = true }
                            message = "拖动保持构造依赖与约束。"
                        } catch { message = error.localizedDescription }
                    }.onEnded { _ in
                        guard dragging != nil else { return }
                        let original = dragOriginalSource, changed = dragChanged
                        dragging = nil
                        dragOriginalSource = nil; dragChanged = false
                        if source != original {
                            if changed { pendingDragScene = scene }
                            load()
                            message = changed ? "拖动与文档版本均已保留，请选择要应用的版本。" : "已载入更新后的文档。"
                        } else if changed { commit() }
                    })
                    .accessibilityLabel("动态几何画布")
                    .accessibilityHint("几何对象与数值坐标也可在右侧对象列表编辑。")
                }
                .frame(minWidth: 280, minHeight: 350)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("对象").font(.headline)
                        ForEach(scene.nodes) { node in
                            VStack(alignment: .leading, spacing: 4) {
                                Button {
                                    select(node.id)
                                } label: {
                                    HStack {
                                        Image(systemName: selected.contains(node.id) ? "checkmark.circle.fill" : "circle")
                                        Text(node.label.isEmpty ? String(node.id.prefix(8)) : node.label)
                                        Spacer()
                                    }
                                }.buttonStyle(.plain)
                                if let value = values[node.id] {
                                    Text(measurement(value)).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                    if case .point(let point) = value, selected.contains(node.id) {
                                        HStack {
                                            TextField("x", value: pointBinding(node.id, point, x: true), format: .number)
                                            TextField("y", value: pointBinding(node.id, point, x: false), format: .number)
                                        }.textFieldStyle(.roundedBorder)
                                    }
                                }
                            }
                            .contextMenu {
                                Button("删除对象", role: .destructive) {
                                    var changed = scene
                                    changed.nodes.removeAll { $0.id == node.id }
                                    do { _ = try changed.evaluate(); _ = try changed.constraintResiduals(); scene = changed; commit() }
                                    catch { message = "该对象仍被构造引用：\(error.localizedDescription)" }
                                }
                            }
                            Divider()
                        }
                        if !scene.constraints.isEmpty {
                            Text("\(scene.constraints.count) 个几何约束").font(.caption)
                            if let constraintResidual {
                                Text("最大残差：\(AxiomFormatting.number(constraintResidual))")
                                    .font(.caption).foregroundStyle(constraintResidual <= 1e-8 ? Color.secondary : Color.orange)
                            }
                            ForEach(Array(scene.constraints.enumerated()), id: \.offset) { index, constraint in
                                HStack {
                                    Text(constraintName(constraint)).font(.caption)
                                    Spacer()
                                    Button("移除此约束", systemImage: "trash") {
                                        scene.constraints.remove(at: index)
                                        commit()
                                    }.labelStyle(.iconOnly).buttonStyle(.borderless)
                                }
                            }
                        }
                    }.padding(10)
                }.frame(minWidth: 180, idealWidth: 215, maxWidth: 300).disabled(sourceError != nil)
            }
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
            if sourceError == nil {
                GeometryClaimsPanel(document: scene, values: values, selection: selected, replace: applyGeometryChange)
                    .disabled(dragging != nil || pendingDragScene != nil)
            } else {
                Text("画布保留上一有效版本。修正源数据后可重新检验几何命题。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if showsSource {
                TextEditor(text: $source).font(.system(.caption, design: .monospaced)).frame(minHeight: 150, maxHeight: 250)
                    .accessibilityLabel("可编辑的几何 JSON 数据")
            }
        }
        .onAppear { load() }
        .onChange(of: source) { _, value in
            if dragging == nil { load() }
            else if value != dragOriginalSource { message = "文档在拖动期间改变；当前拖动将在松开后保留，尚未覆盖文档。" }
        }
        .onChange(of: tool) { _, value in
            selected = []
            message = value == .point ? "点击画布放置点。" : value == .select ? "选择对象或拖动自由点；右侧可编辑坐标。" : "依次选择 \(value.required == 0 ? "多个" : String(value.required)) 个对象以构造\(value.rawValue)。"
        }
    }

    private func load() {
        do {
            let loaded = source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? GeometryDocument() : try JSONDecoder().decode(GeometryDocument.self, from: Data(source.utf8))
            values = try loaded.evaluate()
            constraintResidual = try loaded.constraintResiduals().map(abs).max()
            scene = loaded
            sourceError = nil
        } catch { sourceError = error.localizedDescription; showsSource = true }
    }

    private func commit() {
        guard sourceError == nil else { return }
        do {
            values = try scene.evaluate()
            constraintResidual = try scene.constraintResiduals().map(abs).max()
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            source = String(decoding: try encoder.encode(scene), as: UTF8.self)
        } catch { message = error.localizedDescription }
    }

    private func applyGeometryChange(_ replacement: GeometryDocument, expected: GeometryDocument) -> Bool {
        guard sourceError == nil, dragging == nil, pendingDragScene == nil, scene == expected else {
            message = "几何文档已改变；请检查当前对象后重新应用这项编辑。"; return false
        }
        do {
            let checked = try replacement.evaluate()
            let residual = try replacement.constraintResiduals().map(abs).max()
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let saved = String(decoding: try encoder.encode(replacement), as: UTF8.self)
            scene = replacement; values = checked; constraintResidual = residual; source = saved
            return true
        } catch { message = error.localizedDescription; return false }
    }

    private func clicked(_ location: CGPoint, _ size: CGSize) {
        guard sourceError == nil, validViewport, size.width > 0, size.height > 0 else { return }
        if tool == .point {
            add(.freePoint(unproject(location, size)))
        } else if let point = nearestPoint(location, size) { select(point) }
        else {
            let world = unproject(location, size), tolerance = (settings.xMax - settings.xMin) * 12 / Double(size.width)
            if let node = scene.nodes.first(where: { node in
                guard let value = values[node.id] else { return false }
                switch value {
                case .line(let line): return abs(line.signedDistance(to: world)) < tolerance
                case .circle(let circle): return abs(circle.center.distance(to: world) - circle.radius) < tolerance
                case .segment(let segment): return abs(world.distance(to: segment.start) + world.distance(to: segment.end) - segment.length) < tolerance
                default: return false
                }
            }) { select(node.id) }
        }
    }

    private func select(_ id: String) {
        if selected.contains(id) { selected.removeAll { $0 == id } }
        else { selected.append(id) }
        if tool.required > 0, selected.count == tool.required { construct() }
    }

    private func construct() {
        guard sourceError == nil else { return }
        guard selected.count >= tool.required else { return }
        let s = selected
        switch tool {
        case .select, .point: return
        case .line: add(.line(through: s[0], and: s[1]))
        case .segment: add(.segment(from: s[0], to: s[1]))
        case .ray: add(.ray(origin: s[0], through: s[1]))
        case .circle: add(.circle(center: s[0], through: s[1]))
        case .midpoint: add(.midpoint(s[0], s[1]))
        case .perpendicular: add(.perpendicular(line: s[0], through: s[1]))
        case .parallel: add(.parallel(line: s[0], through: s[1]))
        case .perpendicularBisector: add(.perpendicularBisector(s[0], s[1]))
        case .intersection: add(.intersection(first: s[0], second: s[1], branch: 0))
        case .polygon: if s.count >= 3 { add(.polygon(s)) }
        case .circumcircle: add(.circumcircle(s[0], s[1], s[2]))
        case .angleBisector: add(.angleBisector(first: s[0], vertex: s[1], second: s[2], external: false))
        case .arc: add(.arc(center: s[0], start: s[1], end: s[2], counterclockwise: true))
        case .translate: add(.translate(object: s[0], dx: parameter, dy: secondParameter))
        case .rotate: add(.rotate(object: s[0], center: s[1], angle: parameter))
        case .reflect: add(.reflect(object: s[0], line: s[1]))
        case .dilate: add(.dilate(object: s[0], center: s[1], factor: parameter))
        }
    }

    private func add(_ construction: GeometryConstruction) {
        var replacement = scene
        replacement.nodes.append(GeometryNode(label: "\(scene.nodes.count + 1)", construction: construction))
        do {
            _ = try replacement.evaluate()
            scene = replacement; selected = []; commit(); message = "已构造\(tool.rawValue)。"
        } catch { message = error.localizedDescription; selected = [] }
    }

    private func addConstraint(_ make: (String, String) -> GeometryConstraint) {
        guard selected.count == 2 else { return }
        var candidate = scene
        candidate.constraints.append(make(selected[0], selected[1]))
        do {
            let solution = try candidate.solvingConstraints()
            guard solution.converged else { message = "约束求解未收敛；未修改几何文档。"; return }
            scene = solution.document; commit(); message = "约束已应用。"
        } catch { message = error.localizedDescription }
    }

    private func solveConstraints() {
        do {
            let result = try scene.solvingConstraints()
            guard result.converged else { message = "约束求解未收敛，保留原有构造。"; return }
            scene = result.document
            commit()
            message = "约束求解已收敛；残差可在对象列表查看。"
        } catch { message = error.localizedDescription }
    }

    private func constraintName(_ constraint: GeometryConstraint) -> String {
        func name(_ id: String) -> String { scene.nodes.first(where: { $0.id == id }).map { $0.label.isEmpty ? String(id.prefix(8)) : $0.label } ?? String(id.prefix(8)) }
        switch constraint {
        case .fixedPoint(let point, _): return "固定点 \(name(point))"
        case .coincident(let a, let b): return "\(name(a)) 与 \(name(b)) 重合"
        case .distance(let a, let b, let value): return "\(name(a))–\(name(b)) 距离 \(AxiomFormatting.number(value))"
        case .horizontal(let a, let b): return "\(name(a))–\(name(b)) 水平"
        case .vertical(let a, let b): return "\(name(a))–\(name(b)) 竖直"
        case .pointOnLine(let point, let line): return "\(name(point)) 在直线 \(name(line)) 上"
        case .pointOnCircle(let point, let circle): return "\(name(point)) 在圆 \(name(circle)) 上"
        case .parallel(let a, let b): return "\(name(a)) 与 \(name(b)) 平行"
        case .perpendicular(let a, let b): return "\(name(a)) 与 \(name(b)) 垂直"
        case .angle(let a, let vertex, let b, let radians): return "∠\(name(a))\(name(vertex))\(name(b)) = \(AxiomFormatting.number(radians)) rad"
        case .equalLength(let a, let b, let c, let d): return "\(name(a))–\(name(b)) = \(name(c))–\(name(d))"
        }
    }

    private func pointBinding(_ id: String, _ point: GeometryPoint, x: Bool) -> Binding<Double> {
        Binding(get: { x ? point.x : point.y }, set: { number in
            do {
                try scene.movePoint(id: id, to: GeometryPoint(x: x ? number : point.x, y: x ? point.y : number))
                commit()
            } catch { message = error.localizedDescription }
        })
    }

    private func nearestPoint(_ point: CGPoint, _ size: CGSize) -> String? {
        scene.nodes.compactMap { node -> (String, CGFloat)? in
            guard let value = values[node.id], case .point(let p) = value else { return nil }
            let projected = project(p, size)
            let distance = hypot(projected.x - point.x, projected.y - point.y)
            return distance < 18 ? (node.id, distance) : nil
        }.min { $0.1 < $1.1 }?.0
    }

    private func project(_ point: GeometryPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: CGFloat((point.x - settings.xMin) / (settings.xMax - settings.xMin)) * size.width,
                y: CGFloat((settings.yMax - point.y) / (settings.yMax - settings.yMin)) * size.height)
    }
    private func unproject(_ point: CGPoint, _ size: CGSize) -> GeometryPoint {
        GeometryPoint(x: settings.xMin + Double(point.x / size.width) * (settings.xMax - settings.xMin),
                      y: settings.yMax - Double(point.y / size.height) * (settings.yMax - settings.yMin))
    }

    private func draw(_ value: GeometryValue, label: String, selected: Bool, context: inout GraphicsContext, size: CGSize) {
        let color: Color = selected ? .orange : .accentColor
        var path = Path()
        let span = max(settings.xMax - settings.xMin, settings.yMax - settings.yMin) * 3
        func line(_ a: GeometryPoint, _ b: GeometryPoint) { path.move(to: project(a, size)); path.addLine(to: project(b, size)) }
        func sampled(_ points: [GeometryPoint]) {
            guard let first = points.first else { return }
            path.move(to: project(first, size)); for p in points.dropFirst() { path.addLine(to: project(p, size)) }
        }
        switch value {
        case .point(let point):
            let p = project(point, size)
            context.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(color))
            context.draw(Text(label).font(.caption).foregroundStyle(color), at: CGPoint(x: p.x + 10, y: p.y - 10), anchor: .leading)
        case .line(let lineValue): line(lineValue.origin - lineValue.direction * span, lineValue.origin + lineValue.direction * span)
        case .segment(let segment): line(segment.start, segment.end)
        case .ray(let ray): line(ray.origin, ray.origin + ray.direction * span)
        case .circle(let circle): sampled((0...180).map { circle.point(at: Double($0) * 2 * .pi / 180) })
        case .polygon(let points):
            sampled(points); path.closeSubpath(); context.fill(path, with: .color(color.opacity(0.10)))
        case .arc(let arc): sampled((0...120).map { arc.point(at: Double($0) / 120) })
        case .conic(let conic):
            if let curve = try? PlotSampler2D.implicit(bounds: PlotBounds2D(xMin: settings.xMin, xMax: settings.xMax,
                                                                            yMin: settings.yMin, yMax: settings.yMax), resolution: 72,
                                                       function: { conic.value(at: GeometryPoint(x: $0, y: $1)) }) {
                for segment in curve.segments { sampled(segment.map { GeometryPoint(x: $0.x, y: $0.y) }) }
            }
        }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: selected ? 2.5 : 1.5, lineCap: .round, lineJoin: .round))
    }

    private func measurement(_ value: GeometryValue) -> String {
        if case .point(let point) = value { return "(\(AxiomFormatting.number(point.x)), \(AxiomFormatting.number(point.y)))" }
        var parts: [String] = []
        if let length = try? GeometryMeasurements.length(value) { parts.append("长度 \(AxiomFormatting.number(length))") }
        if let area = try? GeometryMeasurements.area(value) { parts.append("面积 \(AxiomFormatting.number(area))") }
        if case .line(let line) = value { parts.append("\(AxiomFormatting.number(line.a))x + \(AxiomFormatting.number(line.b))y + \(AxiomFormatting.number(line.c)) = 0") }
        return parts.joined(separator: " · ")
    }
}
#endif
