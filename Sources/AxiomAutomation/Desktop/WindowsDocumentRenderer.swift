#if os(Windows)
import Foundation
import AxiomDocument
import AxiomMath
import AxiomPlot
import CWindowsCanvas

/// Export to memory. Only the caller writes to disk, after scope, collision
/// and revision policy have been checked by the ordinary format operation.
enum WindowsDocumentRenderer {
    private struct Presentation: Encodable {
        var scene: DesktopScene
        var only: UUID?
        var assets: [String: DocumentAsset]
    }

    static func render(format: String, document: WorkspaceDocument, expression: String?,
                       bounds: PlotBounds2D, selected: MathBlock?, mathModules: [any MathFunctionModule]) throws -> Data {
        guard mathModules.isEmpty else {
            throw AutomationError.notSupported("This renderer cannot sample an injected custom math module.")
        }
        var model = document
        model.settings.xMin = bounds.xMin; model.settings.xMax = bounds.xMax
        model.settings.yMin = bounds.yMin; model.settings.yMax = bounds.yMax
        var only = selected?.id
        if let expression {
            let matching = selected ?? document.blocks.first(where: { $0.source == expression && $0.kind == .plot2D })
            let temporary = MathBlock(kind: .plot2D, source: expression, style: matching?.style ?? .init(),
                plotKind: matching?.plotKind, statisticalPlot: matching?.statisticalPlot)
            model.blocks.append(temporary)
            only = temporary.id
        }
        let snapshot = try WorkspaceSessionRegistry().open(model)
        let scene = DesktopScene(snapshot, selected: only, pristine: model.revision, service: AutomationService())
        var images: [String: DocumentAsset] = [:]
        for block in model.blocks where block.kind == .image && (only == nil || only == block.id) {
            guard let asset = block.asset else { throw AutomationError.invalidArgument("Image block has no attachment") }
            images[block.id.uuidString] = asset
        }
        let payload = try JSONEncoder().encode(Presentation(scene: scene, only: only, assets: images))
        try Task.checkCancellation()
        var output: UnsafeMutablePointer<UInt8>?
        var length = 0
        let status = payload.withUnsafeBytes { input in
            axiom_win_render(input.bindMemory(to: UInt8.self).baseAddress, input.count,
                             format == "pdf" ? 1 : 0, &output, &length)
        }
        guard let output else { throw AutomationError.notSupported("The bundled Windows renderer is unavailable.") }
        defer { axiom_win_render_release(output) }
        try Task.checkCancellation()
        guard length > 0, length <= 512 * 1024 * 1024 else {
            throw AutomationError.invalidArgument("Invalid native export size.")
        }
        let bytes = Data(bytes: output, count: length)
        if status != 0 { throw AutomationError.invalidArgument(String(decoding: bytes, as: UTF8.self)) }
        return bytes
    }
}
#endif
