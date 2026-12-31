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
    @Environment(\.openDocument) private var openDocument
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SceneStorage("workspacePresentation") private var presentation = "automatic"
    @SceneStorage("workspaceInspectorVisible") private var inspectorVisible = true
    @State private var selectedID: UUID?
    @State private var searchText = ""
    @State private var calculation: WorkspaceCalculation?
    @State private var evaluationToken = UUID()
    @State private var toneSession = NativeToneSession()
    @State private var exampleRequest: GraphExampleRequest?
    @State private var toolsVisible = false
    @State private var recognitionVisible = false
    @State private var exportVisible = false
    @State private var message: AxiomMessage?
    @State private var importing = false
    @State private var importTask: Task<Void, Never>?
    @State private var importQueue = NativeImportQueue()
    @State private var importCancellationRequested = false
    @State private var openingImportedDocument = false
    @State private var timerBlockID: UUID?
    @State private var timerToken: UUID?
    @State private var sliderBlockID: UUID?
    @State private var sliderToken: UUID?
    @State private var sliderContinuation: SliderAnimationState?
    @State private var sliderContinuationRevision: UUID?
    @AppStorage("appearance") private var appearance = "system"

    private var workspace: WorkspaceDocument { document.workspace }
    private var calculationInput: WorkspaceCalculationInput {
        .init(document: workspace, refresh: evaluationToken)
    }
    private var evaluation: WorkspaceEvaluation? { calculation?.current(for: calculationInput) }
    private var activePresentation: String {
        guard presentation == "automatic" else { return presentation }
        return NativePlotWorkflow.opensInPlotView(workspace) ? "2d" : "notebook"
    }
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
                        .accessibilityIdentifier("workspace.inspector")
                        // Keep the bottom of the scrollable form clear of the
                        // window corner, including in restored document windows.
                        .padding(.bottom, 12)
                        .inspectorColumnWidth(min: 280, ideal: 280, max: 440)
                }
        }
        .background {
            WorkspaceWindowSizingObserver()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .searchable(text: $searchText, placement: .sidebar, prompt: "搜索表达式、笔记与数据")
        .navigationTitle(workspace.title == "Untitled" ? "未命名" : workspace.title)
        .toolbar { toolbar }
        .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
        .focusedSceneValue(\.workspaceActions, WorkspaceActions(
            insert: insertBlock, evaluate: { evaluationToken = UUID() },
            recognize: { recognitionVisible = true }, toggleInspector: { inspectorVisible.toggle() },
            showTools: { toolsVisible = true }, importFiles: chooseImportFiles, exportFile: { exportVisible = true },
            revealFile: document.configuration.fileURL.map { url in
                { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }))
        .sheet(isPresented: $toolsVisible) {
            MathToolsView(workspace: workspace, initialExpression: selectedBlock?.source ?? "",
                          insertExpression: insertExpression, insertBlocks: insertODEResult)
        }
        .sheet(isPresented: $recognitionVisible) { RecognitionSheet(workspace: workspace, insert: insertFormula) }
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
        .dropDestination(for: URL.self) { urls, _ in importURLs(urls) }
        .task(id: exampleRequest) { await openGraphExample() }
        .task(id: calculationInput) { await evaluate() }
        .task(id: timerToken) { await runActionTimer() }
        .task(id: sliderToken) { await runSliderAnimation() }
        .onChange(of: document.transientChangeID) { _, token in
            if let timerToken, timerToken != token { stopActionTimer() }
            if let sliderToken, sliderToken != token { stopSliderAnimation() }
        }
        .onChange(of: workspace.id) { _, _ in toneSession.close() }
        .onChange(of: document.configuration.fileURL) { _, _ in toneSession.mute() }
        .onChange(of: document.externalChange != nil) { _, changed in if changed { toneSession.mute() } }
        .onDisappear {
            toneSession.close()
            stopActionTimer(); stopSliderAnimation()
            if !openingImportedDocument { cancelImports() }
        }
        .onChange(of: workspace.blocks.map(\.id), initial: true) { _, _ in
            selectedID = NativePlotWorkflow.restoredSelection(selectedID, in: workspace)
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
                                .accessibilityIdentifier("workspace.block.row.\(block.id.uuidString)")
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
        .navigationSplitViewColumnWidth(min: 184, ideal: 212, max: 350)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                if importing {
                    HStack {
                        ProgressView().controlSize(.small).accessibilityLabel("文件导入")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(importCancellationRequested ? "正在取消当前导入" : "正在导入")
                            if importQueue.waitingFileCount > 0 {
                                Text("另有 \(importQueue.waitingFileCount) 个文件排队").foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption)
                        Spacer()
                        Button("取消导入", action: cancelImports).controlSize(.small)
                            .help("取消当前导入并清空等待队列；已完成的导入会保留。")
                    }
                }
                HStack {
                    Text("\(workspace.blocks.count) 个内容块").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        ForEach(BlockKind.allCases, id: \.rawValue) { kind in
                            Button(kind.displayName, systemImage: kind.symbol) { insertBlock(kind) }
                        }
                    } label: { Image(systemName: "plus") }.menuStyle(.borderlessButton).fixedSize()
                }
            }
            .padding(12)
        }
    }

    private var availableExample: GraphExampleRequest? {
        guard !importing, document.externalChange == nil else { return nil }
        return GraphExampleRequest(workspace: workspace, fileURL: document.configuration.fileURL)
    }

    private var startActions: some View {
        Group {
            Button("新建表达式", systemImage: "plus") { insertBlock(.expression) }
                .buttonStyle(.borderedProminent)
            Button("绘制图像", systemImage: "chart.xyaxis.line") { insertBlock(.plot2D) }
            Button("导入内容…", action: chooseImportFiles)
        }
    }

    private func openGraphExample() async {
        guard let request = exampleRequest else { return }
        defer { if request == exampleRequest { exampleRequest = nil } }
        do {
            guard let resources = Bundle.main.resourceURL else { throw CocoaError(.fileNoSuchFile) }
            let worker = Task.detached(priority: .userInitiated) { try request.load(from: resources) }
            let graph = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: { worker.cancel() }
            try Task.checkCancellation()
            guard request == availableExample, request == exampleRequest else { return }
            document.replace(with: graph, name: "打开图像示例", undoManager: undoManager)
            searchText = ""
            selectedID = NativePlotWorkflow.restoredSelection(nil, in: graph)
            presentation = "2d"
            inspectorVisible = true
        } catch is CancellationError {
            return
        } catch {
            message = AxiomMessage(title: "无法打开图像示例", detail: error.localizedDescription)
        }
    }

    @ViewBuilder private var detail: some View {
        if workspace.blocks.isEmpty {
            ContentUnavailableView {
                Label("从一个想法开始", systemImage: "function")
            } description: {
                Text("输入公式、绘制图像，或把表格和图片拖到这里。")
            } actions: {
                VStack(spacing: 14) {
                    ViewThatFits(in: .horizontal) {
                        HStack { startActions }.fixedSize()
                        VStack { startActions }
                    }
                    if let request = availableExample {
                        Button("试试抛物线与直线", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                            exampleRequest = request
                        }
                        .buttonStyle(.link)
                        .accessibilityIdentifier("workspace.start.example")
                        .accessibilityHint("在当前空白文档中打开两条可编辑曲线，在检查器查看交点。")
                        .help("打开可编辑示例，修改直线，观察两个交点如何移动。")
                        .disabled(exampleRequest != nil)
                    }
                    Button("使用手册", systemImage: "book") { openWindow(id: "offline-guide") }
                        .buttonStyle(.link)
                        .accessibilityIdentifier("workspace.start.guide")
                }
            }
        } else {
            switch activePresentation {
            case "2d":
                graphPane(editable: [.expression, .plot2D, .slider, .action]) {
                    Plot2DView(workspace: workspace, setBounds: setBounds,
                        beginInteraction: { name in
                            stopActionTimer(); stopSliderAnimation()
                            return document.beginTransientChange(name, undoManager: undoManager)
                        }, updateInteraction: { token, replacement, revision in
                            guard workspace.revision == revision else { return false }
                            return document.updateTransientChange(token, with: replacement)
                        }, endInteraction: { document.endTransientChange($0) },
                        commitInteraction: { replacement, name, revision in
                            guard workspace.revision == revision else { return false }
                            document.change(name, undoManager: undoManager) { $0 = replacement }
                            return true
                        })
                }
            case "3d":
                graphPane(editable: [.expression, .plot3D, .slider]) {
                    Plot3DView(workspace: workspace,
                        beginInteraction: { name in
                            stopActionTimer(); stopSliderAnimation()
                            return document.beginTransientChange(name, undoManager: undoManager)
                        }, updateInteraction: { token, replacement, revision in
                            guard workspace.revision == revision,
                                  document.updateTransientChange(token, with: replacement) else { return nil }
                            return document.workspace
                        }, endInteraction: { document.endTransientChange($0) },
                        commitInteraction: { replacement, name, revision in
                            guard workspace.revision == revision else { return false }
                            stopActionTimer(); stopSliderAnimation()
                            document.change(name, undoManager: undoManager) { $0 = replacement }
                            return true
                        })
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
                    guard let id else { return }
                    if reduceMotion {
                        var transaction = Transaction(animation: nil)
                        transaction.disablesAnimations = true
                        withTransaction(transaction) { reader.scrollTo(id, anchor: .top) }
                    } else {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            reader.scrollTo(id, anchor: .top)
                        }
                    }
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
            Picker("工作区视图", selection: Binding(get: { activePresentation }, set: { presentation = $0 })) {
                Label("笔记", systemImage: "doc.richtext").tag("notebook")
                Label("二维", systemImage: "chart.xyaxis.line").tag("2d")
                Label("三维", systemImage: "cube.transparent").tag("3d")
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .accessibilityLabel("工作区视图")
            .accessibilityIdentifier("workspace.presentation")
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
            .accessibilityIdentifier("workspace.insert")
            if toneSession.selection.hasTones || toneSession.lastError != nil {
                Menu {
                    Button(toneSession.selection.isMuted ? "播放音频" : "全部静音",
                           systemImage: toneSession.selection.isMuted ? "speaker.wave.2" : "speaker.slash") {
                        toneSession.toggleGlobal()
                    }
                    .keyboardShortcut("m", modifiers: [.option])
                    .disabled(!toneSession.selection.hasTones)
                    Button("切换当前项静音") {
                        if let selectedID { toneSession.toggleItem(selectedID) }
                    }
                    .keyboardShortcut("h", modifiers: [.option, .shift])
                    .disabled(selectedID.map { toneSession.selection.count(for: $0) == 0 } ?? true)
                    if let error = toneSession.lastError { Text(error) }
                    Text("打开文档时静音；仅此窗口的显式播放操作启用声音。")
                } label: {
                    Label(toneSession.selection.isMuted ? "音频已静音" : "音频已启用",
                          systemImage: toneSession.selection.isMuted ? "speaker.slash" : "speaker.wave.2")
                }
                .accessibilityIdentifier("workspace.tone.menu")
            }
            Button("数学工具", systemImage: "function") { toolsVisible = true }
            Button("识别公式", systemImage: "text.viewfinder") { recognitionVisible = true }
            Button("导出", systemImage: "square.and.arrow.up") { exportVisible = true }
            Button("检查器", systemImage: "sidebar.right") { inspectorVisible.toggle() }
        }
    }

    private func card(_ block: MathBlock, compact: Bool = false) -> some View {
        WorkspaceBlockCard(block: blockBinding(block.id), workspace: workspace, result: evaluation?.results[block.id],
                           showGraph: { presentation = $0; selectedID = block.id },
                           convertToPlot: { convertToPlot(block.id) }, runAction: performAction,
                           timerRunning: timerBlockID == block.id && timerToken == document.transientChangeID,
                           toggleTimer: { toggleActionTimer(block.id) },
                           sliderRunning: sliderBlockID == block.id && sliderToken == document.transientChangeID,
                           toggleSliderAnimation: { toggleSliderAnimation(block.id) },
                           chooseImage: { chooseImage(for: block.id) }, showTools: { selectedID = block.id; toolsVisible = true },
                           duplicate: { duplicate(block.id) }, remove: { remove(block.id) },
                           toneCount: toneSession.selection.count(for: block.id),
                           toneMuted: toneSession.selection.isItemMuted(block.id),
                           toneGloballyMuted: toneSession.selection.isMuted,
                           toggleTone: { toneSession.toggleItem(block.id) }, compactLayout: compact)
    }

    private func graphPane<Graph: View>(editable: [BlockKind], @ViewBuilder plot: () -> Graph) -> some View {
        let graph = plot()
        return GeometryReader { column in
            VStack(spacing: 0) {
                if let block = selectedBlock, editable.contains(block.kind) {
                    let height = WorkspaceWindowSizing.formulaEditorHeight(in: column.size.height)
                    // The selected block keeps its own composition and undo state.
                    ScrollView {
                        card(block, compact: block.kind != .slider)
                            .padding(.horizontal, 12)
                            .padding(.vertical, block.kind == .slider ? 6 : 4)
                            .id(block.id)
                    }
                    .frame(maxHeight: block.kind == .slider ? 340 : height)
                    Divider()
                }
                graph
            }
        }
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
        if kind == .expression || kind == .plot2D {
            insertFormula("", kind == .plot2D ? .plot2D : .expression, column: column)
            return
        }
        let block = MathBlock(kind: kind, table: kind == .table ? TableData() : nil,
                              slider: kind == .slider ? SliderConfiguration() : nil, column: column)
        var changed = workspace
        changed.blocks.append(block)
        do {
            if let slider = block.slider { changed = try WorkspaceEvaluator.replacingVariable(slider.variable, value: slider.value, in: changed) }
            document.change("插入\(kind.displayName)", undoManager: undoManager) { $0 = changed }
        } catch { message = AxiomMessage(title: "内容块未插入", detail: error.localizedDescription); return }
        selectedID = block.id
        presentation = kind == .plot3D ? "3d" : "notebook"
        if kind == .image { chooseImage(for: block.id) }
    }

    private func insertExpression(_ source: String) {
        insertFormula(source, .expression)
    }

    private func insertFormula(_ source: String, _ destination: NativeFormulaDestination) {
        insertFormula(source, destination, column: selectedBlock?.column ?? 0)
    }

    private func insertFormula(_ source: String, _ destination: NativeFormulaDestination, column: Int) {
        let block = destination.block(source: source, column: column, in: workspace)
        document.change("插入\(block.kind.displayName)", undoManager: undoManager) { $0.blocks.append(block) }
        selectedID = block.id
        presentation = destination == .plot2D ? "2d" : "notebook"
        if destination == .plot2D { inspectorVisible = true }
    }

    private func convertToPlot(_ id: UUID) {
        guard let index = workspace.blocks.firstIndex(where: { $0.id == id }),
              let graph = NativePlotWorkflow.converted(workspace.blocks[index]) else { return }
        document.change("转为二维图形", undoManager: undoManager) { $0.blocks[index] = graph }
        selectedID = id
        presentation = "2d"
        inspectorVisible = true
    }

    private func insertODEResult(_ insertion: NativeODEInsertion) throws {
        let replacement = try insertion.applying(to: workspace)
        document.change("插入微分方程解", undoManager: undoManager) { $0 = replacement }
        selectedID = insertion.blocks.first?.id
        presentation = "notebook"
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
        do { try WorkspaceEvaluator.validateAction(block.source, in: workspace) }
        catch { message = AxiomMessage(title: "定时器未启动", detail: error.localizedDescription); return }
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
        var clock = WorkspaceActionClock()
        while !Task.isCancelled && document.transientChangeID == token {
            guard let configuration = document.workspace.blocks.first(where: { $0.id == blockID }), configuration.enabled,
                  let scheduledInterval = configuration.timerInterval, scheduledInterval.isFinite, (0.02...86_400).contains(scheduledInterval) else { break }
            do { try await ContinuousClock().sleep(for: .seconds(scheduledInterval)) } catch { break }
            guard !Task.isCancelled, document.transientChangeID == token else { break }
            let original = document.workspace
            guard let block = original.blocks.first(where: { $0.id == blockID }), block.enabled,
                  let interval = block.timerInterval, interval.isFinite, (0.02...86_400).contains(interval) else { break }
            let tick: WorkspaceActionTick
            do { tick = try clock.tick() }
            catch {
                stopActionTimer()
                message = AxiomMessage(title: "定时器已停止", detail: error.localizedDescription)
                return
            }
            let worker = Task.detached(priority: .userInitiated) {
                Result { try WorkspaceEvaluator.performAction(block.source, in: original, context: tick.context) }
            }
            let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, document.transientChangeID == token,
                  document.workspace.revision == original.revision else { break }
            switch result {
            case .success(let changed):
                do { try clock.commit(tick) }
                catch {
                    stopActionTimer()
                    message = AxiomMessage(title: "定时器已停止", detail: error.localizedDescription)
                    return
                }
                guard document.updateTransientChange(token, with: changed) else { return }
            case .failure(let error):
                stopActionTimer()
                message = AxiomMessage(title: "定时器已停止", detail: error.localizedDescription)
                return
            }
        }
        if timerToken == token { stopActionTimer() }
    }

    private func toggleSliderAnimation(_ id: UUID) {
        if sliderBlockID == id { stopSliderAnimation(); return }
        stopSliderAnimation()
        stopActionTimer()
        guard let block = workspace.blocks.first(where: { $0.id == id }), block.enabled,
              block.kind == .slider, block.slider != nil else { return }
        if sliderContinuationRevision != workspace.revision || sliderContinuation?.blockID != id {
            sliderContinuation = nil
        }
        sliderBlockID = id
        sliderToken = document.beginTransientChange("运行滑块动画", undoManager: undoManager)
    }

    private func stopSliderAnimation() {
        if let sliderToken { document.endTransientChange(sliderToken) }
        sliderToken = nil
        sliderBlockID = nil
    }

    private func runSliderAnimation() async {
        guard let token = sliderToken, let id = sliderBlockID else { return }
        var clock = WorkspaceActionClock()
        while !Task.isCancelled && document.transientChangeID == token {
            do { try await Task.sleep(for: .milliseconds(40)) } catch { break }
            guard !Task.isCancelled, document.transientChangeID == token else { break }
            let snapshot = document.workspace, continuation = sliderContinuation
            let tick: WorkspaceActionTick
            do {
                tick = try clock.tick()
            } catch {
                stopSliderAnimation()
                message = AxiomMessage(title: "动画已停止", detail: error.localizedDescription)
                return
            }
            guard let milliseconds = tick.context.elapsedMilliseconds else { break }
            let worker = Task.detached(priority: .userInitiated) {
                Result { try WorkspaceSliders.advance(blockID: id, in: snapshot,
                    elapsedSeconds: milliseconds / 1000, state: continuation) }
            }
            let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, document.transientChangeID == token,
                  document.workspace.revision == snapshot.revision else { break }
            switch result {
            case .success(let advanced):
                do { try clock.commit(tick) }
                catch {
                    stopSliderAnimation()
                    message = AxiomMessage(title: "动画已停止", detail: error.localizedDescription)
                    return
                }
                guard document.updateTransientChange(token, with: advanced.document) else { return }
                sliderContinuation = advanced.state
                sliderContinuationRevision = document.workspace.revision
                if advanced.completed { stopSliderAnimation(); return }
            case .failure(let error):
                stopSliderAnimation()
                message = AxiomMessage(title: "动画已停止", detail: error.localizedDescription)
                return
            }
        }
        if sliderToken == token { stopSliderAnimation() }
    }

    private func evaluate() async {
        do { try await NativeFormulaTextView.waitForTypingPause() } catch { return }
        let input = calculationInput
        let worker = Task.detached(priority: .userInitiated) { input.evaluate() }
        let latest = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        if !Task.isCancelled, let result = latest.current(for: calculationInput) {
            calculation = latest
            toneSession.update(document: input.document, evaluation: result)
        }
    }

    private func chooseImportFiles() {
        guard !importing else {
            message = AxiomMessage(title: "导入进行中", detail: "文件选择器将在当前导入完成后可用。继续拖入的文件会按顺序排队；取消导入会同时清空等待队列。")
            return
        }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "完整数学文档独立打开或转换，保留变量与设置；CSV、TSV 和图片插入当前工作区。"
        panel.begin { response in if response == .OK { importURLs(panel.urls) } }
    }

    @discardableResult private func importURLs(_ urls: [URL]) -> Bool {
        guard importQueue.enqueue(urls) else { return false }
        startQueuedImports()
        return true
    }

    private func cancelImports() {
        importQueue.cancelWaiting()
        importCancellationRequested = importing
        importTask?.cancel()
    }

    private func startQueuedImports() {
        guard !importing, importQueue.hasWaitingBatches else { return }
        importing = true
        importCancellationRequested = false
        importTask = Task {
            defer {
                importing = false
                importCancellationRequested = false
                importTask = nil
                // A drop arriving after cancellation is a new explicit request.
                // Let the old task finish before starting that request.
                startQueuedImports()
            }
            var failures: [String] = []
            while !Task.isCancelled, let batch = importQueue.beginNext() {
                failures.append(contentsOf: await importBatch(batch.urls))
                importQueue.finish(batch.id)
            }
            if !failures.isEmpty {
                let alert = NSAlert()
                alert.messageText = "部分文件未能导入"
                alert.informativeText = failures.joined(separator: "\n")
                alert.addButton(withTitle: "好")
                if let window = NSApp.keyWindow { alert.beginSheetModal(for: window, completionHandler: { _ in }) }
                else { _ = alert.runModal() }
            }
        }
    }

    private func importBatch(_ urls: [URL]) async -> [String] {
        let initialRevision = workspace.revision
        let canReplaceEmpty = urls.count == 1 && document.configuration.fileURL == nil && workspace.blocks.isEmpty && workspace.variables.isEmpty
        var items: [(url: URL, kind: NativeImportKind, workspace: WorkspaceDocument)] = []
        var failures: [String] = []
        for url in urls {
            if Task.isCancelled { break }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let worker = Task.detached(priority: .userInitiated) {
                    try Task.checkCancellation()
                    return try NativeWorkspaceImport.read(url)
                }
                let imported = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                try Task.checkCancellation()
                items.append((url, imported.kind, imported.workspace))
            } catch is CancellationError { break }
            catch { failures.append("\(url.lastPathComponent)：\(error.localizedDescription)") }
        }
        let content = items.filter { $0.kind == .content }.map(\.workspace)
        // Commit insertable content before opening other windows. The system may
        // reuse an untouched untitled window when opening a native document.
        if !content.isEmpty, !Task.isCancelled {
            do {
                var changed = workspace
                let previousCount = changed.blocks.count
                let column = min(selectedBlock?.column ?? 0, (workspace.settings.notebookColumns ?? 1) - 1)
                for imported in content { changed = try NativeWorkspaceImport.insertingContent(imported, into: changed, column: column) }
                document.change("导入表格与图片", undoManager: undoManager) { $0 = changed }
                selectedID = changed.blocks.dropFirst(previousCount).first?.id
                presentation = "notebook"
            } catch { failures.append(error.localizedDescription) }
        }
        for item in items where item.kind != .content {
            if Task.isCancelled { break }
            let access = item.url.startAccessingSecurityScopedResource()
            defer { if access { item.url.stopAccessingSecurityScopedResource() } }
            do {
                if item.kind == .nativeDocument {
                    do { try await openImportedDocument(at: item.url) }
                    catch {
                        try Task.checkCancellation()
                        try await openImportedCopy(item.workspace, from: item.url, reason: "系统未能直接打开此文件。可以将完整内容保存为 Axiom 副本后打开；原文件不会被修改。")
                    }
                } else if canReplaceEmpty, workspace.revision == initialRevision, document.configuration.fileURL == nil {
                    document.change("导入完整数学文档", undoManager: undoManager) { $0 = item.workspace }
                    selectedID = item.workspace.blocks.first?.id
                    presentation = "notebook"
                } else {
                    try await openImportedCopy(item.workspace, from: item.url, reason: "将完整工作区转换为独立 Axiom 文档，保留变量、角度、精度、分栏和所有内容。")
                }
            } catch is CancellationError { break }
            catch { failures.append("\(item.url.lastPathComponent)：\(error.localizedDescription)") }
        }
        return failures
    }

    private func openImportedDocument(at url: URL) async throws {
        openingImportedDocument = true
        defer { openingImportedDocument = false }
        try await openDocument(at: url)
    }

    private func openImportedCopy(_ imported: WorkspaceDocument, from sourceURL: URL, reason: String) async throws {
        let presentation = NativeImportSavePanel()
        let panel = presentation.panel
        panel.allowedContentTypes = [.axiomWorkspace]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = NativeWorkspaceImport.copyName(for: sourceURL)
        panel.message = reason
        let response = await presentation.response()
        try Task.checkCancellation()
        guard response == .OK, let destination = panel.url else { return }
        guard destination.standardizedFileURL.resolvingSymlinksInPath() != sourceURL.standardizedFileURL.resolvingSymlinksInPath() else {
            throw AutomationError.invalidArgument("请选择新的 Axiom 文件名，原始导入文件需要保留。")
        }
        let access = destination.startAccessingSecurityScopedResource()
        defer { if access { destination.stopAccessingSecurityScopedResource() } }
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let store = DocumentStore()
            let expected = FileManager.default.fileExists(atPath: destination.path) ? try store.load(from: destination).revision : nil
            _ = try store.save(imported, to: destination, expectedRevision: expected)
        }
        try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        try Task.checkCancellation()
        do { try await openImportedDocument(at: destination) }
        catch { throw AutomationError.invalidArgument("完整副本已保存至 \(destination.path)，但窗口未能打开：\(error.localizedDescription)") }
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
