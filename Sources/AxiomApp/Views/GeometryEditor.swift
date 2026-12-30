#if os(macOS)
import SwiftUI
import AxiomGeometry
import AxiomDocument
import AxiomPlot
import AxiomMath
import AxiomAutomation

struct GeometryEditor: View {
    @Binding var source: String
    var settings: WorkspaceSettings
    var workspace: WorkspaceDocument
    var blockID: UUID
    @State private var scene = GeometryDocument()
    @State private var values: [String: GeometryValue] = [:]
    @State private var typedValues: [String: MathValue] = [:]
    @State private var renderings: [String: SpatialPrimitiveRenderResult] = [:]
    @State private var renderErrors: [String: String] = [:]
    @State private var expressionSource = ""
    @State private var geometryCreation: NativeGeometryCreationKind?
    @State private var creationSelection: [String] = []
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
        case select = "选择", point = "点", line = "直线", segment = "线段", vector = "向量", angle = "角", directedAngle = "有向角", ray = "射线", circle = "圆", midpoint = "中点"
        case perpendicular = "垂线", parallel = "平行线", perpendicularBisector = "垂直平分线", intersection = "交点"
        case polygon = "多边形", circumcircle = "三点圆", angleBisector = "角平分线", arc = "圆弧"
        case translate = "平移", rotate = "旋转", reflect = "轴对称", dilate = "位似"

        var required: Int {
            switch self {
            case .select, .point, .polygon: return 0
            case .translate: return 1
            case .circumcircle, .angleBisector, .arc, .angle, .directedAngle: return 3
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
                Menu("添加") {
                    Button("圆锥曲线…") { beginCreation(.conic) }
                    Button("滑动点…") { beginCreation(.glider) }
                }.fixedSize().disabled(sourceError != nil || dragging != nil || pendingDragScene != nil)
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
                                let checked = try checked(preserved)
                                let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                                let saved = String(decoding: try encoder.encode(preserved), as: UTF8.self)
                                scene = preserved; install(checked); sourceError = nil; pendingDragScene = nil; source = saved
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
                        if settings.yMin <= 0, settings.yMax >= 0 {
                            axes.move(to: project(GeometryPoint(x: settings.xMin, y: 0), size))
                            axes.addLine(to: project(GeometryPoint(x: settings.xMax, y: 0), size))
                        }
                        if settings.xMin <= 0, settings.xMax >= 0 {
                            axes.move(to: project(GeometryPoint(x: 0, y: settings.yMin), size))
                            axes.addLine(to: project(GeometryPoint(x: 0, y: settings.yMax), size))
                        }
                        context.stroke(axes, with: .color(.secondary.opacity(0.25)), lineWidth: 1)
                        for node in scene.nodes {
                            guard let value = renderings[node.id] else { continue }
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
                            scene = try WorkspaceGeometryEvaluator.movingPoint(dragging, to: unproject(drag.location, geometry.size), in: scene, workspace: workspace, blockID: blockID)
                            install(try checked(scene))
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
                                    Text(measurement(typedValues[node.id])).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                    if case .point(let point) = value, selected.contains(node.id), node.parameterExpressions?.isEmpty != false {
                                        HStack {
                                            TextField("x", value: pointBinding(node.id, point, x: true), format: .number)
                                            TextField("y", value: pointBinding(node.id, point, x: false), format: .number)
                                        }.textFieldStyle(.roundedBorder)
                                    }
                                }
                                if let error = renderErrors[node.id] { Text(error).font(.caption).foregroundStyle(.orange) }
                                if selected.contains(node.id) {
                                    NativeGeometryObjectInspector(node: node, geometry: scene, source: source,
                                        values: values, workspace: workspace, blockID: blockID,
                                        submit: submitInspectorChange)
                                        .disabled(dragging != nil || pendingDragScene != nil)
                                    if case .point? = values[node.id], node.parameterExpressions?.isEmpty == false {
                                        Text("位置由参数表达式控制；修改参数或文档变量可移动此点。")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .contextMenu {
                                Button("删除对象", role: .destructive) {
                                    var changed = scene
                                    changed.nodes.removeAll { $0.id == node.id }
                                    do { _ = try checked(changed); _ = try residuals(changed); scene = changed; commit() }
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
                }.frame(minWidth: 220, idealWidth: 280, maxWidth: 360).disabled(sourceError != nil)
            }
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
            if sourceError == nil {
                GeometryClaimsPanel(document: scene, values: values, selection: selected, replace: applyGeometryChange, workspace: workspace, blockID: blockID)
                    .disabled(dragging != nil || pendingDragScene != nil)
            } else {
                Text("画布保留上一有效版本。修正源数据后可重新检验几何命题。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                TextField("几何表达式，如 circle((0,0),r) 或 angle(A,B,C)", text: $expressionSource)
                    .textFieldStyle(.roundedBorder).onSubmit(addExpression)
                Button("添加构造", action: addExpression).disabled(expressionSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sourceError != nil)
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
        .onChange(of: workspace) { _, _ in if dragging == nil { load() } }
        .onChange(of: tool) { _, value in
            selected = []
            message = value == .point ? "点击画布放置点。" : value == .select ? "选择对象或拖动自由点；右侧可编辑坐标。" : "依次选择 \(value.required == 0 ? "多个" : String(value.required)) 个对象以构造\(value.rawValue)。"
        }
        .sheet(item: $geometryCreation) { kind in
            NativeGeometryCreationSheet(kind: kind, geometry: scene, source: source, values: values,
                workspace: workspace, selection: creationSelection, submit: appendCreatedNode)
        }
    }

    private func load() {
        do {
            let loaded = source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? GeometryDocument() : try JSONDecoder().decode(GeometryDocument.self, from: Data(source.utf8))
            install(try checked(loaded))
            constraintResidual = try residuals(loaded).map(abs).max()
            scene = loaded
            sourceError = nil
        } catch { sourceError = error.localizedDescription; showsSource = true }
    }

    private func commit() {
        guard sourceError == nil else { return }
        do {
            install(try checked(scene))
            constraintResidual = try residuals(scene).map(abs).max()
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            source = String(decoding: try encoder.encode(scene), as: UTF8.self)
        } catch { message = error.localizedDescription }
    }

    private func applyGeometryChange(_ replacement: GeometryDocument, expected: GeometryDocument) -> Bool {
        guard sourceError == nil, dragging == nil, pendingDragScene == nil, scene == expected else {
            message = "几何文档已改变；请检查当前对象后重新应用这项编辑。"; return false
        }
        do {
            let snapshot = try checked(replacement)
            let residual = try residuals(replacement).map(abs).max()
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let saved = String(decoding: try encoder.encode(replacement), as: UTF8.self)
            scene = replacement; install(snapshot); constraintResidual = residual; source = saved
            return true
        } catch { message = error.localizedDescription; return false }
    }

    private func beginCreation(_ kind: NativeGeometryCreationKind) {
        creationSelection = selected
        tool = .select
        geometryCreation = kind
    }

    private func submitInspectorChange(_ replacement: GeometryDocument, _ expected: GeometryDocument) throws {
        guard applyGeometryChange(replacement, expected: expected) else { throw GeometryError.invalid(message) }
        message = "已应用几何参数；此次提交可一次撤销。"
    }

    private func appendCreatedNode(_ node: GeometryNode, _ expectedSource: String, _ expected: GeometryDocument) throws {
        try NativeGeometryDraft(text: "", originalSource: expectedSource).check(currentSource: source)
        guard scene == expected else { throw GeometryError.invalid("几何对象已改变，请先检查当前文档。") }
        let replacement = try NativeGeometryEditing.appending(node, to: scene, workspace: workspace, blockID: blockID)
        guard applyGeometryChange(replacement, expected: expected) else { throw GeometryError.invalid(message) }
        selected = [node.id]
        message = "已创建\(node.label.isEmpty ? "几何对象" : node.label)；可在右侧编辑参数表达式。"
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
        case .vector: add(.vector(from: s[0], to: s[1]))
        case .angle: add(.angle(first: s[0], vertex: s[1], second: s[2], directed: false))
        case .directedAngle: add(.angle(first: s[0], vertex: s[1], second: s[2], directed: true))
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
            _ = try checked(replacement)
            scene = replacement; selected = []; commit(); message = "已构造\(tool.rawValue)。"
        } catch { message = error.localizedDescription; selected = [] }
    }

    private func addConstraint(_ make: (String, String) -> GeometryConstraint) {
        guard selected.count == 2 else { return }
        var candidate = scene
        candidate.constraints.append(make(selected[0], selected[1]))
        do {
            let solution = try WorkspaceGeometryEvaluator.solveConstraints(candidate, in: workspace, blockID: blockID)
            guard solution.converged else { message = "约束求解未收敛；未修改几何文档。"; return }
            scene = solution.document; commit(); message = "约束已应用。"
        } catch { message = error.localizedDescription }
    }

    private func solveConstraints() {
        do {
            let result = try WorkspaceGeometryEvaluator.solveConstraints(scene, in: workspace, blockID: blockID)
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
                scene = try WorkspaceGeometryEvaluator.movingPoint(id, to: GeometryPoint(x: x ? number : point.x, y: x ? point.y : number), in: scene, workspace: workspace, blockID: blockID)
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

    private func checked(_ geometry: GeometryDocument) throws -> WorkspaceGeometryEvaluation {
        try WorkspaceGeometryEvaluator.evaluate(geometry, in: workspace, blockID: blockID)
    }
    private func residuals(_ geometry: GeometryDocument) throws -> [Double] {
        if geometry.constraints.isEmpty { return [] }
        return try WorkspaceGeometryEvaluator.residuals(geometry, in: workspace, blockID: blockID)
    }
    private func install(_ snapshot: WorkspaceGeometryEvaluation) {
        values = snapshot.renderValues; typedValues = snapshot.values
        var sampled: [String: SpatialPrimitiveRenderResult] = [:], errors = snapshot.renderErrors
        if validViewport {
            let bounds = PlotBounds2D(xMin: settings.xMin, xMax: settings.xMax, yMin: settings.yMin, yMax: settings.yMax)
            for (id, value) in snapshot.values {
                do { sampled[id] = try PlanarPrimitiveGeometry.render(value, bounds: bounds); errors[id] = nil }
                catch { errors[id] = error.localizedDescription }
            }
        }
        renderings = sampled; renderErrors = errors
    }
    private func addExpression() {
        let expression = expressionSource.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expression.isEmpty else { return }
        do {
            let node = GeometryNode(label: "\(scene.nodes.count + 1)", construction: .expression(expression))
            let replacement = try NativeGeometryEditing.appending(node, to: scene, workspace: workspace, blockID: blockID)
            if applyGeometryChange(replacement, expected: scene) { expressionSource = ""; message = "已通过共享计算引擎添加构造。" }
        } catch { message = error.localizedDescription }
    }
    private func draw(_ value: SpatialPrimitiveRenderResult, label: String, selected: Bool, context: inout GraphicsContext, size: CGSize) {
        let color: Color = selected ? .orange : .accentColor
        let bounds = PlotBounds2D(xMin: settings.xMin, xMax: settings.xMax, yMin: settings.yMin, yMax: settings.yMax)
        func mapped(_ point: Point2D) -> CGPoint { project(GeometryPoint(x: point.x, y: point.y), size) }
        if let region = value.region2D {
            for polygon in region.polygons {
                guard let points = try? PlotRendering.clipPolygon(polygon, bounds: bounds), let first = points.first else { continue }
                var fill = Path(); fill.move(to: mapped(first)); for point in points.dropFirst() { fill.addLine(to: mapped(point)) }; fill.closeSubpath()
                context.fill(fill, with: .color(color.opacity(0.12)), style: FillStyle(eoFill: true))
            }
        }
        if let curve = value.curve2D {
            var path = Path()
            for points in curve.segments {
                if let first = points.first, points.count == 1,
                   (bounds.xMin...bounds.xMax).contains(first.x), (bounds.yMin...bounds.yMax).contains(first.y) {
                    let p = mapped(first)
                    context.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(color))
                }
                for pair in zip(points, points.dropFirst()) {
                    guard let segment = try? PlotRendering.clipSegment(from: pair.0, to: pair.1, bounds: bounds) else { continue }
                    path.move(to: mapped(segment.start)); path.addLine(to: mapped(segment.end))
                }
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: selected ? 2.5 : 1.5, lineCap: .round, lineJoin: .round))
        }
        if let point = value.point2D, (bounds.xMin...bounds.xMax).contains(point.x), (bounds.yMin...bounds.yMax).contains(point.y) {
            let p = mapped(point)
            context.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(color))
            context.draw(Text(label).font(.caption).foregroundStyle(color), at: CGPoint(x: p.x + 10, y: p.y - 10), anchor: .leading)
        }
    }
    private func measurement(_ value: MathValue?) -> String {
        guard let value else { return "" }
        if value.pointValue != nil || value.geometryValue?.isAngle == true { return value.description }
        var parts: [String] = []
        for (property, title) in [("length", "长度"), ("area", "面积")] {
            if let result = try? WorkspaceGeometryEvaluator.property(property, of: value) { parts.append(title + " " + result.description) }
        }
        return parts.isEmpty ? value.description : parts.joined(separator: " · ")
    }
}
#endif
