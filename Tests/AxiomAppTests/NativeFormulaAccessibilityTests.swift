#if os(macOS)
import AppKit
import Testing
@testable import AxiomApp

@Test @MainActor func nativeStructureSelectionExposesWholeScopeWithoutInventingTextRanges() throws {
    for (source, kind, atom) in [("1/2", "分数", "1"), ("sqrt(9)", "平方根", "9")] {
        let probe = FormulaAccessibilityProbe(source: source)
        defer { probe.finish() }
        let value = try #require(probe.view.accessibilityValue() as? String)
        #expect(value == atom)
        #expect(probe.view.accessibilitySelectedTextRange() == NSRange(location: 0, length: 0))
        #expect(probe.action(named: "选择所在结构")?.handler?() == true)
        #expect(probe.keyboard.selectedStructureID == probe.structureID)
        #expect(probe.view.accessibilitySelectedText() == atom)
        #expect(probe.view.accessibilitySelectedTextRange() == NSRange(location: 0, length: atom.utf16.count))
        #expect((probe.view.accessibilityValue() as? String) == value)
        let help = try #require(probe.view.accessibilityHelp())
        #expect(help.contains("整个" + kind))
        #expect(help.contains(probe.originalSource))
        #expect(probe.action(named: "复制整个" + kind) != nil)
        #expect(probe.action(named: "删除整个" + kind) != nil)
        #expect(probe.action(named: "朗读所选整个" + kind)?.handler?() == true)
        #expect(probe.source == probe.originalSource && !probe.history.manager.canUndo)

        #expect(probe.action(named: "取消结构选择")?.handler?() == true)
        #expect(probe.keyboard.selectedStructureID == nil)
        #expect(probe.view.accessibilitySelectedTextRange() == NSRange(location: atom.utf16.count, length: 0))
        #expect(probe.action(named: "删除整个" + kind) == nil)
        // An ordinary atomic text selection can have the same one-character
        // AXSelectedText. It must not advertise whole-structure operations.
        probe.view.setSelectedRange(NSRange(location: 0, length: atom.utf16.count))
        #expect(probe.view.accessibilitySelectedText() == atom)
        #expect(probe.keyboard.selectedStructureID == nil)
        #expect(probe.view.accessibilityHelp()?.contains("已选择的整个") == false)
        #expect(probe.action(named: "删除整个" + kind) == nil)
    }
}

@Test @MainActor func nativeStructureAccessibilityActionsCopyDeleteAndUndoTheSameTarget() throws {
    let probe = FormulaAccessibilityProbe(source: "1/2")
    defer { probe.finish() }
    #expect(probe.action(named: "选择所在结构")?.handler?() == true)
    let delete = try #require(probe.action(named: "删除整个分数"))
    let pasteboard = NSPasteboard.general
    let previous = (pasteboard.pasteboardItems ?? []).map { original in
        let copy = NSPasteboardItem()
        for type in original.types { if let data = original.data(forType: type) { copy.setData(data, forType: type) } }
        return copy
    }
    defer {
        pasteboard.clearContents()
        if !previous.isEmpty { pasteboard.writeObjects(previous) }
    }
    #expect(probe.action(named: "复制整个分数")?.handler?() == true)
    #expect(pasteboard.string(forType: .string) == probe.originalSource)
    #expect(probe.view.accessibilitySelectedText() == "1")
    #expect(!probe.history.manager.canUndo && probe.commitCount == 0)
    probe.history.manager.beginUndoGrouping()
    #expect(delete.handler?() == true)
    probe.history.manager.endUndoGrouping()
    #expect(probe.source.isEmpty && probe.commitCount == 1)
    #expect(probe.keyboard.selectedStructureID == nil)
    #expect(delete.handler?() == false, "A retained action cannot delete a later selection")
    probe.history.manager.undo()
    #expect(probe.source == probe.originalSource && !probe.history.manager.canUndo)
    probe.history.manager.redo()
    #expect(probe.source.isEmpty)
}

@Test @MainActor func nativeStructureAccessibilitySuspendsActionsDuringIMEAndKeepsOneCommit() throws {
    let probe = FormulaAccessibilityProbe(source: "x/2")
    defer { probe.finish() }
    #expect(probe.action(named: "选择所在结构")?.handler?() == true)
    let delete = try #require(probe.action(named: "删除整个分数"))
    let cancel = try #require(probe.action(named: "取消结构选择"))
    let replace = NSRange(location: NSNotFound, length: 0)
    probe.view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: replace)
    #expect(probe.view.hasMarkedText())
    #expect((probe.view.accessibilityCustomActions() ?? []).isEmpty)
    #expect(probe.view.accessibilityHelp()?.contains("正在输入法组合") == true)
    #expect(probe.view.accessibilityHelp()?.contains(probe.originalSource) == true)
    #expect(delete.handler?() == false && cancel.handler?() == false)
    #expect(probe.keyboard.selectedStructureID == probe.structureID)
    #expect(probe.view.accessibilitySelectedTextRange() == probe.view.selectedRange())
    #expect(probe.source == probe.originalSource && !probe.history.manager.canUndo)
    probe.history.manager.beginUndoGrouping()
    probe.view.insertText("你", replacementRange: replace)
    probe.history.manager.endUndoGrouping()
    #expect(!probe.view.hasMarkedText())
    #expect(probe.source == "你" && probe.commitCount == 1)
    #expect(probe.keyboard.selectedStructureID == nil)
    #expect(delete.handler?() == false && cancel.handler?() == false)
    probe.history.manager.undo()
    #expect(probe.source == probe.originalSource && !probe.history.manager.canUndo)
}

@Test @MainActor func nativeStructureAccessibilityRejectsChangedAndDetachedSelections() throws {
    let probe = FormulaAccessibilityProbe(source: "1/2")
    defer { probe.finish() }
    #expect(probe.action(named: "选择所在结构")?.handler?() == true)
    let stale = try #require(probe.action(named: "删除整个分数"))
    #expect(probe.action(named: "选择外层结构")?.handler?() == true)
    #expect(probe.keyboard.selectedStructureID == probe.tree.id)
    #expect(stale.handler?() == false)
    #expect(probe.source == probe.originalSource && probe.commitCount == 0)
    let current = try #require(probe.action(named: "删除整个公式"))
    probe.keyboard.unregister(probe.view, id: probe.atomID)
    #expect(probe.keyboard.selectedStructureID == nil)
    #expect(probe.view.accessibilityHelp() == nil)
    #expect((probe.view.accessibilityCustomActions() ?? []).isEmpty)
    #expect(current.handler?() == false)
    #expect(probe.source == probe.originalSource)
}

@MainActor private final class FormulaAccessibilityProbe {
    var tree: FormulaTree
    let keyboard = FormulaKeyboardController()
    let history = FormulaDraftHistory()
    let view: NativeFormulaTextView
    let window: NSWindow
    let atomID: UUID
    let structureID: UUID
    let originalSource: String
    var source: String
    var commitCount = 0
    private let delegate = FormulaFieldDelegate()

    init(source: String) {
        _ = NSApplication.shared
        let structure = FormulaTree.fromSource(source)
        tree = structure.withInsertionEdges
        structureID = structure.id
        atomID = structure.firstAtomID!
        originalSource = tree.source
        self.source = tree.source
        view = NativeFormulaTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 90))
        window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.configure(fontSize: 22)
        view.setAccessibilityLabel(structure.kind == .fraction ? "分子" : "被开方数")
        view.applyModelText(structure.node(id: atomID)!.text)
        view.delegate = delegate
        view.sharedUndoManager = history.manager
        history.manager.groupsByEvent = false
        history.configure(value: self.source) { [weak self] value in self?.source = value }
        keyboard.insertContent = { [weak self] replacement, selection, selected in
            guard let self else { return }
            do {
                _ = try self.tree.insert(replacement, at: selection, replacing: selected)
                self.keyboard.clearStructuralSelection()
                self.keyboard.configure(self.tree)
                self.history.replace(with: self.tree.source)
                self.commitCount += 1
            } catch { Issue.record("Unexpected accessible structural edit: \(error)") }
        }
        view.onCommittedText = { [weak self] text in
            guard let self else { return }
            #expect(self.keyboard.replaceSelectedStructure(with: text, from: self.atomID))
        }
        view.onFocus = { [weak self] focused in guard let self, focused else { return }; self.keyboard.becameFocused(self.atomID) }
        view.onSelectionChanged = { [weak self] range in guard let self else { return }; self.keyboard.recordSelection(id: self.atomID, range: range) }
        view.onComposition = { [weak self] composing in guard let self else { return }; self.keyboard.setComposing(composing, id: self.atomID) }
        view.onClearStructuralSelection = { [weak self] in
            guard let self, self.keyboard.selectedStructureID != nil else { return false }
            self.keyboard.clearStructuralSelection(announceCancellation: true); return true
        }
        keyboard.configure(tree)
        keyboard.register(view, id: atomID)
        _ = window.makeFirstResponder(view)
        keyboard.becameFocused(atomID)
        view.setSelectedRange(NSRange(location: 0, length: 0))
    }

    func action(named name: String) -> NSAccessibilityCustomAction? { view.accessibilityCustomActions()?.first { $0.name == name } }

    func finish() {
        keyboard.unregister(view, id: atomID)
        keyboard.insertContent = nil
        view.onCommittedText = nil; view.onComposition = nil; view.onFocus = nil
        view.onSelectionChanged = nil; view.onClearStructuralSelection = nil
        view.delegate = nil
        history.finish()
        window.close()
    }
}
#endif
