#if os(macOS)
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AxiomDocument
import AxiomAutomation
import AxiomPlot

struct WorkspaceView: View {
    @Bindable var document: NativeWorkspaceDocument
    @Environment(\.undoManager) private var undoManager
    @SceneStorage("workspacePresentation") private var presentation = "notebook"
    @SceneStorage("workspaceInspectorVisible") private var inspectorVisible = true
    @State private var selectedID: UUID?
    @State private var searchText = ""
    @State private var evaluation: WorkspaceEvaluation?
    @State private var evaluationToken = UUID()
    @State private var toolsVisible = false
    @State private var recognitionVisible = false
    @State private var exportVisible = false
    @State private var message: AxiomMessage?
    @State private var importing = false
    @State private var timerBlockID: UUID?
    @State private var timerToken: UUID?
    @State private var sliderBlockID: UUID?
    @State private var sliderToken: UUID?
    @AppStorage("appearance") private var appearance = "system"

    private var workspace: WorkspaceDocument { document.workspace }
    private var filteredBlocks: [MathBlock] {
        searchText.isEmpty ? workspace.blocks : workspace.search(searchText)
    }
    private var selectedBlock: MathBlock? { workspace.blocks.first { $0.id == selectedID } }
    private var workspaceBinding: Binding<WorkspaceDocument> {
        Binding(get: { document.workspace }, set: { replacement in
            document.change("编辑文档", undoManager: undoManager) { $0 = replacement }
        })
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
                .inspector(isPresented: $inspectorVisible) {
                    WorkspaceInspector(workspace: workspaceBinding, selectedID: selectedID, evaluation: evaluation)
                        .inspectorColumnWidth(min: 280, ideal: 320, max: 440)
                }
        }
        .searchable(text: $searchText, placement: .sidebar, prompt: "搜索表达式、笔记与数据")
        .navigationTitle(workspace.title == "Untitled" ? "未命名" : workspace.title)
        .toolbar { toolbar }
        .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
        .focusedSceneValue(\.workspaceActions, WorkspaceActions(
            insert: insertBlock, evaluate: { evaluationToken = UUID() },
            recognize: { recognitionVisible = true }, toggleInspector: { inspectorVisible.toggle() },
            showTools: { toolsVisible = true }, importFiles: chooseImportFiles, exportFile: { exportVisible = true }))
        .sheet(isPresented: $toolsVisible) {
            MathToolsView(workspace: workspace, initialExpression: selectedBlock?.source ?? "", insertExpression: insertExpression)
        }
        .sheet(isPresented: $recognitionVisible) { RecognitionSheet(workspace: workspace, insert: insertExpression) }
        .sheet(isPresented: $exportVisible) { ExportWorkspaceSheet(workspace: workspace, selectedBlock: selectedBlock) }
        .alert(item: $message) { item in Alert(title: Text(item.title), message: Text(item.detail), dismissButton: .default(Text("好"))) }
        .alert("文档已被外部修改", isPresented: Binding(get: { document.externalChange != nil }, set: { _ in })) {
            Button("加载外部版本") {
                if let replacement = document.externalChange {
                    document.replace(with: replacement, name: "加载外部修改", undoManager: undoManager)
                    document.externalChange = nil
                }
            }
            Button("保留当前编辑") {
                document.externalChange = nil
                document.change("保留当前编辑", undoManager: undoManager) { $0.revision = UUID() }
            }
        } message: {
            Text("磁盘内容与当前未保存的编辑不同。选择要保留的版本；加载外部版本后仍可使用撤销恢复当前编辑。")
        }
        .dropDestination(for: URL.self) { urls, _ in importURLs(urls); return !urls.isEmpty }
        .task(id: document.workspace.revision) { await evaluate() }
        .task(id: evaluationToken) { await evaluate() }
        .task(id: timerToken) { await runActionTimer() }
        .task(id: sliderToken) { await runSliderAnimation() }
        .onChange(of: document.transientChangeID) { _, token in
            if let timerToken, timerToken != token { stopActionTimer() }
            if let sliderToken, sliderToken != token { stopSliderAnimation() }
        }
        .onDisappear { stopActionTimer(); stopSliderAnimation() }
        .onChange(of: workspace.blocks.map(\.id)) { _, ids in
            if let selectedID, !ids.contains(selectedID) { self.selectedID = ids.first }
        }
    }

    private var sidebar: some View {
        List(selection: $selectedID) {
            Section("工作区") {
                ForEach(filteredBlocks) { block in
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: block.kind.symbol)
                            .foregroundStyle(block.enabled ? Color(axiomHex: block.style.color) : .secondary)
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(block.title.isEmpty ? block.kind.displayName : block.title)
                                .lineLimit(1)
                            if !block.source.isEmpty, block.kind != .geometry {
                                Text(block.source.replacingOccurrences(of: "\n", with: " "))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            } else if let table = block.table {
                                Text("\(table.rows.count) 行数据").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .tag(block.id)
                    .draggable(block.id.uuidString)
                    .contextMenu {
                        Button("复制", systemImage: "plus.square.on.square") { duplicate(block.id) }
                        Button("删除", systemImage: "trash", role: .destructive) { remove(block.id) }
                    }
                }
                .onMove { indices, destination in
                    guard searchText.isEmpty else { return }
                    document.change("移动内容块", undoManager: undoManager) { $0.blocks.move(fromOffsets: indices, toOffset: destination) }
                }
                .onDelete { indices in
                    let identifiers = Set(indices.map { filteredBlocks[$0].id })
                    document.change("删除内容块", undoManager: undoManager) { $0.blocks.removeAll { identifiers.contains($0.id) } }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 200, ideal: 260, max: 350)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Text("\(workspace.blocks.count) 个内容块").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if importing { ProgressView().controlSize(.small) }
                Menu {
                    ForEach(BlockKind.allCases, id: \.rawValue) { kind in
                        Button(kind.displayName, systemImage: kind.symbol) { insertBlock(kind) }
                    }
                } label: { Image(systemName: "plus") }.menuStyle(.borderlessButton).fixedSize()
            }
            .padding(12)
        }
    }

    @ViewBuilder private var detail: some View {
        if workspace.blocks.isEmpty {
            ContentUnavailableView {
                Label("从一个想法开始", systemImage: "function")
            } description: {
                Text("写下表达式、绘制图像、构造几何，或将课堂资料拖入工作区。")
            } actions: {
                HStack {
                    Button("新建表达式", systemImage: "plus") { insertBlock(.expression) }.buttonStyle(.borderedProminent)
                    Button("导入内容…", action: chooseImportFiles)
                }
            }
        } else {
            switch presentation {
            case "2d":
                VStack(spacing: 0) {
                    if let block = selectedBlock, [.expression, .plot2D, .slider, .action].contains(block.kind) {
                        compactEditor(block)
                        Divider()
                    }
                    Plot2DView(workspace: workspace, setBounds: setBounds)
                }
            case "3d":
                VStack(spacing: 0) {
                    if let block = selectedBlock, [.expression, .plot3D, .slider].contains(block.kind) {
                        compactEditor(block)
                        Divider()
                    }
                    Plot3DView(workspace: workspace)
                }
            default:
                notebook
            }
        }
    }

    private var notebook: some View {
        GeometryReader { geometry in
            let columns = workspace.settings.notebookColumns ?? 1
            let available = max(340, geometry.size.width - 44)
            let width = columns == 1 ? min(1100, available) : max(340, (available - CGFloat(columns - 1) * 16) / CGFloat(columns))
            ScrollViewReader { reader in
                ScrollView([.horizontal, .vertical]) {
                    VStack(alignment: .leading, spacing: 16) {
                        if let diagnostics = evaluation?.diagnostics, !diagnostics.isEmpty {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(diagnostics, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.callout) }
                            }.foregroundStyle(.orange)
                        }
                        HStack(alignment: .top, spacing: 16) {
                            ForEach(0..<columns, id: \.self) { column in
                                notebookColumn(column, width: width, showHeader: columns > 1)
                            }
                        }
                    }
                    .padding(22)
                    .frame(minWidth: geometry.size.width, alignment: .top)
                }
                .onChange(of: selectedID) { _, id in
                    if let id { withAnimation(.easeInOut(duration: 0.2)) { reader.scrollTo(id, anchor: .top) } }
                }
            }
        }
    }

    private func notebookColumn(_ column: Int, width: CGFloat, showHeader: Bool) -> some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            if showHeader {
                HStack {
                    Text("第 \(column + 1) 栏").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        ForEach(BlockKind.allCases, id: \.rawValue) { kind in
                            Button(kind.displayName, systemImage: kind.symbol) { insertBlock(kind, inColumn: column) }
                        }
                    } label: { Image(systemName: "plus") }.fixedSize().menuStyle(.borderlessButton)
                    .accessibilityLabel("在第 \(column + 1) 栏插入内容")
                }
            }
            ForEach(filteredBlocks.filter { ($0.column ?? 0) == column }) { block in
                card(block)
                    .id(block.id)
                    .onTapGesture { selectedID = block.id }
                    .overlay(alignment: .leading) {
                        if selectedID == block.id {
                            RoundedRectangle(cornerRadius: 2).fill(.tint).frame(width: 3).padding(.vertical, 12)
                        }
                    }
            }
        }
        .frame(width: width)
        .frame(minHeight: 160, alignment: .top)
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { identifiers, _ in
            let ids = Set(identifiers.compactMap(UUID.init(uuidString:)))
            guard workspace.blocks.contains(where: { ids.contains($0.id) }) else { return false }
            document.change("移动到第 \(column + 1) 栏", undoManager: undoManager) { workspace in
                for index in workspace.blocks.indices where ids.contains(workspace.blocks[index].id) {
                    workspace.blocks[index].column = column
                }
            }
            return true
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Picker("工作区视图", selection: $presentation) {
                Label("笔记", systemImage: "doc.richtext").tag("notebook")
                Label("二维", systemImage: "chart.xyaxis.line").tag("2d")
                Label("三维", systemImage: "cube.transparent").tag("3d")
            }
            .pickerStyle(.segmented)
            .frame(width: 240)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                ForEach(1...4, id: \.self) { columns in
                    Button {
                        document.change("更改笔记分栏", undoManager: undoManager) { workspace in
                            workspace.settings.notebookColumns = columns
                            for index in workspace.blocks.indices {
                                workspace.blocks[index].column = min(columns - 1, workspace.blocks[index].column ?? 0)
                            }
                        }
                        presentation = "notebook"
                    } label: {
                        if (workspace.settings.notebookColumns ?? 1) == columns { Label("\(columns) 栏", systemImage: "checkmark") }
                        else { Text("\(columns) 栏") }
                    }
                }
            } label: { Label("笔记分栏", systemImage: "rectangle.split.3x1") }
            Menu {
                ForEach(BlockKind.allCases, id: \.rawValue) { kind in
                    Button(kind.displayName, systemImage: kind.symbol) { insertBlock(kind) }
                }
            } label: { Label("插入", systemImage: "plus") }
            Button("数学工具", systemImage: "function") { toolsVisible = true }
            Button("识别公式", systemImage: "text.viewfinder") { recognitionVisible = true }
            Button("导出", systemImage: "square.and.arrow.up") { exportVisible = true }
            Button("检查器", systemImage: "sidebar.right") { inspectorVisible.toggle() }
        }
    }

    private func card(_ block: MathBlock) -> some View {
        WorkspaceBlockCard(block: blockBinding(block.id), workspace: workspace, result: evaluation?.results[block.id],
                           showGraph: { presentation = $0; selectedID = block.id }, runAction: performAction,
                           timerRunning: timerBlockID == block.id && timerToken == document.transientChangeID,
                           toggleTimer: { toggleActionTimer(block.id) },
                           sliderRunning: sliderBlockID == block.id && sliderToken == document.transientChangeID,
                           toggleSliderAnimation: { toggleSliderAnimation(block.id) },
                           chooseImage: { chooseImage(for: block.id) }, showTools: { selectedID = block.id; toolsVisible = true },
                           duplicate: { duplicate(block.id) }, remove: { remove(block.id) })
    }

    private func compactEditor(_ block: MathBlock) -> some View {
        ScrollView { card(block).padding(12) }.frame(maxHeight: block.kind == .slider ? 210 : 240)
    }

    private func blockBinding(_ id: UUID) -> Binding<MathBlock> {
        Binding(get: { document.workspace.blocks.first { $0.id == id } ?? MathBlock(id: id) }, set: { replacement in
            var changed = document.workspace
            guard let index = changed.blocks.firstIndex(where: { $0.id == id }) else { return }
            let previous = changed.blocks[index]
            changed.blocks[index] = replacement
            do {
                if replacement.enabled, let slider = replacement.slider,
                   previous.slider?.value != slider.value || previous.slider?.variable != slider.variable || !previous.enabled {
                    changed = try WorkspaceEvaluator.replacingVariable(slider.variable, value: slider.value, in: changed)
                }
                document.change("编辑\(replacement.kind.displayName)", undoManager: undoManager) { $0 = changed }
            } catch { message = AxiomMessage(title: "滑块未更新", detail: error.localizedDescription) }
        })
    }

    private func insertBlock(_ kind: BlockKind) {
        insertBlock(kind, inColumn: selectedBlock?.column ?? 0)
    }

    private func insertBlock(_ kind: BlockKind, inColumn column: Int) {
        let block = MathBlock(kind: kind, table: kind == .table ? TableData() : nil,
                              slider: kind == .slider ? SliderConfiguration() : nil, column: column)
        var changed = workspace
        changed.blocks.append(block)
        do {
            if let slider = block.slider { changed = try WorkspaceEvaluator.replacingVariable(slider.variable, value: slider.value, in: changed) }
            document.change("插入\(kind.displayName)", undoManager: undoManager) { $0 = changed }
        } catch { message = AxiomMessage(title: "内容块未插入", detail: error.localizedDescription); return }
        selectedID = block.id
        if kind == .plot2D { presentation = "2d" }
        else if kind == .plot3D { presentation = "3d" }
        else { presentation = "notebook" }
        if kind == .image { chooseImage(for: block.id) }
    }

    private func insertExpression(_ source: String) {
        let block = MathBlock(kind: .expression, source: source, column: selectedBlock?.column ?? 0)
        document.change("插入表达式", undoManager: undoManager) { $0.blocks.append(block) }
        selectedID = block.id; presentation = "notebook"
    }

    private func duplicate(_ id: UUID) {
        guard var block = workspace.blocks.first(where: { $0.id == id }) else { return }
        block.id = UUID()
        if !block.title.isEmpty { block.title += " 副本" }
        document.change("复制内容块", undoManager: undoManager) { workspace in
            let position = workspace.blocks.firstIndex { $0.id == id } ?? workspace.blocks.count - 1
            workspace.blocks.insert(block, at: position + 1)
        }
        selectedID = block.id
    }

    private func remove(_ id: UUID) {
        document.change("删除内容块", undoManager: undoManager) { $0.blocks.removeAll { $0.id == id } }
    }

    private func setBounds(_ bounds: PlotBounds2D, _ name: String) {
        guard (try? bounds.validate()) != nil else { return }
        document.change(name, undoManager: undoManager) { workspace in
            workspace.settings.xMin = bounds.xMin; workspace.settings.xMax = bounds.xMax
            workspace.settings.yMin = bounds.yMin; workspace.settings.yMax = bounds.yMax
        }
    }

    private func performAction(_ source: String) {
        do {
            let changed = try WorkspaceEvaluator.performAction(source, in: workspace)
            document.change("执行动作", undoManager: undoManager) { $0 = changed }
        } catch { message = AxiomMessage(title: "动作未执行", detail: error.localizedDescription) }
    }

    private func toggleActionTimer(_ id: UUID) {
        if timerBlockID == id { stopActionTimer(); return }
        stopActionTimer()
        stopSliderAnimation()
        guard let block = workspace.blocks.first(where: { $0.id == id }), block.kind == .action,
              block.enabled, !block.source.isEmpty, let interval = block.timerInterval,
              interval.isFinite, (0.02...86_400).contains(interval) else { return }
        timerBlockID = id
        timerToken = document.beginTransientChange("运行动作定时器", undoManager: undoManager)
    }

    private func stopActionTimer() {
        if let timerToken { document.endTransientChange(timerToken) }
        timerToken = nil
        timerBlockID = nil
    }

    private func runActionTimer() async {
        guard let token = timerToken, let blockID = timerBlockID else { return }
        while !Task.isCancelled && document.transientChangeID == token {
            let original = document.workspace
            guard let block = original.blocks.first(where: { $0.id == blockID }), block.enabled,
                  let interval = block.timerInterval, interval.isFinite, (0.02...86_400).contains(interval) else { break }
            let worker = Task.detached(priority: .userInitiated) {
                Result { try WorkspaceEvaluator.performAction(block.source, in: original) }
            }
            let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, document.transientChangeID == token,
                  document.workspace.revision == original.revision else { break }
            switch result {
            case .success(let changed):
                guard document.updateTransientChange(token, with: changed) else { return }
            case .failure(let error):
                stopActionTimer()
                message = AxiomMessage(title: "定时器已停止", detail: error.localizedDescription)
                return
            }
            do { try await Task.sleep(for: .seconds(interval)) } catch { break }
        }
        if timerToken == token { stopActionTimer() }
    }

    private func toggleSliderAnimation(_ id: UUID) {
        if sliderBlockID == id { stopSliderAnimation(); return }
        stopSliderAnimation()
        stopActionTimer()
        guard let block = workspace.blocks.first(where: { $0.id == id }), block.enabled,
              let slider = block.slider, validAnimation(slider) else { return }
        sliderBlockID = id
        sliderToken = document.beginTransientChange("运行滑块动画", undoManager: undoManager)
    }

    private func stopSliderAnimation() {
        if let sliderToken { document.endTransientChange(sliderToken) }
        sliderToken = nil
        sliderBlockID = nil
    }

    private func validAnimation(_ slider: SliderConfiguration) -> Bool {
        [slider.minimum, slider.maximum, slider.value, slider.step, slider.period].allSatisfy(\.isFinite)
        && slider.minimum < slider.maximum && (slider.maximum - slider.minimum).isFinite
        && slider.step > 0 && slider.period > 0 && (slider.minimum...slider.maximum).contains(slider.value)
    }

    private func runSliderAnimation() async {
        guard let token = sliderToken, let id = sliderBlockID,
              let initial = workspace.blocks.first(where: { $0.id == id })?.slider, validAnimation(initial) else { return }
        let clock = ContinuousClock()
        let start = clock.now
        while !Task.isCancelled && document.transientChangeID == token {
            guard let block = workspace.blocks.first(where: { $0.id == id }), block.enabled,
                  let slider = block.slider, validAnimation(slider) else { break }
            let elapsed = start.duration(to: clock.now).components
            let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
            let span = slider.maximum - slider.minimum
            let phase = ((initial.value - slider.minimum) / span + seconds / slider.period).truncatingRemainder(dividingBy: 1)
            let value = slider.minimum + phase * span
            let steps = ((value - slider.minimum) / slider.step).rounded()
            let snapped = steps.isFinite ? min(slider.maximum, max(slider.minimum, slider.minimum + steps * slider.step)) : value
            do {
                let changed = try WorkspaceEvaluator.replacingVariable(slider.variable, value: snapped, in: workspace)
                guard document.updateTransientChange(token, with: changed) else { return }
            } catch {
                stopSliderAnimation()
                message = AxiomMessage(title: "动画已停止", detail: error.localizedDescription)
                return
            }
            do { try await Task.sleep(for: .milliseconds(40)) } catch { break }
        }
        if sliderToken == token { stopSliderAnimation() }
    }

    private func evaluate() async {
        let snapshot = document.workspace
        let worker = Task.detached(priority: .userInitiated) { WorkspaceEvaluator.evaluate(snapshot) }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        if !Task.isCancelled, document.workspace.revision == snapshot.revision { evaluation = result }
    }

    private func chooseImportFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "导入 Axiom、Markdown、LaTeX、MathML、CSV、TSV 或图片。"
        panel.begin { response in if response == .OK { importURLs(panel.urls) } }
    }

    private func importURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        importing = true
        Task {
            var blocks: [MathBlock] = [], failures: [String] = []
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let result = await Task.detached(priority: .userInitiated) {
                    Result {
                        let value = try AutomationService().execute(AutomationRequest(operation: "import", arguments: ["path": .string(url.path)]))
                        return try value.decode(WorkspaceDocument.self)
                    }
                }.value
                switch result {
                case .success(let imported):
                    blocks.append(contentsOf: imported.blocks.map { block in
                        var copy = block; copy.id = UUID()
                        copy.column = min(copy.column ?? 0, (workspace.settings.notebookColumns ?? 1) - 1)
                        return copy
                    })
                case .failure(let error): failures.append("\(url.lastPathComponent)：\(error.localizedDescription)")
                }
            }
            if !blocks.isEmpty {
                document.change("导入内容", undoManager: undoManager) { $0.blocks.append(contentsOf: blocks) }
                selectedID = blocks.first?.id; presentation = "notebook"
            }
            if !failures.isEmpty { message = AxiomMessage(title: "部分文件未能导入", detail: failures.joined(separator: "\n")) }
            importing = false
        }
    }

    private func chooseImage(for id: UUID) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                guard NSImage(data: data) != nil else { throw CocoaError(.fileReadCorruptFile) }
                let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                document.change("插入图片", undoManager: undoManager) { workspace in
                    if let index = workspace.blocks.firstIndex(where: { $0.id == id }) {
                        workspace.blocks[index].asset = DocumentAsset(name: url.lastPathComponent, mimeType: mime, data: data)
                    }
                }
            } catch { message = AxiomMessage(title: "无法打开图片", detail: error.localizedDescription) }
        }
    }
}
#endif
