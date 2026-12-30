#if os(macOS)
import AppKit
import Testing
import AxiomMath
@testable import AxiomApp

@Test @MainActor func nativeMathMLPasteUsesTheSelectedRangeAndOneUndoTransaction() throws {
    let view = NativeFormulaTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 100))
    view.configure(fontSize: 22)
    view.applyModelText("2+x+4")
    view.setSelectedRange(NSRange(location: 2, length: 1))
    let history = FormulaDraftHistory()
    history.manager.groupsByEvent = false
    view.sharedUndoManager = history.manager
    var model = view.string
    var tree = FormulaTree.atom(model)
    let atomID = tree.id
    history.configure(value: model) { model = $0 }
    var pasteCount = 0
    view.onPasteFormula = { text, format, range in
        #expect(history.manager.isUndoRegistrationEnabled)
        do {
            let source = try FormulaClipboard.importedSource(text, format: format)
            _ = try tree.insert(.fromSource(source), at: FormulaTextSelection(id: atomID, range: range))
            history.replace(with: tree.source)
            pasteCount += 1
        } catch { Issue.record("Unexpected paste error: \(error)") }
        return true
    }
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally(); history.finish() }
    let xml = "<math><mfrac><mn>1</mn><mn>3</mn></mfrac></math>"
    let mathMLType = try #require(FormulaClipboard.mathMLTypes.first)
    pasteboard.setString(xml, forType: mathMLType)
    history.manager.beginUndoGrouping()
    #expect(view.readSelection(from: pasteboard, type: mathMLType))
    history.manager.endUndoGrouping()
    #expect(pasteCount == 1)
    #expect(tree.children[1].kind == .fraction)
    #expect(try MathEngine().evaluate(model).description == "19/3")
    history.manager.undo()
    #expect(model == "2+x+4" && !history.manager.canUndo)
    history.manager.redo()
    #expect(try MathEngine().evaluate(model).description == "19/3")
}

@Test @MainActor func nativeBoundarySelectionReplacesAnEntireFractionAfterIMECommit() throws {
    let probe = NativeStructuralInputProbe(source: "x/2")
    defer { probe.finish() }
    probe.view.setSelectedRange(NSRange(location: 1, length: 0))
    probe.view.doCommand(by: NSSelectorFromString("moveRightAndModifySelection:"))
    #expect(probe.keyboard.selectedStructureID == probe.originalStructureID)
    #expect(probe.view.structuralSelectionActive)
    let current = NSRange(location: NSNotFound, length: 0)
    probe.view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: current)
    #expect(probe.view.hasMarkedText())
    #expect(probe.source == probe.originalSource && !probe.history.manager.canUndo)
    probe.view.setMarkedText("你", selectedRange: NSRange(location: 1, length: 0), replacementRange: current)
    probe.history.manager.beginUndoGrouping()
    probe.view.insertText("你", replacementRange: current)
    probe.history.manager.endUndoGrouping()
    #expect(probe.source == "你")
    #expect(!probe.view.hasMarkedText() && probe.keyboard.selectedStructureID == nil)
    #expect(probe.commitCount == 1)
    probe.history.manager.undo()
    #expect(probe.source == probe.originalSource && !probe.history.manager.canUndo)
    probe.history.manager.redo()
    #expect(probe.source == "你")
}

@Test @MainActor func nativeSameTextStillReplacesTheSelectedStructureAndDeletionIsUndoable() {
    let probe = NativeStructuralInputProbe(source: "x/2")
    defer { probe.finish() }
    #expect(probe.keyboard.selectStructure(probe.originalStructureID, from: probe.atomID))
    probe.history.manager.beginUndoGrouping()
    probe.view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    probe.history.manager.endUndoGrouping()
    #expect(probe.source == "x" && probe.commitCount == 1)
    probe.history.manager.undo()
    #expect(probe.source == probe.originalSource)

    let deletion = NativeStructuralInputProbe(source: "x/2")
    defer { deletion.finish() }
    #expect(deletion.keyboard.selectStructure(deletion.originalStructureID, from: deletion.atomID))
    deletion.history.manager.beginUndoGrouping()
    deletion.view.doCommand(by: NSSelectorFromString("deleteBackward:"))
    deletion.history.manager.endUndoGrouping()
    #expect(deletion.source.isEmpty && deletion.commitCount == 1)
    #expect(deletion.history.manager.isUndoRegistrationEnabled)
    deletion.history.manager.undo()
    #expect(deletion.source == deletion.originalSource && !deletion.history.manager.canUndo)
}

@Test @MainActor func nativeTemplateShortcutOnlyTargetsTheActiveFormulaField() throws {
    _ = NSApplication.shared
    let view = NativeFormulaTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 90))
    view.configure(fontSize: 22)
    view.applyModelText("x")
    let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    defer { window.close() }
    var templates: [FormulaTree.Kind] = []
    view.onTemplate = { templates.append($0) }
    let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .option],
                                            timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                            characters: "f", charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3))
    _ = window.makeFirstResponder(view)
    #expect(view.performKeyEquivalent(with: event))
    #expect(templates == [.fraction])
    view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
    _ = view.performKeyEquivalent(with: event)
    #expect(templates == [.fraction])
    #expect(view.hasMarkedText())
    view.unmarkText()
}

@Test @MainActor func inactiveFieldRepaintsCannotMoveTheFormulaInsertionPoint() {
    let first = FormulaTree.atom("alpha"), second = FormulaTree.atom("beta")
    let tree = FormulaTree(kind: .row, children: [first, second])
    let keyboard = FormulaKeyboardController()
    keyboard.configure(tree)
    let a = NativeFormulaTextView(frame: .zero), b = NativeFormulaTextView(frame: .zero)
    a.configure(fontSize: 22); b.configure(fontSize: 22)
    a.applyModelText(first.text); b.applyModelText(second.text)
    keyboard.register(a, id: first.id); keyboard.register(b, id: second.id)
    keyboard.becameFocused(first.id)
    a.setSelectedRange(NSRange(location: 2, length: 2))
    keyboard.recordSelection(id: first.id, range: a.selectedRange())
    keyboard.focusedID = nil // A menu temporarily takes focus.
    keyboard.recordSelection(id: second.id, range: NSRange(location: 0, length: 0))
    #expect(keyboard.currentSelection == FormulaTextSelection(id: first.id, range: NSRange(location: 2, length: 2)))
}

@MainActor private final class NativeStructuralInputProbe {
    var tree: FormulaTree
    let keyboard = FormulaKeyboardController()
    let history = FormulaDraftHistory()
    let view: NativeFormulaTextView
    let originalStructureID: UUID
    let atomID: UUID
    let originalSource: String
    var source: String
    var commitCount = 0
    private let delegate = FormulaFieldDelegate()

    init(source: String) {
        let structure = FormulaTree.fromSource(source)
        tree = structure.withInsertionEdges
        originalStructureID = structure.id
        originalSource = tree.source
        self.source = tree.source
        atomID = structure.firstAtomID!
        view = NativeFormulaTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 90))
        view.configure(fontSize: 22)
        view.sharedUndoManager = history.manager
        view.delegate = delegate
        view.applyModelText(structure.node(id: atomID)!.text)
        history.manager.groupsByEvent = false
        history.configure(value: self.source) { [weak self] value in self?.source = value }
        keyboard.configure(tree)
        keyboard.register(view, id: atomID)
        keyboard.becameFocused(atomID)
        keyboard.insertContent = { [weak self] replacement, selection, selected in
            guard let self else { return }
            #expect(self.history.manager.isUndoRegistrationEnabled)
            do {
                _ = try self.tree.insert(replacement, at: selection, replacing: selected)
                self.keyboard.clearStructuralSelection()
                self.keyboard.configure(self.tree)
                self.history.replace(with: self.tree.source)
                self.commitCount += 1
            } catch { Issue.record("Unexpected structural edit: \(error)") }
        }
        view.onCommittedText = { [weak self] text in
            guard let self else { return }
            #expect(self.keyboard.replaceSelectedStructure(with: text, from: self.atomID))
        }
        view.onComposition = { [weak self] value in guard let self else { return }; self.keyboard.setComposing(value, id: self.atomID) }
        view.onExtendSelection = { [weak self] direction in guard let self else { return false }; return self.keyboard.extendSelection(from: self.atomID, direction: direction) }
        view.onSelectionChanged = { [weak self] range in guard let self else { return }; self.keyboard.recordSelection(id: self.atomID, range: range) }
        view.onDeleteStructure = { [weak self] in self?.keyboard.deleteSelectedStructure() ?? false }
    }

    func finish() {
        history.finish()
        view.onCommittedText = nil; view.onComposition = nil; view.onExtendSelection = nil
        view.onDeleteStructure = nil; view.onSelectionChanged = nil
        keyboard.insertContent = nil
    }
}
#endif
