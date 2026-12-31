import Foundation
import XCTest
import AxiomAutomation
import AxiomDocument
import AxiomMath
import AxiomPlot
import AxiomRecognition
@testable import AxiomApp

/// These exercise the native app's portable adapters, real document codec,
/// shared solver and plotting data. They do not simulate a successful OCR call.
final class NativeStudentPlotWorkflowTests: XCTestCase {
    private let parabola = "y=(x²−4)/2"
    private let line = "y=x+2"

    func testTypedConversionAndSecondGraphAutomaticallyFindBothCrossingsAfterReopen() throws {
        var document = WorkspaceDocument(settings: .init(xMin: -3, xMax: 5, yMin: -3, yMax: 12, notebookColumns: 2))
        var typed = NativeFormulaDestination.expression.block(source: parabola, column: 1, in: document)
        typed.title = "抛物线"
        typed.style.lineWidth = 3.5
        typed.style.opacity = 0.85
        let graph = try XCTUnwrap(NativePlotWorkflow.converted(typed))
        var expected = typed
        expected.kind = .plot2D
        XCTAssertEqual(graph, expected)
        XCTAssertEqual(try MathEngine().parse(FormulaTree.fromSource(graph.source).source), try MathEngine().parse(parabola))
        document.blocks.append(graph)
        let second = NativeFormulaDestination.plot2D.block(source: line, column: 0, in: document)
        XCTAssertNotEqual(second.style.color, graph.style.color)
        document.blocks.append(second)
        XCTAssertEqual(document.blocks.map(\.source), [parabola, line])
        XCTAssertTrue(NativePlotWorkflow.opensInPlotView(document))
        XCTAssertTrue(try NativePlotWorkflow.preview(parabola, in: document).contains("65"))
        let before = try samples(in: document)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("交点.axiom")
        let saved = try DocumentStore().save(document, to: file)
        let contents = try Data(contentsOf: file)
        let reopened = try DocumentStore().load(from: file)
        XCTAssertEqual(reopened, saved)
        XCTAssertEqual(reopened.blocks, document.blocks)
        XCTAssertEqual(try samples(in: reopened), before)
        XCTAssertEqual(try Data(contentsOf: file), contents)
        let restoredID = try XCTUnwrap(NativePlotWorkflow.restoredSelection(nil, in: reopened))
        XCTAssertEqual(restoredID, graph.id)
        for (selectedID, comparison) in [(restoredID, line), (second.id, parabola)] {
            let result = try NativePlotWorkflow.analysis(for: selectedID, in: reopened)
            XCTAssertEqual(result.searchInterval, [-3, 5])
            XCTAssertEqual(result.comparisons.map(\.expression), [comparison])
            let other = try XCTUnwrap(result.comparisons.first)
            XCTAssertNil(other.diagnostic)
            XCTAssertEqual(other.solution?.status, .finite)
            XCTAssertEqual(other.solution?.isComplete, true)
            let ordered = other.points.sorted { $0.x < $1.x }
            XCTAssertEqual(ordered.map(\.exactX), ["-2", "4"])
            XCTAssertEqual(ordered.map(\.exactY), ["0", "6"])
            for point in ordered {
                XCTAssertEqual(point.kind, .intersection)
                XCTAssertTrue(point.isProven)
                XCTAssertFalse(point.locationIsApproximate)
                XCTAssertEqual((point.x * point.x - 4) / 2, point.y)
                XCTAssertEqual(point.x + 2, point.y)
                for curve in before { XCTAssertTrue(curve.contains(Point2D(x: point.x, y: point.y))) }
            }
        }
    }

    func testShortcutGraphSelectionReportsTheSameIDsAndPoints() throws {
        let hidden = MathBlock(kind: .plot2D, source: "y=3", enabled: false)
        let first = MathBlock(kind: .plot2D, source: parabola)
        let second = MathBlock(kind: .plot2D, source: line)
        let document = WorkspaceDocument(blocks: [hidden, first, MathBlock(kind: .note), second])
        let result = try NativePlotWorkflow.graphAnalysisJSON(2, in: document)
        let report = try JSONDecoder().decode(FunctionFeatureAnalysis.self, from: Data(result.utf8))
        XCTAssertEqual(report.selection?.blockID, second.id)
        XCTAssertEqual(report.selection?.comparisonIDs, [first.id])
        XCTAssertEqual(report.comparisons.first?.points.map(\.exactX), ["-2", "4"])
        for invalid in [Int.min, 0, 3, Int.max] {
            XCTAssertThrowsError(try NativePlotWorkflow.graphAnalysisJSON(invalid, in: document))
        }
    }

    private func samples(in document: WorkspaceDocument) throws -> [[Point2D]] {
        let settings = document.settings
        let bounds = PlotBounds2D(xMin: settings.xMin, xMax: settings.xMax, yMin: settings.yMin, yMax: settings.yMax)
        return try document.blocks.enumerated().map { index, block in
            let series = try WorkspacePlotter.curveSeries2D(source: block.source, document: document, bounds: bounds, samples: 64)
            let visible = try NativePlotSeriesColors.curve2D(series, style: block.style, document: document)
            XCTAssertEqual(visible.visibleMembers.count, 1)
            let member = try XCTUnwrap(visible.visibleMembers.first)
            let drawing = try NativePlotColors.drawing2D(member.geometry, colors: member.colors, bounds: bounds)
            XCTAssertEqual(drawing.groups.count, 1)
            let edges = try XCTUnwrap(drawing.groups.first)
            let points = [try XCTUnwrap(edges.first?.start)] + edges.map(\.end)
            XCTAssertEqual(points.count, 65)
            XCTAssertEqual(points, member.geometry.segments.flatMap { $0 })
            for point in points {
                let x = point.x
                XCTAssertEqual(point.y, index == 0 ? (x * x - 4) / 2 : x + 2)
            }
            return points
        }
    }

    func testRoleTransferPreservesAssignmentsAndDoesNotRepurposeOtherBlocks() throws {
        for source in ["a=2", "f(t)=t+1", "y==x", "y = =x", "x!=1", "x =", "z=x+y", "  \n ",
                       "Y~a*X+b", "Y∼a*X+b", #"Y\sim a*X+b"#] {
            XCTAssertNil(NativePlotWorkflow.converted(MathBlock(source: source)), source)
        }
        let assigned = MathBlock(source: "y=2/3", isValueDefinition: true)
        XCTAssertNil(NativePlotWorkflow.converted(assigned))
        let model = WorkspaceDocument(blocks: [assigned])
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(model).0.evaluate("y").description, "2/3")
        XCTAssertThrowsError(try NativePlotWorkflow.analysis(for: assigned.id, in: model))
        XCTAssertNil(NativePlotWorkflow.converted(MathBlock(source: line, enabled: false)))
        XCTAssertNil(NativePlotWorkflow.converted(MathBlock(kind: .note, source: line)))
        for source in [line, "x=2", "r=cos(theta)", "x²+y²=1", "y≤x", "x²−4", #"y=\frac{x^2-4}{2}"#] {
            XCTAssertEqual(NativePlotWorkflow.converted(MathBlock(source: source))?.source, source)
        }
    }

    func testReviewTracksAdoptedLayoutSeparatelyFromPrimaryTextAndCalculatedCorrection() throws {
        // Exercise the actual spatial proposer using deterministic geometry.
        // This is independent of text or image recognition accuracy.
        let observations = [RecognitionLine(text: "x"), .init(text: "3")]
        let tokens = [
            RecognitionLayoutToken(id: "base", text: "x", observationIndex: 0, rangeLocation: 0, rangeLength: 1,
                bounds: .init(x: 0.2, y: 0.4, width: 0.08, height: 0.12, unit: "normalized", origin: "bottomLeft")),
            RecognitionLayoutToken(id: "power", text: "3", observationIndex: 1, rangeLocation: 0, rangeLength: 1,
                bounds: .init(x: 0.29, y: 0.52, width: 0.04, height: 0.06, unit: "normalized", origin: "bottomLeft"))
        ]
        let layout = RecognitionLayoutSource(engineVersion: "review-state-test", recognitionLevel: "geometry-test",
                                             observations: observations, tokens: tokens)
        let candidates = try MathLayoutRecognition.candidates(from: layout)
        let candidate = try XCTUnwrap(candidates.first { $0.kind == "superscript" })
        let result = RecognitionResult(text: "x3", lines: observations, source: "review-state-test",
                                       engineVersion: "review-state-test", languageHints: [],
                                       layoutSource: layout, layoutCandidates: candidates)
        let record = try XCTUnwrap(NativeRecognitionCorrection(recognition: result, proposal: .layoutCandidate(id: candidate.id),
                                                                correctedSource: "x²", destination: .plot2D))
        let decoded = try JSONDecoder().decode(NativeRecognitionCorrection.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(decoded.recognition.text, "x3")
        XCTAssertEqual(decoded.proposal, .layoutCandidate(id: candidate.id))
        XCTAssertEqual(decoded.proposalText, candidate.expression)
        XCTAssertEqual(decoded.recognition.layoutCandidates, candidates)
        let original = try XCTUnwrap(decoded.proposalText)
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluateReal(original, variables: ["x": 2]), 8)
        XCTAssertEqual(try engine.evaluateReal(decoded.correctedSource, variables: ["x": 2]), 4)
    }

    func testAutomaticSelectionRespectsVisibilityOriginalDomainAndDocumentRange() throws {
        let note = MathBlock(kind: .note, source: "y=500")
        let disabled = MathBlock(kind: .plot2D, source: "y=x+1", enabled: false)
        let empty = MathBlock(kind: .plot2D, source: " ")
        let rational = MathBlock(kind: .plot2D, source: "y=(x^2-1)/(x-1)")
        let constant = MathBlock(kind: .plot2D, source: "y=2")
        let alternative = MathBlock(kind: .plot2D, source: "y=5")
        let document = WorkspaceDocument(blocks: [note, disabled, empty, rational, constant, alternative],
                                         settings: .init(xMin: -2, xMax: 2))
        XCTAssertFalse(NativePlotWorkflow.opensInPlotView(document))
        XCTAssertEqual(NativePlotWorkflow.restoredSelection(nil, in: document), rational.id)
        XCTAssertEqual(NativePlotWorkflow.restoredSelection(note.id, in: document), note.id)
        XCTAssertEqual(NativePlotWorkflow.restoredSelection(UUID(), in: document), rational.id)
        XCTAssertThrowsError(try NativePlotWorkflow.analysis(for: disabled.id, in: document))
        let result = try NativePlotWorkflow.analysis(for: rational.id, in: document)
        XCTAssertEqual(result.comparisons.map(\.expression), [constant.source, alternative.source])
        XCTAssertEqual(result.rational?.holes.first?.exactX, "1")
        for other in result.comparisons {
            XCTAssertEqual(other.solution?.status, EquationSolution.Status.none)
            XCTAssertEqual(other.solution?.isComplete, true)
            XCTAssertTrue(other.points.isEmpty)
        }
    }

    func testReviewRecordRetainsExactSourceAndOnlyInsertsCorrectedText() throws {
        // Test the editable review state only. No image was sent to a model.
        let result = RecognitionResult(text: "y=x+7", lines: [.init(text: "y=x+7", alternatives: ["y=x+1"])],
                                       source: "review-state-test", engineVersion: "review-state-test", languageHints: [])
        let selection = NativeRecognitionProposal.alternative(line: 0, index: 0)
        let record = try XCTUnwrap(NativeRecognitionCorrection(recognition: result, proposal: selection,
                                                                correctedSource: line, destination: .plot2D))
        let decoded = try JSONDecoder().decode(NativeRecognitionCorrection.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(decoded.recognition, result)
        XCTAssertEqual(decoded.proposal, selection)
        XCTAssertEqual(decoded.proposalText, "y=x+1")
        XCTAssertEqual(decoded.correctedSource, line)
        let graph = decoded.destination.block(source: decoded.correctedSource, column: 0, in: .init())
        let saved = try DocumentCodec.encode(WorkspaceDocument(blocks: [graph]))
        XCTAssertEqual(try DocumentCodec.decode(saved).blocks.first?.source, line)
        XCTAssertEqual(graph.kind, .plot2D)
        let text = String(decoding: saved, as: UTF8.self)
        XCTAssertFalse(text.contains(result.text))
        XCTAssertFalse(text.contains(result.engineVersion))
        XCTAssertNil(NativeRecognitionCorrection(recognition: result, proposal: .line(index: 1),
                                                 correctedSource: line, destination: .expression))
        XCTAssertNil(NativeRecognitionCorrection(recognition: result, proposal: nil,
                                                 correctedSource: " ", destination: .expression))
    }

    func testMissingHandwritingTextDoesNotInventAProposalForManualCorrection() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Docs/ValidationCases/HandwritingFraction.strokes.json"))
        let original = try JSONDecoder().decode(StrokeDrawing.self, from: data).validated()
        let result = RecognitionResult(text: "", lines: [], source: "review-state-test",
                                       engineVersion: "review-state-test", languageHints: [], sourceDrawing: original)
        XCTAssertNil(NativeRecognitionProposal.wholeResult.text(in: result))
        XCTAssertNil(NativeRecognitionProposal.layoutCandidate(id: "absent").text(in: result))
        XCTAssertNil(NativeRecognitionProposal.strokeGroup(id: "absent").text(in: result))
        let record = try XCTUnwrap(NativeRecognitionCorrection(recognition: result, proposal: nil,
                                                                correctedSource: "3/4", destination: .expression))
        let decoded = try JSONDecoder().decode(NativeRecognitionCorrection.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(decoded.recognition.sourceDrawing, original)
        XCTAssertTrue(decoded.recognition.text.isEmpty)
        XCTAssertNil(decoded.proposal)
        XCTAssertNil(decoded.proposalText)
        XCTAssertEqual(decoded.correctedSource, "3/4")
    }
}
