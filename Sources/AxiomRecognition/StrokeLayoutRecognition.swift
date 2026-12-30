import Foundation

/// A proposed group of actual input strokes. Text is populated only by the
/// native subset recognizer; nil never means an invented empty transcription.
public struct HandwritingStrokeGroup: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var strokeIDs: [UUID]
    public var bounds: RecognitionBounds
    public var recognitionAttempted: Bool
    public var text: String?
    public init(id: String, strokeIDs: [UUID], bounds: RecognitionBounds,
                recognitionAttempted: Bool = false, text: String? = nil) {
        self.id = id; self.strokeIDs = strokeIDs; self.bounds = bounds
        self.recognitionAttempted = recognitionAttempted; self.text = text
    }
}

public struct HandwritingRecognitionLayout: Codable, Equatable, Sendable {
    /// A square in original drawing points. It preserves both axes' scale when
    /// converting to the normalized bottom-left coordinates of layout proposals.
    public var coordinateFrame: RecognitionBounds
    public var groups: [HandwritingStrokeGroup]
    public var wholeTextReturned: Bool?
    public var groupingVersion: String
    public var notes: [String]
    public init(coordinateFrame: RecognitionBounds, groups: [HandwritingStrokeGroup],
                wholeTextReturned: Bool? = nil, groupingVersion: String = "ink-connectivity-1", notes: [String] = []) {
        self.coordinateFrame = coordinateFrame; self.groups = groups
        self.wholeTextReturned = wholeTextReturned; self.groupingVersion = groupingVersion; self.notes = notes
    }
}

/// Spatial grouping is a reviewable hypothesis, independent of text content.
/// Input rectangles must be actual rendered-ink bounds supplied by PencilKit.
/// Intersection checks use sampled input paths, never OCR-derived characters.
public enum StrokeLayoutRecognition {
    public static func plan(drawing: StrokeDrawing, renderedBounds: [UUID: RecognitionBounds]) throws -> HandwritingRecognitionLayout {
        let drawing = try drawing.validated()
        guard drawing.strokes.count <= 512 else {
            throw RecognitionError.resourceLimit("Handwriting layout is limited to 512 strokes; the complete drawing and whole-text recognition remain available.")
        }
        let inventory = Set(drawing.strokes.map(\.id))
        guard Set(renderedBounds.keys) == inventory else { throw RecognitionError.invalidLayout("Every input stroke needs its own rendered-ink rectangle") }
        let rectangles = try drawing.strokes.map { stroke -> RecognitionBounds in
            guard let value = renderedBounds[stroke.id] else { throw RecognitionError.invalidLayout("Missing stroke rectangle") }
            try validate(value)
            return value
        }
        let left = rectangles.map(\.x).min()!, top = rectangles.map(\.y).min()!
        let right = rectangles.map { $0.x + $0.width }.max()!, bottom = rectangles.map { $0.y + $0.height }.max()!
        let side = max(right - left, bottom - top)
        guard side.isFinite, side > 0 else { throw RecognitionError.invalidLayout("The drawing has no finite ink extent") }
        let frame = RecognitionBounds(x: left, y: top, width: side, height: side, unit: "points", origin: "topLeft")
        let heights = rectangles.map(\.height).sorted()
        let reference = max(4, heights[min(heights.count - 1, Int(Double(heights.count - 1) * 0.65))])
        let tolerance = max(1, min(4, reference * 0.10))
        let paths = drawing.strokes.map { sampled($0.points, maximum: 32) }
        var owners = Array(drawing.strokes.indices), remaining = 250_000
        func root(_ index: Int) -> Int {
            var value = index
            while owners[value] != value { value = owners[value] }
            return value
        }
        for first in drawing.strokes.indices {
            try Task.checkCancellation()
            for second in drawing.strokes.indices where second > first {
                let a = rectangles[first], b = rectangles[second]
                guard gaps(a, b).x <= reference * 0.40, gaps(a, b).y <= reference * 0.40 else { continue }
                var join = false
                if gaps(a, b).x <= tolerance, gaps(a, b).y <= tolerance {
                    join = try close(paths[first], paths[second], tolerance: tolerance, remaining: &remaining)
                }
                // Two short parallel horizontal strokes can belong to one
                // equality sign. This does not label them; PencilKit still
                // supplies (or declines to supply) the actual text.
                if !join, a.height <= reference * 0.20, b.height <= reference * 0.20,
                   a.width <= reference * 1.3, b.width <= reference * 1.3,
                   min(a.width, b.width) >= reference * 0.35,
                   min(a.x + a.width, b.x + b.width) - max(a.x, b.x) >= min(a.width, b.width) * 0.80,
                   gaps(a, b).y <= reference * 0.30 { join = true }
                // Detached dots may belong to a neighbouring stem. Retain the
                // ambiguity in the plan instead of assigning a character here.
                if !join {
                    let small = a.height < b.height ? a : b, tall = a.height < b.height ? b : a
                    if small.height <= reference * 0.25, small.width <= reference * 0.25,
                       tall.height >= reference * 0.65, tall.width <= reference * 0.65,
                       abs((small.x + small.width / 2) - (tall.x + tall.width / 2)) <= reference * 0.15,
                       gaps(a, b).y <= reference * 0.35 { join = true }
                }
                if join {
                    let firstRoot = root(first), secondRoot = root(second)
                    if firstRoot != secondRoot { owners[max(firstRoot, secondRoot)] = min(firstRoot, secondRoot) }
                }
            }
        }
        let indices = Dictionary(grouping: drawing.strokes.indices, by: root).values.sorted { $0.min()! < $1.min()! }
        let groups = indices.map { values -> HandwritingStrokeGroup in
            let ordered = values.sorted(), ids = ordered.map { drawing.strokes[$0].id }
            let boxes = ordered.map { rectangles[$0] }
            let x = boxes.map(\.x).min()!, y = boxes.map(\.y).min()!
            let maxX = boxes.map { $0.x + $0.width }.max()!, maxY = boxes.map { $0.y + $0.height }.max()!
            return HandwritingStrokeGroup(id: "ink-" + ids[0].uuidString, strokeIDs: ids,
                bounds: RecognitionBounds(x: x, y: y, width: maxX - x, height: maxY - y, unit: "points", origin: "topLeft"))
        }
        return HandwritingRecognitionLayout(coordinateFrame: frame, groups: groups, notes: [
            "Groups are geometric hypotheses based on input stroke proximity; they are not certified character boundaries.",
            "Each group rectangle is the union of its actual PencilKit rendered-ink rectangles, including pen width.",
            "At most 32 existing points per stroke participate in grouping. Original point samples and identifiers remain unchanged.",
            "Connected handwriting can contain multiple characters in one group; it is never divided into fabricated character rectangles."
        ])
    }

    public static func source(from layout: HandwritingRecognitionLayout, engineVersion: String) throws -> RecognitionLayoutSource {
        try validate(layout.coordinateFrame)
        let frame = layout.coordinateFrame
        guard frame.width == frame.height else { throw RecognitionError.invalidLayout("Stroke layout needs an equal-scale square coordinate frame") }
        let epsilon = max(1, abs(frame.x), abs(frame.y), frame.width) * Double.ulpOfOne * 8
        let allIDs = layout.groups.flatMap(\.strokeIDs)
        guard Set(allIDs).count == allIDs.count, Set(layout.groups.map(\.id)).count == layout.groups.count else {
            throw RecognitionError.invalidLayout("Stroke groups must have distinct identifiers and cannot reuse an input stroke")
        }
        var observations: [RecognitionLine] = [], tokens: [RecognitionLayoutToken] = [], skipped = 0
        for group in layout.groups {
            try Task.checkCancellation()
            try validate(group.bounds)
            guard !group.strokeIDs.isEmpty else { throw RecognitionError.invalidLayout("A stroke group cannot be empty") }
            guard group.bounds.x >= frame.x - epsilon, group.bounds.y >= frame.y - epsilon,
                  group.bounds.x + group.bounds.width <= frame.x + frame.width + epsilon,
                  group.bounds.y + group.bounds.height <= frame.y + frame.height + epsilon else {
                throw RecognitionError.invalidLayout("A group rectangle lies outside its drawing coordinate frame")
            }
            guard group.recognitionAttempted, let raw = group.text else { skipped += 1; continue }
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, !text.contains(where: \.isNewline) else { skipped += 1; continue }
            let index = observations.count
            observations.append(RecognitionLine(text: raw, bounds: group.bounds))
            let range = (raw as NSString).range(of: text)
            let box = group.bounds
            let normalized = RecognitionBounds(x: (box.x - frame.x) / frame.width,
                y: 1 - (box.y - frame.y + box.height) / frame.height, width: box.width / frame.width, height: box.height / frame.height,
                unit: "normalized", origin: "bottomLeft")
            tokens.append(RecognitionLayoutToken(id: group.id, text: text, observationIndex: index,
                rangeLocation: range.location, rangeLength: range.length, bounds: normalized, sourceStrokeIDs: group.strokeIDs))
        }
        var notes = layout.notes + [
            "Token text is the actual result of PKStrokeRecognizer.recognizedText(strokeIDs:) for that group.",
            "Token rectangles describe a complete stroke group, not a native per-character confidence or rectangle.",
            "PencilKit supplies no confidence score. All text and mathematical-layout candidates require correction."
        ]
        if skipped > 0 { notes.append("\(skipped) groups were unqueried or returned no usable single-line text; they remain in strokeLayout and cannot supply formula glyphs.") }
        return RecognitionLayoutSource(engineVersion: engineVersion, recognitionLevel: "stroke-subsets", observations: observations,
            tokens: tokens, notes: notes, coordinateFrame: frame, sourceStrokeIDs: allIDs)
    }

    private static func validate(_ bounds: RecognitionBounds) throws {
        guard bounds.unit == "points", bounds.origin == "topLeft",
              [bounds.x, bounds.y, bounds.width, bounds.height, bounds.x + bounds.width, bounds.y + bounds.height].allSatisfy(\.isFinite),
              bounds.width > 0, bounds.height > 0 else { throw RecognitionError.invalidLayout("Rendered stroke bounds must be finite positive rectangles in drawing points") }
    }

    private static func sampled(_ values: [RecognitionPoint], maximum: Int) -> [RecognitionPoint] {
        guard values.count > maximum else { return values }
        return (0..<maximum).map { values[$0 * (values.count - 1) / (maximum - 1)] }
    }

    private static func gaps(_ a: RecognitionBounds, _ b: RecognitionBounds) -> (x: Double, y: Double) {
        (max(0, max(a.x, b.x) - min(a.x + a.width, b.x + b.width)),
         max(0, max(a.y, b.y) - min(a.y + a.height, b.y + b.height)))
    }

    private static func close(_ a: [RecognitionPoint], _ b: [RecognitionPoint], tolerance: Double, remaining: inout Int) throws -> Bool {
        func distance(_ p: RecognitionPoint, _ start: RecognitionPoint, _ end: RecognitionPoint) -> Double {
            let dx = end.x - start.x, dy = end.y - start.y, denominator = dx * dx + dy * dy
            let fraction = denominator == 0 ? 0 : max(0, min(1, ((p.x - start.x) * dx + (p.y - start.y) * dy) / denominator))
            return hypot(p.x - start.x - fraction * dx, p.y - start.y - fraction * dy)
        }
        for i in 0..<max(1, a.count - 1) {
            try Task.checkCancellation()
            let p = a[i], q = a[min(i + 1, a.count - 1)]
            for j in 0..<max(1, b.count - 1) {
                remaining -= 1
                guard remaining >= 0 else { throw RecognitionError.resourceLimit("Stroke layout grouping exceeded its geometric comparison budget") }
                let r = b[j], s = b[min(j + 1, b.count - 1)]
                let denominator = (q.x - p.x) * (s.y - r.y) - (q.y - p.y) * (s.x - r.x)
                if denominator != 0 {
                    let first = ((r.x - p.x) * (s.y - r.y) - (r.y - p.y) * (s.x - r.x)) / denominator
                    let second = ((r.x - p.x) * (q.y - p.y) - (r.y - p.y) * (q.x - p.x)) / denominator
                    if (0...1).contains(first), (0...1).contains(second) { return true }
                }
                if min(distance(p, r, s), distance(q, r, s), distance(r, p, q), distance(s, p, q)) <= tolerance { return true }
            }
        }
        return false
    }
}
