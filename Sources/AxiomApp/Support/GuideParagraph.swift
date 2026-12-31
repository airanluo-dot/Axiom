import AxiomDocument
import Foundation

/// Split the local reference into lazily rendered paragraphs. Code fences,
/// tables and JSON use verbatim text, so Markdown never changes a command.
struct GuideParagraph: Equatable {
    enum Kind: Equatable { case title, subtitle, body, literal }
    let kind: Kind
    let text: String

    static func parse(_ text: String) -> [GuideParagraph] {
        var result: [GuideParagraph] = []
        var lines: [String] = []
        var fence: String?
        var mode: Kind = .body
        func emit() {
            if !lines.isEmpty {
                result.append(GuideParagraph(kind: mode, text: lines.joined(separator: "\n")))
                lines.removeAll(keepingCapacity: true)
            }
        }
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if let marker = fence {
                if trimmed.hasPrefix(marker), trimmed.allSatisfy({ $0 == marker.first }) {
                    emit()
                    fence = nil
                    mode = .body
                } else { lines.append(line) }
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                emit()
                fence = String(trimmed.prefix { $0 == trimmed.first })
                mode = .literal
                continue
            }
            if trimmed.isEmpty { emit(); continue }
            let hashes = trimmed.prefix { $0 == "#" }.count
            if (1...6).contains(hashes), trimmed.dropFirst(hashes).first == " " {
                emit()
                result.append(GuideParagraph(kind: hashes == 1 ? .title : .subtitle,
                                             text: String(trimmed.dropFirst(hashes + 1))))
                continue
            }
            let next: Kind = trimmed.hasPrefix("|") ? .literal : .body
            if next != mode { emit(); mode = next }
            lines.append(line)
        }
        emit()
        return result
    }
}

extension OfflineLibrary.Page {
    var paragraphs: [GuideParagraph] {
        if url.pathExtension == "md" { return GuideParagraph.parse(content) }
        return [GuideParagraph(kind: .literal, text: content)]
    }
}
