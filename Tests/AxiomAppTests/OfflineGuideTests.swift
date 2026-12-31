import AxiomDocument
import Foundation
import Testing
@testable import AxiomApp

@Test func offlineGuidePreservesMathCommandsAndMarkdownTables() throws {
    let source = """
    # 入门
    输入 `y=(x²−4)/2`。
    ## Request
    ````sh
    axiom request '{"operation":"evaluate","arguments":{"expression":"1/6+1/3"}}'

    # keep the indentation and inner fence
      ```
    ````
    | x | y |
    |---|---|
    | 1 | 3 |

    ~~~text
    x+y
    ~~~
    """
    let items = GuideParagraph.parse(source)
    #expect(items.map(\.kind) == [.title, .body, .subtitle, .literal, .literal, .literal])
    let command = try #require(items.first(where: { $0.kind == .literal }))
    #expect(command.text == """
    axiom request '{"operation":"evaluate","arguments":{"expression":"1/6+1/3"}}'

    # keep the indentation and inner fence
      ```
    """)
    #expect(items.first(where: { $0.kind == .body })?.text == "输入 `y=(x²−4)/2`。")
    #expect(items.contains { $0.text == "| x | y |\n|---|---|\n| 1 | 3 |" })
    #expect(items.last?.text == "x+y")
}

@Test func offlineGuideReadsAllPublishedChaptersAndVerbatimJSON() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let library = try OfflineLibrary(resources: root)
    for page in library.pages {
        let blocks = page.paragraphs
        #expect(!blocks.isEmpty)
        if page.url.pathExtension != "md" {
            #expect(blocks == [GuideParagraph(kind: .literal, text: page.content)])
        }
    }
    let agent = try #require(library.pages.first { $0.id == "Docs/InstalledAgents.md" })
    #expect(agent.paragraphs.contains { $0.kind == .literal && $0.text.contains("ParabolaAndLine.axiom") })
}

#if os(macOS)
@Test @MainActor func nativeHelpLoadsTheInstalledLibraryAndBothActualWorkspaces() throws {
    let app = ProcessInfo.processInfo.environment["AXIOM_NATIVE_APP_BUNDLE"] ?? "dist/Axiom.app"
    let bundle = try #require(Bundle(url: URL(fileURLWithPath: app)))
    let library = try OfflineLibrary(resources: #require(bundle.resourceURL))
    let guide = try #require(library.pages.first { $0.id == "AGENTS.md" })
    let target = try #require(URL(string: "Docs/AgentAPI.md", relativeTo: guide.url))
    #expect(library.page(at: target)?.id == "Docs/AgentAPI.md")
    #expect(library.pages.compactMap(\.example).count == 2)
    #expect(library.pages.first { $0.id == "Examples/ParabolaAndLine.axiom" }?.example?.blocks.map(\.source)
            == ["y=(x²−4)/2", "y=x+2"])
    #expect(!library.pages.contains { $0.id.contains("Evidence/") })
    let blank = WorkspaceDocument()
    let request = try #require(GraphExampleRequest(workspace: blank, fileURL: nil))
    let sample = try request.load(from: #require(bundle.resourceURL))
    #expect(sample.id == blank.id)
    #expect(sample.revision != blank.revision)
    #expect(NativePlotWorkflow.opensInPlotView(sample))
    let first = try #require(NativePlotWorkflow.restoredSelection(nil, in: sample))
    let analysis = try NativePlotWorkflow.analysis(for: first, in: sample)
    let comparison = try #require(analysis.comparisons.first)
    #expect(comparison.points.map(\.exactX) == ["-2", "4"])
    #expect(comparison.points.map(\.exactY) == ["0", "6"])
}
#endif
