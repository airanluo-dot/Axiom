#if os(macOS)
import Foundation
import AppKit
import CoreGraphics
import PencilKit

/// Shared conversion used unchanged by both native stroke-text recognition
/// and explicit stroke-to-formula rasterization. No transcript enters this path.
@available(macOS 27.0, *)
func makeNativeStrokeDrawing(_ drawing: StrokeDrawing) throws -> PKDrawing {
    let identifier = Bundle.main.bundleIdentifier
    RecognitionTrace.emit("pencilkit.host", "observed", details: ["bundleIdentifier": identifier ?? "unavailable"])
    guard let identifier, !identifier.isEmpty else {
        // Build56's real macOS reports identify PKReplicaManager saving to a
        // null preferences domain before/during PKDrawing creation. A library
        // cannot invent an application identity for its caller.
        throw RecognitionError.nativeFailure(RecognitionFailure(stage: "pencilkit.host-identity",
            engineVersion: "PencilKit", error: NSError(domain: "AxiomRecognition.NativeHost", code: 1,
                userInfo: [NSLocalizedDescriptionKey:
                    "PencilKit drawing creation requires a main executable with CFBundleIdentifier. Embed the tool's Info.plist in __TEXT,__info_plist, or run inside an identified app/test host."])))
    }
    RecognitionTrace.emit("pencilkit.ink", "begin")
    let ink = PKInk(.pen, color: .black)
    RecognitionTrace.emit("pencilkit.ink", "end")
    return PKDrawing(strokes: drawing.strokes.map { source in
        let points = source.points
        func nativePoint(_ location: CGPoint, time: Double, sample: RecognitionPoint) -> PKStrokePoint {
            PKStrokePoint(location: location, timeOffset: time, size: CGSize(width: 2.5, height: 2.5),
                          opacity: 1, force: CGFloat(sample.force ?? 1), azimuth: CGFloat(sample.azimuth ?? 0),
                          altitude: CGFloat(sample.altitude ?? .pi / 2))
        }
        RecognitionTrace.emit("pencilkit.path", "begin", details: ["points": String(points.count)])
        let createdAt = source.createdAt ?? Date(timeIntervalSince1970: 0)
        let path: PKStrokePath
        if points.count == 1, let point = points.first {
            path = PKStrokePath(controlPoints: [nativePoint(CGPoint(x: point.x, y: point.y), time: point.time, sample: point)], creationDate: createdAt)
        } else {
            let bezier = CGMutablePath()
            bezier.move(to: CGPoint(x: points[0].x, y: points[0].y))
            for point in points.dropFirst() { bezier.addLine(to: CGPoint(x: point.x, y: point.y)) }
            path = PKStrokePath(bezierPath: bezier, creationDate: createdAt) { converted in
                let sample = points[min(points.count - 1, max(0, converted.bezierSegmentIndex))]
                let fraction = Double(converted.index) / Double(max(1, converted.pointCount - 1))
                let time = points[0].time + fraction * ((points.last?.time ?? 0) - points[0].time)
                return nativePoint(converted.location, time: time, sample: sample)
            }
        }
        RecognitionTrace.emit("pencilkit.path", "end")
        RecognitionTrace.emit("pencilkit.stroke", "begin")
        let stroke = PKStroke(ink: ink, path: path, transform: .identity, mask: nil, randomSeed: 0,
                        id: source.id, renderGroupID: nil, renderState: nil)
        RecognitionTrace.emit("pencilkit.stroke", "end")
        return stroke
    })
}

#endif
