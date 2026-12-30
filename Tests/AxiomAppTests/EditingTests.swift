#if os(macOS)
import Foundation
import AppKit
import Testing
@testable import AxiomApp
import AxiomDocument
import AxiomMath
import AxiomPlot
import AxiomAutomation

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
    let nestedList = "[[1,2],[3,4]]"
    #expect(FormulaTree.fromSource(nestedList).kind == .atom)
    #expect(FormulaTree.fromSource(nestedList).source == nestedList)
    let matrixSource = "matrix([[1/3,2],[3,4]])"
    let matrixTree = FormulaTree.fromSource(matrixSource)
    #expect(matrixTree.kind == .matrix)
    #expect(try engine.evaluate(matrixTree.source) == engine.evaluate(matrixSource))
}

@Test func insertingFormulaStructuresRetainsTheExistingOperand() {
    for kind in [FormulaTree.Kind.fraction, .power, .root, .matrix, .cases] {
        var tree = FormulaTree.atom("sin(x)+1")
        let focus = tree.wrap(id: tree.id, kind: kind)
        #expect(focus != nil)
        #expect(tree.source.contains("sin(x)+1"))
    }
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

@Test func completeWorkspaceImportsCannotLoseDefinitionsThroughContentInsertion() throws {
    let document = WorkspaceDocument(title: "Degrees", blocks: [MathBlock(kind: .expression, source: "sin(a)")],
                                     variables: ["a": 90], settings: WorkspaceSettings(angleMode: "degrees", precision: 50))
    #expect(throws: (any Error).self) { try NativeWorkspaceImport.insertingContent(document, into: WorkspaceDocument(), column: 0) }
    let table = WorkspaceDocument(blocks: [MathBlock(kind: .table, table: TableData(columns: ["x", "y"], rows: [["1", "2"]]))])
    var destination = WorkspaceDocument(variables: ["a": 2], settings: WorkspaceSettings(angleMode: "degrees", precision: 30, notebookColumns: 2))
    destination.mode = .professional
    let inserted = try NativeWorkspaceImport.insertingContent(table, into: destination, column: 1)
    #expect(inserted.variables == destination.variables && inserted.settings == destination.settings && inserted.mode == destination.mode)
    #expect(inserted.blocks[0].table == table.blocks[0].table)
    #expect(inserted.blocks[0].id != table.blocks[0].id && inserted.blocks[0].column == 1)
    #expect(try NativeWorkspaceImport.kind(for: URL(fileURLWithPath: "/tmp/example.md")) == .convertedDocument)
    #expect(try NativeWorkspaceImport.kind(for: URL(fileURLWithPath: "/tmp/example.json")) == .nativeDocument)
}

@Test func deletingTableColumnsCannotSilentlyRetargetTheSavedChart() throws {
    let original = TableData(columns: ["label", "x", "y"], rows: [["A", "1", "2"]], chart: StatisticalChartConfiguration(kind: .dotplot, column: 2, binWidth: 0.5))
    let shifted = try NativeTableEdits.removingColumn(0, from: original)
    #expect(shifted.chart?.column == 1 && shifted.chart?.binWidth == 0.5)
    #expect(shifted.columns == ["x", "y"] && shifted.rows == [["1", "2"]])
    #expect(original.chart?.column == 2 && original.columns.count == 3)
    let removed = try NativeTableEdits.removingColumn(1, from: shifted)
    #expect(removed.chart == nil)
    let empty = try NativeTableEdits.removingColumn(0, from: removed)
    #expect(empty.columns.isEmpty && empty.rows == [[]])
    let restored = NativeTableEdits.addingRow(to: empty)
    #expect(restored.columns == ["x", "y"] && restored.rows == [["", ""], ["", ""]])
}

@Test func replacingTablePreservesOnlyAnUnambiguousNamedChartColumn() {
    let original = TableData(columns: ["x", "y"], rows: [["1", "2"]], chart: StatisticalChartConfiguration(kind: .boxplot, column: 1))
    let reordered = TableData(columns: ["y", "x"], rows: [["4", "3"]])
    let replacement = NativeTableEdits.replacing(reordered, preservingChartFrom: original)
    #expect(replacement.chart?.column == 0 && replacement.chart?.kind == .boxplot)
    #expect(replacement.rows == reordered.rows)
    let ambiguous = TableData(columns: ["y", "y"], rows: [["4", "5"]])
    #expect(NativeTableEdits.replacing(ambiguous, preservingChartFrom: original).chart == nil)
    let removed = TableData(columns: ["z"], rows: [["6"]])
    #expect(NativeTableEdits.replacing(removed, preservingChartFrom: original).chart == nil)
}

@Test func systemODEParametersAreNeverOverwrittenByTheScalarEditorDraft() throws {
    let input: [String: JSONValue] = ["expressions": .array([.string("v"), .string("-u")]), "stateNames": .array([.string("u"), .string("v")]),
        "initialState": .array([.number(1), .number(0)]), "upper": .number(10)]
    let output = try NativeMathToolRequests.odeArguments(input, scalarSource: "stale scalar expression", systemSelected: false)
    #expect(output == input && output["expression"] == nil)
    var conflict = input
    conflict["expression"] = .string("y")
    #expect(throws: (any Error).self) { try NativeMathToolRequests.odeArguments(conflict, scalarSource: "x", systemSelected: true) }
    #expect(throws: (any Error).self) { try NativeMathToolRequests.odeArguments([:], scalarSource: "x", systemSelected: true) }
    #expect(try NativeMathToolRequests.odeArguments(["y0": .number(1)], scalarSource: "x+y", systemSelected: false)["expression"] == .string("x+y"))
}
#endif
