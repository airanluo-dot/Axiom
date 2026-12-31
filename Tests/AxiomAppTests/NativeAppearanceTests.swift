#if os(macOS)
import AppKit
import SceneKit
import SwiftUI
import Testing
@testable import AxiomApp

@Test @MainActor func sceneCameraAdjustsInertiaWithoutChangingTheDocumentPoseOrDisablingControls() throws {
    _ = NSApplication.shared
    let view = NativePlotSceneView(frame: NSRect(x: 0, y: 0, width: 320, height: 240),
        options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
    defer { view.stopCameraObservation(); view.stopCurveUpdates() }
    let scene = SCNScene(), camera = SCNNode()
    camera.camera = SCNCamera()
    camera.position = SCNVector3(1, 2, 4)
    camera.look(at: SCNVector3Zero)
    scene.rootNode.addChildNode(camera)
    view.scene = scene
    view.pointOfView = camera
    view.allowsCameraControl = true
    let original = camera.simdTransform
    for enabled in [false, true, true, false] {
        view.applyReduceMotion(enabled)
        #expect(view.defaultCameraController.inertiaEnabled == !enabled)
        #expect(view.allowsCameraControl)
        #expect(view.pointOfView === camera)
        let transform = camera.simdTransform
        for column in 0..<4 { #expect(transform[column] == original[column]) }
        if enabled { #expect(!view.defaultCameraController.isInertiaRunning) }
    }
}

@Test @MainActor func documentCardRendersOpaqueAtBothScalesWithReducedTransparency() throws {
    _ = NSApplication.shared
    for scale: CGFloat in [1, 2] {
        for scheme: ColorScheme in [.light, .dark] {
            for reduced in [false, true] {
                let content = WorkspaceCardBackground(reduceTransparency: reduced, increasedContrast: reduced)
                    .frame(width: 80, height: 44)
                    .environment(\.colorScheme, scheme)
                let renderer = ImageRenderer(content: content)
                renderer.scale = scale
                let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
                #expect(bitmap.pixelsWide == Int(80 * scale))
                #expect(bitmap.pixelsHigh == Int(44 * scale))
                let pixel = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2))
                let color = try #require(pixel.usingColorSpace(.sRGB))
                #expect(abs(color.alphaComponent - (reduced ? 1 : 0.65)) <= 1.0 / 255)
                if scheme == .light {
                    #expect(color.whiteComponentForComparison > 0.5)
                } else {
                    #expect(color.whiteComponentForComparison < 0.5)
                }
            }
        }
    }
}

private extension NSColor {
    var whiteComponentForComparison: CGFloat {
        (redComponent + greenComponent + blueComponent) / 3
    }
}
#endif
