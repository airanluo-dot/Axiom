import Foundation
import AxiomPlot
import AxiomAutomation

struct NativeCurveRibbonMesh: Sendable {
    /// x/y are logical display points; z is the renderer's normalized depth.
    let screenVertices: [Point3D]
    let colors: [NativePlotColor]
    let triangles: [Triangle3D]
    let diagnostics: [String]
}

/// Display-only tessellation. The original mathematical samples and their
/// colors stay unchanged while this mesh follows the camera and window size.
enum NativeCurveRibbons {
    private struct Sample {
        let screen: Point3D
        let inverseW: Double
        let color: NativePlotColor
    }

    static func make(segments: [[Point3D]], colors: [[NativePlotColor]], lineWidth: Double,
                     viewport: PlotBounds2D, depthRange: ClosedRange<Double>, orthographic: Bool,
                     cameraDepth: (Point3D) -> Double,
                     project: (Point3D) -> Point3D) throws -> NativeCurveRibbonMesh {
        try viewport.validate()
        guard lineWidth.isFinite, lineWidth > 0, lineWidth <= 16_384,
              depthRange.lowerBound.isFinite, depthRange.upperBound.isFinite,
              depthRange.lowerBound > 0, depthRange.upperBound > depthRange.lowerBound,
              segments.count == colors.count else {
            throw PlotError.invalidArgument("Space-curve rendering requires a positive line width of at most 16384 points and a finite camera frustum")
        }
        guard zip(segments, colors).allSatisfy({ $0.0.count == $0.1.count }) else {
            throw PlotError.invalidArgument("Space-curve colors do not match their original samples")
        }
        let margin = lineWidth * 2 + 4
        let clipping = PlotBounds2D(xMin: viewport.xMin - margin, xMax: viewport.xMax + margin,
                                    yMin: viewport.yMin - margin, yMax: viewport.yMax + margin)
        try clipping.validate()
        var paths: [[Sample]] = [], rejected = 0

        func projected(_ position: Point3D, color: NativePlotColor) -> Sample? {
            let depth = cameraDepth(position), screen = project(position)
            guard depth.isFinite, depth > 0, screen.isFinite,
                  screen.z >= -1e-5, screen.z <= 1 + 1e-5 else { return nil }
            let inverseW = orthographic ? 1 : 1 / depth
            guard inverseW.isFinite, inverseW > 0 else { return nil }
            return Sample(screen: Point3D(x: screen.x, y: screen.y, z: max(0, min(1, screen.z))),
                          inverseW: inverseW, color: color)
        }

        func atScreenFraction(_ fraction: Double, point: Point2D, first: Sample, last: Sample) -> Sample {
            let t = max(0, min(1, fraction))
            let a = (1 - t) * first.inverseW, b = t * last.inverseW
            let inverseW = a + b
            // Vertex colors are attributes of the original spatial segment.
            // Cropping in projected coordinates requires perspective correction.
            let attributeFraction = inverseW > 0 ? b / inverseW : t
            return Sample(screen: Point3D(x: point.x, y: point.y, z: first.screen.z * (1 - t) + last.screen.z * t),
                          inverseW: inverseW,
                          color: first.color.interpolatedLinear(to: last.color, fraction: attributeFraction))
        }

        for (segmentIndex, segment) in segments.enumerated() {
            try Task.checkCancellation()
            guard let firstPosition = segment.first else { continue }
            let palette = colors[segmentIndex]
            if segment.allSatisfy({ $0 == firstPosition }) {
                let depth = cameraDepth(firstPosition)
                if depthRange.contains(depth) {
                    let samples = palette.contains(where: { $0 != palette[0] }) ? palette : [palette[0]]
                    for color in samples {
                        if let value = projected(firstPosition, color: color), visible(value.screen, in: clipping) { paths.append([value]) }
                    }
                }
                continue
            }
            var current: [Sample] = []
            func flush() {
                if !current.isEmpty { paths.append(current); current.removeAll(keepingCapacity: true) }
            }
            for index in 1..<segment.count {
                if index % 256 == 0 { try Task.checkCancellation() }
                let start = segment[index - 1], end = segment[index]
                let da = cameraDepth(start), db = cameraDepth(end)
                guard start.isFinite, end.isFinite, da.isFinite, db.isFinite else { rejected += 1; flush(); continue }
                guard let interval = depthInterval(da, db, range: depthRange) else { flush(); continue }
                let a = interpolate(start, end, interval.lowerBound), b = interpolate(start, end, interval.upperBound)
                let ca = palette[index - 1].interpolatedLinear(to: palette[index], fraction: interval.lowerBound)
                let cb = palette[index - 1].interpolatedLinear(to: palette[index], fraction: interval.upperBound)
                guard let pa = projected(a, color: ca), let pb = projected(b, color: cb) else { rejected += 1; flush(); continue }
                let screenA = Point2D(x: pa.screen.x, y: pa.screen.y), screenB = Point2D(x: pb.screen.x, y: pb.screen.y)
                if hypot(screenA.x - screenB.x, screenA.y - screenB.y) <= 1e-9 {
                    let nearest = pa.screen.z < pb.screen.z ? pa : pb
                    guard visible(nearest.screen, in: clipping) else { flush(); continue }
                    if let previous = current.last,
                       hypot(previous.screen.x - nearest.screen.x, previous.screen.y - nearest.screen.y) <= 1e-9 {
                        if nearest.screen.z <= previous.screen.z { current[current.count - 1] = nearest }
                    } else { flush(); current.append(nearest) }
                    continue
                }
                guard let clipped = try PlotRendering.clipSegment(from: screenA, to: screenB, bounds: clipping) else { flush(); continue }
                let va = atScreenFraction(clipped.startFraction, point: clipped.start, first: pa, last: pb)
                let vb = atScreenFraction(clipped.endFraction, point: clipped.end, first: pa, last: pb)
                if let previous = current.last, previous.screen != va.screen || previous.color != va.color { flush() }
                if current.isEmpty { current.append(va) }
                if hypot(vb.screen.x - va.screen.x, vb.screen.y - va.screen.y) <= 1e-9 {
                    // A curve along the viewing ray becomes a visible point.
                    if let previous = current.last, vb.screen.z < previous.screen.z { current[current.count - 1] = vb }
                } else { current.append(vb) }
            }
            flush()
        }

        var vertices: [Point3D] = [], palette: [NativePlotColor] = [], triangles: [Triangle3D] = []
        let half = lineWidth / 2
        for path in paths {
            try Task.checkCancellation()
            guard let first = path.first else { continue }
            if path.count == 1 {
                let center = vertices.count, radius = max(3, lineWidth), sides = 20
                vertices.append(first.screen); palette.append(first.color)
                for index in 0..<sides {
                    let angle = Double(index) * (2 * Double.pi / Double(sides))
                    vertices.append(Point3D(x: first.screen.x + radius * cos(angle), y: first.screen.y + radius * sin(angle), z: first.screen.z))
                    palette.append(first.color)
                }
                for index in 0..<sides {
                    triangles.append(Triangle3D(a: center, b: center + 1 + index, c: center + 1 + ((index + 1) % sides)))
                }
                continue
            }
            let startIndex = vertices.count
            for index in path.indices {
                let previous = path[max(0, index - 1)].screen, current = path[index].screen
                let next = path[min(path.count - 1, index + 1)].screen
                let before = direction(from: previous, to: current), after = direction(from: current, to: next)
                let tangent: Point2D
                if index == 0 { tangent = after }
                else if index == path.count - 1 { tangent = before }
                else {
                    let x = before.x + after.x, y = before.y + after.y, length = hypot(x, y)
                    tangent = length > 1e-9 ? Point2D(x: x / length, y: y / length) : after
                }
                let normal = Point2D(x: -tangent.y, y: tangent.x)
                let reference = index == path.count - 1 ? before : after
                let denominator = abs(normal.x * -reference.y + normal.y * reference.x)
                // A bounded miter joins neighboring quads without round discs
                // repeatedly applying translucent alpha at every sample.
                let extent = half / max(0.25, denominator)
                vertices.append(Point3D(x: current.x + normal.x * extent, y: current.y + normal.y * extent, z: current.z))
                vertices.append(Point3D(x: current.x - normal.x * extent, y: current.y - normal.y * extent, z: current.z))
                palette.append(contentsOf: [path[index].color, path[index].color])
                if index > 0 {
                    let base = startIndex + (index - 1) * 2
                    triangles.append(Triangle3D(a: base, b: base + 1, c: base + 2))
                    triangles.append(Triangle3D(a: base + 2, b: base + 1, c: base + 3))
                }
            }
        }
        guard vertices.allSatisfy(\.isFinite) else { throw PlotError.invalidArgument("Space-curve tessellation produced nonfinite screen coordinates") }
        let notes = rejected == 0 ? [] : ["\(rejected) 个线段无法在当前相机裁剪精度下显示，已保留原始数学采样。请调整视口或相机距离。"]
        return NativeCurveRibbonMesh(screenVertices: vertices, colors: palette, triangles: triangles, diagnostics: notes)
    }

    private static func depthInterval(_ first: Double, _ last: Double, range: ClosedRange<Double>) -> ClosedRange<Double>? {
        if range.contains(first), range.contains(last) { return 0...1 }
        if first == last { return range.contains(first) ? 0...1 : nil }
        if first < range.lowerBound && last < range.lowerBound { return nil }
        if first > range.upperBound && last > range.upperBound { return nil }
        func crossing(_ depth: Double) -> Double {
            let scale = max(abs(first), max(abs(last), abs(depth)))
            return (depth / scale - first / scale) / (last / scale - first / scale)
        }
        let t0 = crossing(range.lowerBound), t1 = crossing(range.upperBound)
        let lower = max(0, min(t0, t1)), upper = min(1, max(t0, t1))
        guard lower.isFinite, upper.isFinite, lower <= upper else { return nil }
        return lower...upper
    }

    private static func interpolate(_ first: Point3D, _ last: Point3D, _ t: Double) -> Point3D {
        Point3D(x: first.x * (1 - t) + last.x * t,
                y: first.y * (1 - t) + last.y * t,
                z: first.z * (1 - t) + last.z * t)
    }

    private static func visible(_ point: Point3D, in bounds: PlotBounds2D) -> Bool {
        (bounds.xMin...bounds.xMax).contains(point.x) && (bounds.yMin...bounds.yMax).contains(point.y)
    }

    private static func direction(from: Point3D, to: Point3D) -> Point2D {
        let dx = to.x - from.x, dy = to.y - from.y, length = hypot(dx, dy)
        return length > 1e-12 ? Point2D(x: dx / length, y: dy / length) : Point2D(x: 1, y: 0)
    }
}
