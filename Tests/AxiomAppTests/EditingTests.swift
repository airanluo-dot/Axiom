#if os(macOS)
import Foundation
import AppKit
import Testing
@testable import AxiomApp
import AxiomDocument
import AxiomMath
import AxiomPlot

@Test func formulaPresentationPreservesTupleAndArithmeticMeaning() throws {
    let tuple = "(cos(t),sin(t))"
    #expect(FormulaTree.fromSource(tuple).source == tuple)
    let engine = MathEngine()
    for source in ["2+1/3", "1/2+3", "2^(3^2)", "(2^3)^2", "(2+3)/(7-1)", "sqrt((3+1)/4)"] {
        let serialized = FormulaTree.fromSource(source).source
        #expect(try engine.evaluate(source) == engine.evaluate(serialized))
    }
    let uneven = "[[1,2],[3]]"
    #expect(FormulaTree.fromSource(uneven).source == uneven)
}

@Test func insertingFormulaStructuresRetainsTheExistingOperand() {
    for kind in [FormulaTree.Kind.fraction, .power, .root, .matrix, .cases] {
        var tree = FormulaTree.atom("sin(x)+1")
        let focus = tree.wrap(id: tree.id, kind: kind)
        #expect(focus != nil)
        #expect(tree.source.contains("sin(x)+1"))
    }
}

@Test func noteTokensRoundtripUnicodeEscapesAndUnfinishedInput() {
    let cases = [
        "周长 $2*pi*r$，动态值 {{r}}；面积 $$pi*r^2$$。",
        "😀 微积分 $sqrt(x^2+1)$ 的结果是 {{1/3}}",
        #"金额 \$5，未完成公式 $x+"#,
        "前文\n$$[[1,2],[3,4]]$$\n后文",
        "普通 Markdown **粗体** 与 (x,y)"
    ]
    for source in cases {
        let runs = MathNoteMarkup.runs(source)
        #expect(runs.map(\.original).joined() == source)
        for run in runs {
            #expect((source as NSString).substring(with: run.range) == run.original)
        }
    }
    #expect(MathNoteMarkup.runs(#"金额 \$5"#).allSatisfy { $0.kind == nil })
    #expect(MathNoteMarkup.runs("`$x$` 与 ```\n{{a}}\n```").allSatisfy { $0.kind == nil })
}

@Test @MainActor func noteAttachmentCopyRetainsEditableSourceAndUTF16Selection() {
    let source = "😀 文本 $x^2$ 与 {{a}}"
    let storage = NSMutableAttributedString(string: "")
    for run in MathNoteMarkup.runs(source) {
        if let kind = run.kind {
            storage.append(NSAttributedString(attachment: MathNoteAttachment(original: run.original, expression: run.expression, kind: kind, image: nil)))
        } else { storage.append(NSAttributedString(string: run.original)) }
    }
    #expect(MathNoteTextView.serialize(storage) == source)
    let view = MathNoteTextView(frame: .zero)
    view.textStorage?.setAttributedString(storage)
    let formulaOffset = ("😀 文本 " as NSString).length
    let range = view.sourceRange(for: NSRange(location: formulaOffset, length: 1))
    #expect((source as NSString).substring(with: range) == "$x^2$")
    #expect(MathNoteTextView.serialize(storage.attributedSubstring(from: NSRange(location: formulaOffset, length: 1))) == "$x^2$")
}

@Test func metalCoordinateNormalizationPreservesGeometryAcrossLargeRanges() throws {
    let settings = WorkspaceSettings(xMin: 1e100, xMax: 1.1e100, yMin: -2e99, yMax: 2e99, zMin: -3e99, zMax: 3e99)
    let space = try PlotCoordinateSpace3D(settings: settings)
    let origin = try space.point(space.center)
    #expect(origin == Point3D(x: 0, y: 0, z: 0))
    let a = try space.point(Point3D(x: settings.xMin, y: 0, z: 0))
    let b = try space.point(Point3D(x: settings.xMax, y: 0, z: 0))
    #expect(abs((b.x - a.x) - (settings.xMax - settings.xMin) / space.span) < 1e-12)
    #expect(Float(a.x).isFinite && Float(b.x).isFinite)
    #expect(throws: (any Error).self) {
        try PlotCoordinateSpace3D(settings: WorkspaceSettings(xMin: 1, xMax: -1))
    }
}

@Test @MainActor func animationUndoRefreshKeepsEarlierEditsAndOneFinalRedo() {
    let manager = UndoManager()
    manager.groupsByEvent = false
    let history = NativeUndoProbe()
    manager.beginUndoGrouping()
    history.replace(WorkspaceDocument(title: "before animation"), manager: manager)
    manager.endUndoGrouping()
    var record: ContinuousUndoRegistration? = ContinuousUndoRegistration(original: history.value, name: "animation") { [weak history] old, _, manager in
        if let manager { history?.replace(old, manager: manager) }
    }
    for index in 1...3 {
        manager.beginUndoGrouping()
        record?.register(with: manager)
        history.value.title = "frame \(index)"
        manager.endUndoGrouping()
    }
    record = nil
    manager.undo()
    #expect(history.value.title == "before animation")
    manager.undo()
    #expect(history.value.title == "Untitled")
    manager.redo()
    #expect(history.value.title == "before animation")
    manager.redo()
    #expect(history.value.title == "frame 3")
}

@MainActor private final class NativeUndoProbe {
    var value = WorkspaceDocument()
    func replace(_ replacement: WorkspaceDocument, manager: UndoManager) {
        let previous = value
        manager.registerUndo(withTarget: self) { [weak manager] target in
            if let manager { target.replace(previous, manager: manager) }
        }
        value = replacement
    }
}

@Test @MainActor func capturedHandwritingPreservesUnmeasuredStylusValues() throws {
    let drawing = HandwritingModel()
    let start = Date(timeIntervalSince1970: 100)
    drawing.append(CGPoint(x: 12.5, y: 45.25), at: start)
    drawing.append(CGPoint(x: 15, y: 50), at: start.addingTimeInterval(0.5))
    drawing.finish()
    let source = try drawing.portableDrawing.validated()
    #expect(source.strokes.count == 1)
    #expect(source.strokes[0].createdAt == start)
    #expect(source.strokes[0].points.map(\.time) == [0, 0.5])
    #expect(source.strokes[0].points.allSatisfy { $0.force == nil && $0.altitude == nil && $0.azimuth == nil })
}
#endif
