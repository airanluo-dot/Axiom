import Foundation
import Testing
import AxiomRecognition
import AxiomMath

private func geometryStroke(_ coordinates: [(Double, Double)]) -> RecognitionStroke {
    RecognitionStroke(points: coordinates.enumerated().map { RecognitionPoint(x: $0.element.0, y: $0.element.1, time: Double($0.offset) * 0.01) })
}

/// Synthetic rectangles exercise only the grouping algorithm. Real rendered
/// bounds and genuine PK transcripts are exercised by NativeStrokeRecognitionTests.
private func geometryBounds(_ drawing: StrokeDrawing) -> [UUID: RecognitionBounds] {
    Dictionary(uniqueKeysWithValues: drawing.strokes.map { stroke in
        let x = stroke.points.map(\.x).min()! - 1.25, y = stroke.points.map(\.y).min()! - 1.25
        let width = stroke.points.map(\.x).max()! - x + 1.25, height = stroke.points.map(\.y).max()! - y + 1.25
        return (stroke.id, RecognitionBounds(x: x, y: y, width: width, height: height, unit: "points", origin: "topLeft"))
    })
}

@Test func strokeGroupingUsesInkPathsRatherThanOverlappingCharacterRectangles() throws {
    let root = geometryStroke([(10, 35), (14, 32), (20, 44), (28, 8), (75, 8)])
    let inside = geometryStroke([(45, 20), (60, 37)])
    let drawing = StrokeDrawing(strokes: [root, inside])
    let plan = try StrokeLayoutRecognition.plan(drawing: drawing, renderedBounds: geometryBounds(drawing))
    #expect(plan.groups.count == 2)
    #expect(plan.groups.allSatisfy { !$0.recognitionAttempted && $0.text == nil })
    #expect(plan.coordinateFrame.width == plan.coordinateFrame.height)
    #expect(Set(plan.groups.flatMap(\.strokeIDs)) == Set(drawing.strokes.map(\.id)))
    #expect(plan.wholeTextReturned == nil)
}

@Test func intersectingPenStrokesFormOneGroupWithoutLosingOriginalIDs() throws {
    let first = geometryStroke([(10, 10), (32, 38)]), second = geometryStroke([(32, 10), (10, 38)])
    let separate = geometryStroke([(60, 10), (60, 38)])
    let drawing = StrokeDrawing(strokes: [first, second, separate]), original = drawing
    let plan = try StrokeLayoutRecognition.plan(drawing: drawing, renderedBounds: geometryBounds(drawing))
    #expect(plan.groups.count == 2)
    #expect(plan.groups[0].strokeIDs == [first.id, second.id])
    #expect(drawing == original)
    #expect(plan.groups[0].bounds.width == 24.5 && plan.groups[0].bounds.height == 30.5)
}

@Test func subsetTranscriptsKeepWholeGroupBoundsAndExactUTF16Ranges() throws {
    let drawing = StrokeDrawing(strokes: [geometryStroke([(10, 10), (30, 40)]), geometryStroke([(70, 10), (90, 40)])])
    var plan = try StrokeLayoutRecognition.plan(drawing: drawing, renderedBounds: geometryBounds(drawing))
    plan.groups[0].recognitionAttempted = true
    plan.groups[0].text = " 12 "
    plan.groups[1].recognitionAttempted = true
    plan.groups[1].text = nil
    let source = try StrokeLayoutRecognition.source(from: plan, engineVersion: "geometry-test-fixture")
    #expect(source.tokens.count == 1)
    #expect(source.tokens[0].text == "12" && source.tokens[0].rangeLocation == 1 && source.tokens[0].rangeLength == 2)
    #expect(source.tokens[0].sourceStrokeIDs == [drawing.strokes[0].id])
    #expect(source.observations[0].text == " 12 " && source.observations[0].confidence == nil)
    #expect(source.coordinateFrame == plan.coordinateFrame)
    #expect(source.tokens[0].bounds.width == plan.groups[0].bounds.width / plan.coordinateFrame.width)
    _ = try MathLayoutRecognition.candidates(from: source)
    var invented = source
    invented.tokens[0].sourceStrokeIDs = [UUID()]
    #expect(throws: (any Error).self) { try MathLayoutRecognition.candidates(from: invented) }
    let encoded = try JSONEncoder().encode(plan)
    #expect(try JSONDecoder().decode(HandwritingRecognitionLayout.self, from: encoded) == plan)
}

@Test func missingStrokeGeometryAndReusedGroupsCannotSupplyLayoutEvidence() throws {
    let drawing = StrokeDrawing(strokes: [geometryStroke([(10, 10), (20, 40)])])
    #expect(throws: (any Error).self) { try StrokeLayoutRecognition.plan(drawing: drawing, renderedBounds: [:]) }
    var plan = try StrokeLayoutRecognition.plan(drawing: drawing, renderedBounds: geometryBounds(drawing))
    plan.groups.append(plan.groups[0])
    #expect(throws: (any Error).self) { try StrokeLayoutRecognition.source(from: plan, engineVersion: "geometry-test-fixture") }
}

@Test func strokeLayoutRetainsUnqueriedAndUnrecognizedGroupsWithoutMakingUpGlyphs() throws {
    let drawing = StrokeDrawing(strokes: [geometryStroke([(10, 10), (20, 40)]), geometryStroke([(50, 10), (60, 40)])])
    var plan = try StrokeLayoutRecognition.plan(drawing: drawing, renderedBounds: geometryBounds(drawing))
    plan.wholeTextReturned = false
    plan.groups[0].recognitionAttempted = true
    let source = try StrokeLayoutRecognition.source(from: plan, engineVersion: "geometry-test-fixture")
    #expect(source.tokens.isEmpty && source.observations.isEmpty)
    #expect(source.notes.contains { $0.contains("2 groups") })
    #expect(plan.groups[0].recognitionAttempted && !plan.groups[1].recognitionAttempted)
    #expect(try MathLayoutRecognition.candidates(from: source).isEmpty)
}

@Test func cancelledStrokeGroupingCannotStartAQuadraticGeometryPass() async throws {
    let drawing = StrokeDrawing(strokes: [geometryStroke([(10, 10), (20, 40)])])
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try StrokeLayoutRecognition.plan(drawing: drawing, renderedBounds: geometryBounds(drawing))
    }
    do {
        _ = try await task.value
        Issue.record("Cancelled stroke grouping returned a plan")
    } catch is CancellationError { }
}
