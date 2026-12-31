#if os(macOS)
import AppKit
import AxiomDocument
import SwiftUI
import UniformTypeIdentifiers

struct OfflineGuideView: View {
    @AppStorage("appearance") private var appearance = "system"
    @Environment(\.openDocument) private var openDocument
    @State private var library: OfflineLibrary?
    @State private var selection: String?
    @State private var query = ""
    @State private var failure: String?
    @State private var saveError: String?
    @State private var saving = false

    var body: some View {
        Group {
            if let library {
                browser(library)
            } else if let failure {
                ContentUnavailableView("无法打开离线手册", systemImage: "book.closed",
                                       description: Text(failure))
            } else {
                ProgressView("正在打开离线手册…")
            }
        }
        .frame(minWidth: 640, minHeight: 420)
        .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
        .task {
            guard library == nil else { return }
            do {
                guard let resources = Bundle.main.resourceURL else { throw CocoaError(.fileNoSuchFile) }
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try OfflineLibrary(resources: resources)
                }.value
                try Task.checkCancellation()
                selection = loaded.pages.first?.id
                library = loaded
            } catch is CancellationError {
                return
            } catch {
                failure = error.localizedDescription
            }
        }
        .alert("无法打开示例副本", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("好") { saveError = nil }
        } message: { Text(saveError ?? "") }
    }

    private func browser(_ library: OfflineLibrary) -> some View {
        let matches = library.pages.filter { $0.matches(query) }
        let selected = matches.first { $0.id == selection } ?? matches.first
        return NavigationSplitView {
            List(selection: $selection) {
                ForEach(library.sections, id: \.self) { section in
                    let pages = matches.filter { $0.section == section }
                    if !pages.isEmpty {
                        Section(section) {
                            ForEach(pages) { page in
                                Label(page.title, systemImage: symbol(for: page))
                                    .tag(page.id)
                                    .accessibilityIdentifier("guide.page." + page.id)
                            }
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 182, ideal: 225, max: 350)
            .searchable(text: $query, placement: .sidebar, prompt: "搜索章节、术语与函数")
            .onChange(of: query) { _, _ in selection = selected?.id }
        } detail: {
            if let page = selected {
                GuideArticle(page: page, query: query, saving: saving) { saveCopy(of: page) }
                    .id(page.id)
                    .navigationTitle(page.title)
                    .environment(\.openURL, OpenURLAction { link in
                        if let target = library.page(at: link) {
                            query = ""
                            selection = target.id
                            return .handled
                        }
                        return ["https", "http"].contains(link.scheme ?? "") ? .systemAction : .discarded
                    })
            } else {
                ContentUnavailableView.search(text: query)
            }
        }
    }

    private func symbol(for page: OfflineLibrary.Page) -> String {
        if page.example != nil { return "chart.xyaxis.line" }
        if page.url.pathExtension == "json" { return "curlybraces" }
        if page.id == "AGENTS.md" { return "terminal" }
        return "doc.text"
    }

    private func saveCopy(of page: OfflineLibrary.Page) {
        guard !saving else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = page.title + ".axiom"
        panel.allowedContentTypes = [.axiomWorkspace]
        panel.canCreateDirectories = true
        panel.message = "请选择新文件名。示例副本不会覆盖已有文档。"
        saving = true
        panel.begin { result in
            guard result == .OK, let url = panel.url else { saving = false; return }
            Task {
                let access = url.startAccessingSecurityScopedResource()
                defer {
                    if access { url.stopAccessingSecurityScopedResource() }
                    saving = false
                }
                do {
                    _ = try await Task.detached(priority: .userInitiated) { try page.saveExample(to: url) }.value
                    try await openDocument(at: url)
                } catch {
                    saveError = error.localizedDescription
                }
            }
        }
    }
}

private struct GuideArticle: View {
    let page: OfflineLibrary.Page
    let query: String
    let saving: Bool
    let save: () -> Void

    var body: some View {
        let paragraphs = page.paragraphs
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if let example = page.example {
                        Text(page.title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        Text("保存一份独立的工作区即可编辑。内置示例会保留原样。")
                            .foregroundStyle(.secondary)
                        Button("保存副本并打开…", systemImage: "doc.badge.plus", action: save)
                            .buttonStyle(.borderedProminent).controlSize(.large)
                            .accessibilityIdentifier("guide.save-example")
                            .disabled(saving)
                        Divider()
                        ForEach(example.blocks) { block in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(block.title.isEmpty ? block.kind.displayName : block.title)
                                    .font(.headline)
                                Text(verbatim: block.source).font(.system(.body, design: .monospaced))
                            }
                        }
                        Divider()
                        Text("可编辑源文件").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    }
                    ForEach(paragraphs.indices, id: \.self) { index in
                        paragraph(paragraphs[index]).id(index)
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: 750, alignment: .leading)
                .padding(.horizontal, 30).padding(.vertical, 24)
                .frame(maxWidth: .infinity)
            }
            .task(id: query) {
                let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !key.isEmpty, let index = paragraphs.firstIndex(where: { $0.text.localizedStandardContains(key) }) else { return }
                reader.scrollTo(index, anchor: .top)
            }
        }
    }

    @ViewBuilder
    private func paragraph(_ item: GuideParagraph) -> some View {
        switch item.kind {
        case .title, .subtitle:
            Text(verbatim: item.text)
                .font(item.kind == .title ? .largeTitle.bold() : .title2.weight(.semibold))
                .padding(.top, item.kind == .title ? 0 : 10)
                .accessibilityAddTraits(.isHeader)
        case .literal:
            ScrollView(.horizontal) {
                Text(verbatim: item.text)
                    .font(.system(.body, design: .monospaced))
                    .fixedSize(horizontal: true, vertical: true)
                    .padding(12)
            }
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        case .body:
            Text((try? AttributedString(markdown: item.text,
                options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace),
                baseURL: page.url.deletingLastPathComponent())) ?? AttributedString(item.text))
                .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif
