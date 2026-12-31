import Foundation

/// A signed app reads its help from the relocated Resources directory only.
/// A file can be opened from a local link only if the index lists it.
public struct OfflineLibrary: Sendable {
    public struct Page: Identifiable, Sendable {
        public let id: String
        public let title: String
        public let section: String
        public let url: URL
        public let content: String
        public let example: WorkspaceDocument?

        public func matches(_ query: String) -> Bool {
            let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty || title.localizedStandardContains(text)
                || section.localizedStandardContains(text) || content.localizedStandardContains(text)
                || id.localizedStandardContains(text)
        }

        public func saveExample(to destination: URL) throws -> WorkspaceDocument {
            guard var example, destination.isFileURL, destination.pathExtension.lowercased() == "axiom" else {
                throw DocumentError.invalid("只有工作区示例可另存为 .axiom 文件。")
            }
            // A copy has independent identity. Its block identifiers are
            // internal references and must remain paired with the original
            // dependencies, actions and styles.
            example.id = UUID()
            return try DocumentStore().save(example, to: destination)
        }
    }

    private struct Index: Decodable {
        struct Entry: Decodable { let section, title, path: String }
        let schemaVersion: Int
        let items: [Entry]
    }

    public let pages: [Page]
    public let sections: [String]

    public init(resources: URL) throws {
        guard resources.isFileURL else { throw DocumentError.invalid("离线手册需要本机资源目录。") }
        let root = resources.standardizedFileURL.resolvingSymlinksInPath()
        func source(_ name: String) throws -> (URL, Data) {
            let fields = name.split(separator: "/", omittingEmptySubsequences: false)
            guard name == "AGENTS.md" || (fields.count == 2 && ["Docs", "Examples", "Schema"].contains(fields[0])
                && !["", ".", ".."].contains(fields[1]) && !name.contains("\\") && !name.contains("\0")) else {
                throw DocumentError.invalid("离线手册中有无效文件名。")
            }
            let url = root.appendingPathComponent(name, isDirectory: false)
            let metadata = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard url.resolvingSymlinksInPath().path == url.path, metadata.isRegularFile == true,
                  let size = metadata.fileSize, size > 0, size <= 4_194_304 else {
                throw DocumentError.invalid("离线资料损坏或指向应用外的文件。")
            }
            return (url, try Data(contentsOf: url))
        }
        let index = try JSONDecoder().decode(Index.self, from: source("Docs/OfflineLibrary.json").1)
        guard index.schemaVersion == 1, !index.items.isEmpty else {
            throw DocumentError.invalid("不支持此版本的离线手册。")
        }
        var seen = Set<String>(), sections: [String] = []
        var pages: [Page] = []
        for entry in index.items {
            try Task.checkCancellation()
            let (url, data) = try source(entry.path)
            guard !entry.title.isEmpty, !entry.section.isEmpty, seen.insert(entry.path.lowercased()).inserted,
                  let text = String(data: data, encoding: .utf8) else {
                throw DocumentError.invalid("离线手册中有重复或无法读取的条目。")
            }
            let example = url.pathExtension == "axiom" ? try DocumentCodec.decode(data) : nil
            pages.append(Page(id: entry.path, title: entry.title, section: entry.section,
                              url: url, content: text, example: example))
            if !sections.contains(entry.section) { sections.append(entry.section) }
        }
        self.pages = pages
        self.sections = sections
    }

    public func page(at location: URL) -> Page? {
        guard location.isFileURL, (location.host ?? "").isEmpty else { return nil }
        let path = location.standardizedFileURL.path
        return pages.first { $0.url.path == path }
    }
}
