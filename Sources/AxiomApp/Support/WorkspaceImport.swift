#if os(macOS)
import Foundation
import AppKit
import AxiomDocument
import AxiomAutomation

enum NativeImportKind: Equatable, Sendable { case nativeDocument, convertedDocument, content }

struct NativeWorkspaceImportResult: Sendable {
    var workspace: WorkspaceDocument
    var kind: NativeImportKind
}

enum NativeWorkspaceImport {
    static func kind(for url: URL) throws -> NativeImportKind {
        switch url.pathExtension.lowercased() {
        case "axiom", "json": return .nativeDocument
        case "md", "markdown", "tex", "latex", "mathml", "mml", "xml", "axiomplugin": return .convertedDocument
        case "csv", "tsv", "png", "jpg", "jpeg", "tiff", "pdf", "svg": return .content
        default: throw AutomationError.notSupported("Unsupported import format: \(url.pathExtension)")
        }
    }

    static func read(_ url: URL) throws -> NativeWorkspaceImportResult {
        let sourceKind = try kind(for: url)
        var result: Result<NativeWorkspaceImportResult, Error>?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
            result = Result {
                var importedKind = sourceKind
                if coordinatedURL.pathExtension.lowercased() == "json" {
                    let source = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: coordinatedURL))
                    if source["functions"].arrayValue != nil { importedKind = .convertedDocument }
                }
                let value = try AutomationService().execute(AutomationRequest(operation: "import", arguments: ["path": .string(coordinatedURL.path)]))
                return NativeWorkspaceImportResult(workspace: try value.decode(WorkspaceDocument.self), kind: importedKind)
            }
        }
        if let result { return try result.get() }
        if let coordinationError { throw coordinationError }
        throw CocoaError(.fileReadUnknown)
    }

    static func insertingContent(_ imported: WorkspaceDocument, into destination: WorkspaceDocument, column: Int) throws -> WorkspaceDocument {
        guard imported.variables.isEmpty, imported.blocks.allSatisfy({ $0.kind == .table || $0.kind == .image }) else {
            throw AutomationError.invalidArgument("This file contains a complete mathematical workspace and must be opened separately to preserve its definitions and settings.")
        }
        guard column >= 0, column < (destination.settings.notebookColumns ?? 1) else { throw DocumentError.invalid("Invalid destination notebook column") }
        var result = destination
        result.blocks.append(contentsOf: imported.blocks.map { block in
            var copy = block
            copy.id = UUID()
            copy.column = column
            return copy
        })
        return try result.validated()
    }

    static func copyName(for sourceURL: URL) -> String {
        let stem = sourceURL.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return (stem.isEmpty ? "Imported" : stem) + " - Imported.axiom"
    }
}

@MainActor final class NativeImportSavePanel {
    let panel = NSSavePanel()

    func response() async -> NSApplication.ModalResponse {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                panel.begin { continuation.resume(returning: $0) }
            }
        } onCancel: {
            Task { @MainActor [self] in panel.cancel(nil) }
        }
    }
}
#endif
