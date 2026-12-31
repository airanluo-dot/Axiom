// Render what Launch Services returns for the newly built application.
// This is a build-time inspection tool and is never included in the app.
import AppKit
import Foundation

enum IconInspectionError: Error { case invalidArguments, bitmap, emptyDrawing }

guard CommandLine.arguments.count == 3 else { throw IconInspectionError.invalidArguments }
let app = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
_ = NSApplication.shared
let image = NSWorkspace.shared.icon(forFile: app.path)
for size in [32, 256] {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                       bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw IconInspectionError.bitmap
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let bounds = NSRect(x: 0, y: 0, width: CGFloat(size), height: CGFloat(size))
    context.cgContext.clear(bounds)
    image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    guard let data = bitmap.representation(using: .png, properties: [:]),
          (bitmap.colorAt(x: size / 2, y: size / 2)?.alphaComponent ?? 0) > 0.5 else {
        throw IconInspectionError.emptyDrawing
    }
    try data.write(to: output.appendingPathComponent("AppIcon-\(size).png"), options: .atomic)
}
