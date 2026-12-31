#if os(macOS)
import Foundation
import AppKit
import Testing
import AxiomMath
@testable import AxiomApp

@Test func formulaNavigationFollowsFractionPowerAndMatrixGeometry() throws {
    let numerator = FormulaTree.atom("abcd"), denominator = FormulaTree.atom("xy")
    let fraction = FormulaTree(kind: .fraction, children: [numerator, denominator])
    let down = try #require(fraction.navigationTarget(from: numerator.id, direction: .down, caretOffset: 3))
    #expect(down.id == denominator.id && down.caret == .offset(3))
    #expect(fraction.navigationTarget(from: denominator.id, direction: .up, caretOffset: 1)?.id == numerator.id)
    #expect(fraction.navigationTarget(from: numerator.id, direction: .previous, caretOffset: 0) == nil)
    #expect(fraction.navigationTarget(from: denominator.id, direction: .next, caretOffset: 2) == nil)
    let power = FormulaTree(kind: .power, children: [numerator, denominator])
    #expect(power.navigationTarget(from: numerator.id, direction: .up, caretOffset: 0)?.id == denominator.id)
    #expect(power.navigationTarget(from: denominator.id, direction: .down, caretOffset: 0)?.id == numerator.id)
    let matrix = FormulaTree.template(.matrix)
    let a = matrix.children[0].children[0].id, b = matrix.children[0].children[1].id
    let c = matrix.children[1].children[0].id, d = matrix.children[1].children[1].id
    #expect(matrix.navigationTarget(from: a, direction: .down, caretOffset: 0)?.id == c)
    #expect(matrix.navigationTarget(from: d, direction: .up, caretOffset: 0)?.id == b)
    #expect(matrix.navigationTarget(from: b, direction: .right, caretOffset: 0)?.id == c)
    #expect(matrix.navigationTarget(from: c, direction: .previous, caretOffset: 0)?.id == b)
}

@Test func groupedSubscriptPresentationNeverTurnsAnInvalidSlotIntoAddition() throws {
    let engine = MathEngine()
    let tree = FormulaTree(kind: .subscripted, children: [.atom("x"), .atom("n")])
    #expect(tree.source == "{x}_{n}")
    #expect(try engine.parse(tree.source) == engine.parse("x_n"))
    #expect(FormulaTree.fromSource("x_{n}").kind == .subscripted)
    #expect(FormulaTree.fromSource("x_n").kind == .subscripted)
    let compositeBase = FormulaTree(kind: .subscripted, children: [.atom("x+1"), .atom("n")])
    let compositeIndex = FormulaTree(kind: .subscripted, children: [.atom("x"), .atom("n+1")])
    #expect(throws: (any Error).self) { try engine.parse(compositeBase.source) }
    #expect(throws: (any Error).self) { try engine.parse(compositeIndex.source) }
    #expect(FormulaTree.fromSource(compositeIndex.source).source == compositeIndex.source)
    let previous = FormulaTree.fromSource("(1)/(2)")
    var replacement = FormulaTree.fromSource("(3)/(4)")
    replacement.reusePresentationIdentity(from: previous)
    #expect(replacement.id == previous.id && replacement.atomIDs == previous.atomIDs)
}

@Test @MainActor func nativeMarkedTextDoesNotPublishPartialCJKInput() {
    let view = NativeFormulaTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 90))
    view.configure(fontSize: 22)
    view.applyModelText("a")
    view.setSelectedRange(NSRange(location: 1, length: 0))
    var commits: [String] = []
    var composition: [Bool] = []
    view.onCommittedText = { commits.append($0) }
    view.onComposition = { composition.append($0) }
    let current = NSRange(location: NSNotFound, length: 0)
    view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: current)
    #expect(view.hasMarkedText() && commits.isEmpty)
    // A normal model repaint must not overwrite the pending marked text.
    view.applyModelText("a")
    #expect(view.string == "ani")
    view.setMarkedText("你", selectedRange: NSRange(location: 1, length: 0), replacementRange: current)
    #expect(commits.isEmpty)
    view.insertText("你", replacementRange: current)
    #expect(!view.hasMarkedText())
    #expect(view.string == "a你" && commits == ["a你"])
    #expect(composition == [true, false])
}

@Test @MainActor func nativeArrowCommandsRespectUnicodeSelectionsAndIME() {
    let view = NativeFormulaTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 90))
    view.configure(fontSize: 22)
    view.applyModelText("😀x")
    let delegate = FormulaFieldDelegate()
    view.delegate = delegate
    var directions: [FormulaNavigationDirection] = []
    view.onNavigate = { direction, _ in directions.append(direction); return true }
    withExtendedLifetime(delegate) {
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.doCommand(by: NSSelectorFromString("moveRight:"))
        #expect(view.selectedRange().location == 2 && directions.isEmpty)
        view.doCommand(by: NSSelectorFromString("moveRight:"))
        #expect(view.selectedRange().location == 3 && directions.isEmpty)
        view.doCommand(by: NSSelectorFromString("moveRight:"))
        #expect(directions == [.right])
        view.setSelectedRange(NSRange(location: 0, length: 2))
        view.doCommand(by: NSSelectorFromString("moveRight:"))
        #expect(directions == [.right])
        view.setSelectedRange(NSRange(location: 2, length: 0))
        view.doCommand(by: NSSelectorFromString("moveRightAndModifySelection:"))
        #expect(directions == [.right] && view.selectedRange().length == 1)
        view.setSelectedRange(NSRange(location: 3, length: 0))
        view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(!view.handleCommand(NSSelectorFromString("moveDown:")))
        #expect(directions == [.right])
        view.unmarkText()
    }
    #expect(view.validCaretBoundary(1) == 0)
}

@Test @MainActor func nativeStructuralCommandsRunBeforeStorageTransactions() {
    let view = NativeFormulaTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 90))
    view.configure(fontSize: 22)
    view.applyModelText("x")
    view.setSelectedRange(NSRange(location: 1, length: 0))
    let manager = UndoManager()
    view.sharedUndoManager = manager
    let delegate = FormulaFieldDelegate()
    view.delegate = delegate
    var directions: [FormulaNavigationDirection] = []
    var commits: [String] = []
    view.onCommittedText = { commits.append($0) }
    view.onNavigate = { direction, _ in
        #expect(manager.isUndoRegistrationEnabled)
        directions.append(direction)
        return true
    }
    withExtendedLifetime(delegate) {
        view.doCommand(by: NSSelectorFromString("insertTab:"))
        view.doCommand(by: NSSelectorFromString("insertBacktab:"))
        view.doCommand(by: NSSelectorFromString("insertNewline:"))
        view.doCommand(by: NSSelectorFromString("moveRight:"))
        #expect(directions == [.next, .previous, .down, .right])
        #expect(commits.isEmpty && view.string == "x" && !manager.canUndo)
        #expect(manager.isUndoRegistrationEnabled)
    }
}

@Test @MainActor func nativeIMECommitProducesOneRealUndoAndRedoTransaction() {
    _ = NSApplication.shared
    let history = FormulaDraftHistory()
    history.manager.groupsByEvent = false
    let view = NativeFormulaTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 90))
    view.configure(fontSize: 22)
    view.sharedUndoManager = history.manager
    view.applyModelText("a")
    var model = "a"
    history.configure(value: model) { value in model = value; view.applyModelText(value) }
    view.onCommittedText = { history.replace(with: $0) }
    let window = FormulaUndoTestWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 90), styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.testManager = history.manager
    window.contentView = view
    _ = window.makeFirstResponder(view)
    defer { window.close(); history.finish() }
    view.setSelectedRange(NSRange(location: 1, length: 0))
    let current = NSRange(location: NSNotFound, length: 0)
    #expect(!history.manager.canUndo)
    view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: current)
    #expect(!history.manager.canUndo && model == "a")
    view.setMarkedText("你", selectedRange: NSRange(location: 1, length: 0), replacementRange: current)
    #expect(!history.manager.canUndo && model == "a")
    // Open the fixture's manual group only for a committed edit, keeping empty
    // test groups out of the assertion that composition records no history.
    history.manager.beginUndoGrouping()
    view.insertText("你", replacementRange: current)
    history.manager.endUndoGrouping()
    #expect(model == "a你" && history.manager.canUndo)
    #expect(view.tryToPerform(NSSelectorFromString("undo:"), with: nil))
    #expect(model == "a" && view.string == "a" && !history.manager.canUndo)
    #expect(view.tryToPerform(NSSelectorFromString("redo:"), with: nil))
    #expect(model == "a你" && view.string == "a你")
}

@Test @MainActor func nativeFormulaUndoPreservesEarlierEditsAndRealDeletion() {
    _ = NSApplication.shared
    let history = FormulaDraftHistory()
    history.manager.groupsByEvent = false
    let view = NativeFormulaTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 90))
    view.configure(fontSize: 22)
    view.sharedUndoManager = history.manager
    view.applyModelText("a")
    var model = "a"
    history.configure(value: model) { value in model = value; view.applyModelText(value) }
    view.onCommittedText = { history.replace(with: $0) }
    let window = FormulaUndoTestWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.testManager = history.manager
    window.contentView = view
    _ = window.makeFirstResponder(view)
    defer { window.close(); history.finish() }
    let current = NSRange(location: NSNotFound, length: 0)
    let undo = NSMenuItem(title: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z")
    let redo = NSMenuItem(title: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "Z")
    view.setSelectedRange(NSRange(location: 1, length: 0))
    history.manager.beginUndoGrouping()
    view.insertText("b", replacementRange: current)
    history.manager.endUndoGrouping()
    #expect(model == "ab" && view.validateMenuItem(undo))
    view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: current)
    #expect(model == "ab" && !view.validateMenuItem(undo))
    view.setMarkedText("你", selectedRange: NSRange(location: 1, length: 0), replacementRange: current)
    history.manager.beginUndoGrouping()
    view.insertText("你", replacementRange: current)
    history.manager.endUndoGrouping()
    #expect(model == "ab你" && view.validateMenuItem(undo))
    #expect(NSApp.sendAction(undo.action!, to: view, from: undo))
    #expect(model == "ab" && view.string == "ab" && view.validateMenuItem(undo))
    #expect(NSApp.sendAction(undo.action!, to: view, from: undo))
    #expect(model == "a" && view.string == "a" && !history.manager.canUndo)
    #expect(view.validateMenuItem(redo))
    #expect(NSApp.sendAction(redo.action!, to: view, from: redo))
    #expect(model == "ab" && view.string == "ab")
    #expect(NSApp.sendAction(redo.action!, to: view, from: redo))
    #expect(model == "ab你" && view.string == "ab你" && !history.manager.canRedo)
    view.setSelectedRange(NSRange(location: 3, length: 0))
    history.manager.beginUndoGrouping()
    view.deleteBackward(nil)
    history.manager.endUndoGrouping()
    #expect(model == "ab" && view.string == "ab")
    #expect(NSApp.sendAction(undo.action!, to: view, from: undo))
    #expect(model == "ab你")
    #expect(view.string == "ab你")
    #expect(NSApp.sendAction(redo.action!, to: view, from: redo))
    #expect(model == "ab" && view.string == "ab")
    #expect(NSApp.sendAction(undo.action!, to: view, from: undo))
    #expect(model == "ab你" && view.string == "ab你")

    // A standard key-binding deletion follows the same single transaction as
    // direct deleteBackward, without consuming the earlier committed edits.
    view.setSelectedRange(NSRange(location: 0, length: 0))
    history.manager.beginUndoGrouping()
    view.doCommand(by: NSSelectorFromString("deleteForward:"))
    history.manager.endUndoGrouping()
    #expect(model == "b你" && view.string == "b你")
    #expect(NSApp.sendAction(undo.action!, to: view, from: undo))
    #expect(model == "ab你" && view.string == "ab你")
    #expect(NSApp.sendAction(redo.action!, to: view, from: redo))
    #expect(model == "b你" && view.string == "b你")
    #expect(history.manager.isUndoRegistrationEnabled)
}

@MainActor private final class FormulaUndoTestWindow: NSWindow {
    var testManager: UndoManager?
    override var undoManager: UndoManager? { testManager }
}
#endif

#if os(macOS)
@Test @MainActor func sourceTextRetainsCaretAcrossRepaintDuringTypingAndAppliesActualRevisions() {
    let view = NativeFormulaTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 90))
    view.configure(fontSize: 15, monospaced: true)
    view.allowsLineBreaks = true
    view.applySourceModelText("", revision: 0)
    let cursor = NSRange(location: NSNotFound, length: 0)
    var commits: [String] = []
    view.onCommittedText = { text in
        commits.append(text)
        // An echo from the old view and the subsequent local publication
        // cannot take the caret from the live AppKit transaction.
        view.applySourceModelText("", revision: 0)
        view.applySourceModelText(text, revision: 0)
    }
    let original = "y=(x²−4)/2"
    var built = ""
    for c in original {
        built.append(c)
        view.insertText(String(c), replacementRange: cursor)
        #expect(view.string == built)
        #expect(view.selectedRange() == NSRange(location: built.utf16.count, length: 0))
    }
    view.onCommittedText = nil
    #expect(commits.count == original.count)
    view.applySourceModelText("y=x+2", revision: 1)
    #expect(view.string == "y=x+2")
    view.applySourceModelText(original, revision: 0)
    #expect(view.string == "y=x+2")
    view.applySourceModelText(original, revision: 2)
    #expect(view.string == original)
    view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: cursor)
    view.applySourceModelText("外部", revision: 3)
    #expect(view.hasMarkedText())
    view.insertText("你", replacementRange: cursor)
    view.applySourceModelText("外部", revision: 3)
    #expect(view.string == "外部")
}

@Test @MainActor func longStatisticalSourcePreservesEveryCommitDuringRapidInput() throws {
    _ = NSApplication.shared
    let view = NativeFormulaTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 90))
    view.configure(fontSize: 15, monospaced: true)
    view.allowsLineBreaks = true
    let sources = ["histogram([-7,-7,-7,-6,-6,-5],1/2)",
                   "dotplot([0,0,1,1,1,2],1/2)",
                   "boxplot([7/2,4,4,4,5,5,5,6,6,13/2,19/2])"]
    var revision: UInt64 = 0
    for source in sources {
        revision += 1
        view.applySourceModelText("", revision: revision)
        var changes: [String] = []
        view.onCommittedText = { changes.append($0) }
        var prefix = ""
        for character in source {
            prefix.append(character)
            view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
            view.applySourceModelText("", revision: revision)
            #expect(view.string == prefix)
            #expect(changes.last == prefix)
            #expect(view.selectedRange().location == prefix.utf16.count)
        }
        #expect(changes.count == source.count)
        view.onCommittedText = nil
    }
}
#endif
