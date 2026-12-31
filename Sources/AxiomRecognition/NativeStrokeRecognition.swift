#if os(macOS)
import Foundation
import PencilKit
import CoreGraphics

@available(macOS 27.0, *)
enum NativeStrokeRecognition {
    static func recognize(source: StrokeDrawing, native: PKDrawing, recognizer: PKStrokeRecognizer,
                          languages: [String]) async throws -> RecognitionResult {
        try Task.checkCancellation()
        RecognitionTrace.emit("strokes.update", "begin")
        await recognizer.updateDrawing(native)
        RecognitionTrace.emit("strokes.update", "end")
        try Task.checkCancellation()
        RecognitionTrace.emit("strokes.whole", "begin")
        let whole = await recognizer.recognizedText(strokeIDs: nil)
        RecognitionTrace.emit("strokes.whole", "end", details: ["returnedText": String(whole != nil)])
        try Task.checkCancellation()
        let version = "PencilKit.PKStrokeRecognizer \(PKStrokeRecognizer.recognitionVersion)"
        let text = whole ?? ""
        let activeLanguages = await recognizer.languages
        let usedLanguages = activeLanguages.map(\.minimalIdentifier)
        var notes = [
            "On-device handwriting recognition; the original drawing, stroke identifiers and point samples remain in sourceDrawing.",
            "PencilKit exposes no confidence score or model error through recognizedText(strokeIDs:). Nil results are retained as nil, not interpreted as proof that no handwriting exists.",
            "Primary text comes from the whole drawing. Independently queried stroke subsets never replace that transcript automatically.",
            "Ink width and unmeasured stylus properties use rendering defaults. Layout rectangles come from the resulting PKStroke.renderBounds.",
            "Actual PencilKit language priority: \(usedLanguages.joined(separator: ", "))."
        ]
        var layout: HandwritingRecognitionLayout?
        var layoutSource: RecognitionLayoutSource?
        var candidates: [RecognitionLayoutCandidate]?
        do {
            let rendered = Dictionary(uniqueKeysWithValues: native.strokes.map { ($0.id, bounds($0.renderBounds)) })
            var plan = try StrokeLayoutRecognition.plan(drawing: source, renderedBounds: rendered)
            plan.wholeTextReturned = whole != nil
            // Each query has an explicit set of real IDs. At most 128 groups
            // reach the actor; all remaining groups and strokes stay readable.
            let queried = min(128, plan.groups.count)
            for index in 0..<queried {
                try Task.checkCancellation()
                RecognitionTrace.emit("strokes.subset", "begin", details: ["index": String(index)])
                let value = await recognizer.recognizedText(strokeIDs: Set(plan.groups[index].strokeIDs))
                RecognitionTrace.emit("strokes.subset", "end", details: ["index": String(index), "returnedText": String(value != nil)])
                try Task.checkCancellation()
                plan.groups[index].recognitionAttempted = true
                plan.groups[index].text = value
            }
            if plan.groups.count > queried {
                plan.notes.append("Only the first \(queried) of \(plan.groups.count) groups were queried; layout coverage is incomplete and the remaining groups are marked unqueried.")
            }
            let nilCount = plan.groups.filter { $0.recognitionAttempted && $0.text == nil }.count
            if nilCount > 0 { plan.notes.append("PencilKit returned nil for \(nilCount) queried groups, without an error or confidence value; no text or glyph was invented for them.") }
            layout = plan
            let measured = try StrokeLayoutRecognition.source(from: plan, engineVersion: version)
            layoutSource = measured
            candidates = try MathLayoutRecognition.candidates(from: measured)
            notes.append("Mathematical layout proposals combine actual subset transcripts and measured ink groups. They are unverified hypotheses and require correction before calculation.")
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw error }
            notes.append("Whole-drawing text and original strokes were retained, but optional stroke-layout analysis is unavailable: \(error.localizedDescription)")
        }
        if whole == nil { notes.append("The whole-drawing text query returned nil. Any available subset results remain independent candidates; they are not substituted into the primary transcript.") }
        try Task.checkCancellation()
        let wholeBounds = bounds(native.bounds)
        let finiteBounds = [wholeBounds.x, wholeBounds.y, wholeBounds.width, wholeBounds.height].allSatisfy(\.isFinite)
            && wholeBounds.width > 0 && wholeBounds.height > 0
        if !finiteBounds { notes.append("PencilKit returned no finite rendered bounds for the complete drawing; no replacement rectangle was invented.") }
        return RecognitionResult(text: text, lines: text.isEmpty ? [] : [RecognitionLine(text: text, bounds: finiteBounds ? wholeBounds : nil)],
            source: "pencilkit-strokes", engineVersion: version, languageHints: languages, notes: notes, sourceDrawing: source,
            layoutSource: layoutSource, layoutCandidates: candidates, strokeLayout: layout)
    }

    private static func bounds(_ rectangle: CGRect) -> RecognitionBounds {
        RecognitionBounds(x: Double(rectangle.minX), y: Double(rectangle.minY), width: Double(rectangle.width), height: Double(rectangle.height),
            unit: "points", origin: "topLeft")
    }
}
#endif
