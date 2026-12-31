#if os(macOS)
import AppKit
import SwiftUI
import Observation
import AxiomMath

@MainActor @Observable
final class FormulaKeyboardController {
    var focusedID: UUID?
    private(set) var selectedStructureID: UUID?
    private(set) var lastSelection: FormulaTextSelection?
    private(set) var composingIDs: Set<UUID> = []
    var isComposing: Bool { !composingIDs.isEmpty }
    @ObservationIgnored private var tree = FormulaTree.atom()
    @ObservationIgnored private var fields: [UUID: WeakFormulaField] = [:]
    @ObservationIgnored private var pending: FormulaNavigationTarget?
    @ObservationIgnored private var selectionOwner: UUID?
    @ObservationIgnored var insertTemplate: ((FormulaTree.Kind, FormulaTextSelection?, UUID?) -> Void)?
    @ObservationIgnored var insertContent: ((FormulaTree, FormulaTextSelection?, UUID?) -> Void)?
    @ObservationIgnored var editGrid: ((FormulaGridEdit, UUID, UUID?) -> Void)?
    @ObservationIgnored var reportError: ((String) -> Void)?
    @ObservationIgnored var knownFunctions = MathEngine.builtinFunctionNames
    @ObservationIgnored var customFunctions: Set<String> = []

    var currentSelection: FormulaTextSelection? {
        if let focusedID, let field = fields[focusedID]?.value {
            return FormulaTextSelection(id: focusedID, range: field.selectedRange())
        }
        return lastSelection.flatMap { tree.node(id: $0.id) == nil ? nil : $0 }
    }

    func configure(_ tree: FormulaTree) {
        self.tree = tree
        let valid = Set(tree.atomIDs)
        if let selectedStructureID, tree.node(id: selectedStructureID) == nil || selectionOwner.map({ !valid.contains($0) }) == true {
            clearStructuralSelection()
        }
        for (id, item) in fields where !valid.contains(id) { item.value?.resetFormulaAccessibility() }
        fields = fields.filter { valid.contains($0.key) && $0.value.value != nil }
        composingIDs.formIntersection(valid)
        if let focusedID, !valid.contains(focusedID) {
            self.focusedID = nil
            if let first = tree.firstAtomID { pending = FormulaNavigationTarget(id: first, caret: .end) }
        }
        refreshAccessibility()
    }

    func register(_ field: NativeFormulaTextView, id: UUID) {
        if let previous = fields[id]?.value, previous !== field { previous.resetFormulaAccessibility() }
        fields = fields.filter { $0.key == id || $0.value.value !== field }
        fields[id] = WeakFormulaField(field)
        field.onFormulaAccessibilityAction = { [weak self, weak field] action, expected in
            guard let self, let field, self.fields[id]?.value === field else { return false }
            return self.performAccessibilityAction(action, expected: expected, from: id, field: field)
        }
        refreshAccessibility(for: id, field: field)
        if let pending, pending.id == id {
            Task { @MainActor [weak self, weak field] in
                guard let self, let field, self.fields[id]?.value === field, self.pending?.id == id else { return }
                self.focus(pending)
            }
        }
    }

    func unregister(_ field: NativeFormulaTextView, id: UUID) {
        guard fields[id]?.value === field else { return }
        if selectionOwner == id { clearStructuralSelection() }
        field.resetFormulaAccessibility()
        fields.removeValue(forKey: id)
        composingIDs.remove(id)
        if focusedID == id { focusedID = nil }
        refreshAccessibility()
    }

    func setComposing(_ value: Bool, id: UUID) {
        if value { composingIDs.insert(id) } else { composingIDs.remove(id) }
        refreshAccessibility()
    }

    func recordSelection(id: UUID, range: NSRange) {
        if focusedID != id {
            guard let field = fields[id]?.value, field.window?.firstResponder === field else { return }
        }
        lastSelection = FormulaTextSelection(id: id, range: range)
        if let owner = selectionOwner, owner == id, let field = fields[id]?.value,
           !field.isPerformingTextTransaction, !field.hasMarkedText(), range != NSRange(location: 0, length: field.string.utf16.count) {
            clearStructuralSelection()
        }
    }

    func becameFocused(_ id: UUID) {
        if let owner = selectionOwner, owner != id { clearStructuralSelection() }
        focusedID = id
        if let field = fields[id]?.value { lastSelection = FormulaTextSelection(id: id, range: field.selectedRange()) }
    }

    func requestTemplate(_ kind: FormulaTree.Kind) {
        guard !isComposing else { return }
        insertTemplate?(kind, currentSelection, selectedStructureID)
    }

    func requestGrid(_ edit: FormulaGridEdit, id: UUID) {
        guard !isComposing else { return }
        editGrid?(edit, id, currentSelection?.id)
    }

    @discardableResult func selectStructure(_ id: UUID, from atom: UUID? = nil) -> Bool {
        guard !isComposing, let node = tree.node(id: id), node.kind != .atom,
              let owner = atom ?? currentSelection?.id ?? node.firstAtomID,
              let field = fields[owner]?.value else { return false }
        clearStructuralSelection()
        selectedStructureID = id; selectionOwner = owner
        field.structuralSelectionActive = true
        field.setSelectedRange(NSRange(location: 0, length: field.string.utf16.count))
        lastSelection = FormulaTextSelection(id: owner, range: field.selectedRange())
        refreshAccessibility()
        announce(FormulaStructureAccessibility(node).announcement, on: field)
        return true
    }

    @discardableResult func selectParent(from atom: UUID) -> Bool {
        guard let parent = tree.enclosingStructure(of: selectedStructureID ?? atom) else { return false }
        return selectStructure(parent, from: atom)
    }

    @discardableResult func selectAll(from atom: UUID) -> Bool { selectStructure(tree.id, from: atom) }

    @discardableResult func extendSelection(from atom: UUID, direction: FormulaNavigationDirection) -> Bool {
        if selectedStructureID != nil { return selectParent(from: atom) }
        if let next = tree.navigationTarget(from: atom, direction: direction, caretOffset: 0),
           let parent = tree.commonStructure(atom, next.id) { return selectStructure(parent, from: atom) }
        return selectParent(from: atom)
    }

    func clearStructuralSelection(announceCancellation: Bool = false) {
        let previous = selectionOwner.flatMap { fields[$0]?.value }
        let hadSelection = selectedStructureID != nil
        previous?.structuralSelectionActive = false
        selectedStructureID = nil; selectionOwner = nil
        refreshAccessibility()
        if announceCancellation, hadSelection, let previous { announce("已取消整个结构的选择，返回当前槽位。", on: previous) }
    }

    @discardableResult func replaceSelectedStructure(with text: String, from atom: UUID) -> Bool {
        guard let selectedStructureID, selectionOwner == atom else { return false }
        insertContent?(.fromSource(text, knownFunctions: knownFunctions, customFunctions: customFunctions), nil, selectedStructureID)
        return true
    }

    @discardableResult func deleteSelectedStructure() -> Bool {
        guard !isComposing, let selectedStructureID else { return false }
        insertContent?(.atom(), nil, selectedStructureID)
        return true
    }

    func selectedSource(fallback: String) -> String {
        if let selectedStructureID, let node = tree.node(id: selectedStructureID) { return node.source }
        if let selection = currentSelection, selection.range.length > 0,
           let node = tree.node(id: selection.id), let range = Range(selection.range, in: node.text) { return String(node.text[range]) }
        return fallback
    }

    @discardableResult func copySelectedStructure(to pasteboard: NSPasteboard) throws -> Bool {
        guard !isComposing, let selectedStructureID, let node = tree.node(id: selectedStructureID) else { return false }
        try FormulaClipboard.write(node.source, to: pasteboard, knownFunctions: knownFunctions, customFunctions: customFunctions)
        return true
    }

    private func accessibilitySelection(for id: UUID) -> FormulaStructureAccessibility? {
        guard selectionOwner == id, let selectedStructureID, let node = tree.node(id: selectedStructureID) else { return nil }
        return FormulaStructureAccessibility(node)
    }

    private func refreshAccessibility() {
        for (id, item) in fields {
            guard let field = item.value else { continue }
            refreshAccessibility(for: id, field: field)
        }
    }

    private func refreshAccessibility(for id: UUID, field: NativeFormulaTextView) {
        let selection = accessibilitySelection(for: id)
        field.structuralSelectionActive = selection != nil
        field.updateFormulaAccessibility(selection: selection, composing: isComposing,
                                         canSelectParent: tree.enclosingStructure(of: selection?.id ?? id) != nil,
                                         canDelete: insertContent != nil)
    }

    private func performAccessibilityAction(_ action: FormulaAccessibilityAction, expected: FormulaStructureAccessibility?,
                                            from id: UUID, field: NativeFormulaTextView) -> Bool {
        guard !isComposing, !field.hasMarkedText(), !field.isPerformingTextTransaction,
              expected == accessibilitySelection(for: id) else { return false }
        switch action {
        case .selectParent:
            if focusedID != id {
                guard let window = field.window, window.makeFirstResponder(field) else { return false }
                becameFocused(id)
            }
            return selectParent(from: id)
        case .readSelection:
            guard let expected else { return false }
            announce(expected.announcement, on: field); return true
        case .copy:
            guard let expected else { return false }
            do {
                guard try copySelectedStructure(to: .general) else { return false }
                announce("已复制整个\(expected.name)。", on: field)
                return true
            } catch { reportError?(error.localizedDescription); announce(error.localizedDescription, on: field); return false }
        case .delete:
            guard let expected, insertContent != nil, deleteSelectedStructure(), selectedStructureID != expected.id else { return false }
            announce("已删除整个\(expected.name)，可以撤销恢复。", on: field)
            return true
        case .cancel:
            guard expected != nil else { return false }
            // The ordinary Escape path clears the structural state and moves
            // the real text caret to the end of its existing atomic selection.
            return field.handleCommand(NSSelectorFromString("cancelOperation:"))
        }
    }

    private func announce(_ text: String, on field: NativeFormulaTextView) {
        guard let window = field.window else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    @discardableResult func paste(_ text: String, format: FormulaClipboardFormat?, at selection: FormulaTextSelection) -> Bool {
        guard !isComposing else { return false }
        do {
            let source = try FormulaClipboard.importedSource(text, format: format, knownFunctions: knownFunctions, customFunctions: customFunctions)
            insertContent?(.fromSource(source, knownFunctions: knownFunctions, customFunctions: customFunctions), selection, selectedStructureID)
        } catch { reportError?(error.localizedDescription) }
        return true
    }

    @discardableResult func navigate(from id: UUID, direction: FormulaNavigationDirection, caretOffset: Int) -> Bool {
        if direction == .next, !isComposing, selectedStructureID == nil, let insertTemplate,
           let field = fields[id]?.value, !field.hasMarkedText(), field.selectedRange().length == 0,
           field.string == tree.node(id: id)?.text {
            let selection = FormulaTextSelection(id: id, range: field.selectedRange())
            if let entry = tree.matrixShortcut(at: selection),
               (field.string as NSString).substring(with: entry.selection.range).hasPrefix("#") {
                insertTemplate(.matrix, selection, nil)
                return true
            }
        }
        if let selectedStructureID, let node = tree.node(id: selectedStructureID) {
            let backwards = [.left, .previous, .up].contains(direction)
            if let destination = backwards ? node.atomIDs.first : node.atomIDs.last {
                clearStructuralSelection()
                focus(FormulaNavigationTarget(id: destination, caret: backwards ? .start : .end))
                return true
            }
        }
        guard !isComposing, let destination = tree.navigationTarget(from: id, direction: direction, caretOffset: caretOffset) else { return false }
        focus(destination)
        return true
    }

    func focus(_ target: FormulaNavigationTarget) {
        pending = target
        guard let field = fields[target.id]?.value else { return }
        focusedID = target.id
        field.wantsInitialFocus = true
        if let window = field.window { _ = window.makeFirstResponder(field) }
        let length = (field.string as NSString).length
        let location: Int
        switch target.caret {
        case .start, .selectAll: location = 0
        case .end: location = length
        case .offset(let value): location = min(max(0, value), length)
        }
        field.setSelectedRange(NSRange(location: field.validCaretBoundary(location), length: target.caret == .selectAll ? length : 0))
        lastSelection = FormulaTextSelection(id: target.id, range: field.selectedRange())
        field.scrollRangeToVisible(field.selectedRange())
        pending = nil
    }
}

@MainActor private final class WeakFormulaField {
    weak var value: NativeFormulaTextView?
    init(_ value: NativeFormulaTextView) { self.value = value }
}

/// Draft editors use a local history. Workspace editors use the document's
/// existing history instead, so one input transaction never registers twice.
@MainActor final class FormulaDraftHistory {
    let manager = UndoManager()
    private var value = ""
    private var initialized = false
    var apply: ((String) -> Void)?

    func configure(value: String, apply: @escaping (String) -> Void) {
        self.apply = apply
        if !initialized { self.value = value; initialized = true }
    }

    func replace(with replacement: String) {
        guard replacement != value else { return }
        let previous = value
        manager.registerUndo(withTarget: self) { target in target.replace(with: previous) }
        manager.setActionName("编辑公式")
        value = replacement
        apply?(replacement)
    }

    func observeExternal(_ replacement: String) {
        guard initialized, value != replacement else { return }
        let previous = value
        manager.registerUndo(withTarget: self) { target in target.replace(with: previous) }
        manager.setActionName("替换公式")
        value = replacement
    }

    func finish() { manager.removeAllActions(); apply = nil; initialized = false }
}

/// AppKit owns selection, text input and IME composition. Only completed edits
/// are published to the presentation tree. This class installs no key monitor.
@MainActor final class NativeFormulaTextView: NSTextView {
    weak var sharedUndoManager: UndoManager?
    var onCommittedText: ((String) -> Void)?
    var onComposition: ((Bool) -> Void)?
    var onFocus: ((Bool) -> Void)?
    var onNavigate: ((FormulaNavigationDirection, Int) -> Bool)?
    var onExtendSelection: ((FormulaNavigationDirection) -> Bool)?
    var onSelectParent: (() -> Bool)?
    var onSelectAllStructure: (() -> Bool)?
    var onClearStructuralSelection: (() -> Bool)?
    var onDeleteStructure: (() -> Bool)?
    var onCopyStructure: ((NSPasteboard) -> Bool)?
    var onPasteFormula: ((String, FormulaClipboardFormat?, NSRange) -> Bool)?
    var onTemplate: ((FormulaTree.Kind) -> Void)?
    var onSelectionChanged: ((NSRange) -> Void)?
    var onFormulaAccessibilityAction: ((FormulaAccessibilityAction, FormulaStructureAccessibility?) -> Bool)?
    var structuralSelectionActive = false
    var allowsLineBreaks = false
    var showsEmptySlot = true
    var wantsInitialFocus = false
    private var inputDepth = 0
    private var applyingModel = false
    private var publishedText = ""
    private var previousComposition = false
    private var configuredFontSize: CGFloat?
    private var configuredMonospaced = false
    var isPerformingTextTransaction: Bool { inputDepth > 0 || applyingModel }
    override var undoManager: UndoManager? { sharedUndoManager ?? super.undoManager }

    func updateFormulaAccessibility(selection: FormulaStructureAccessibility?, composing: Bool, canSelectParent: Bool, canDelete: Bool) {
        setAccessibilityHelp(selection?.help(composing: composing) ?? (composing
            ? "正在输入法组合，结构操作在提交后恢复。"
            : canSelectParent ? "编辑当前槽位的文本。辅助功能操作可以选择所在的整个数学结构。" : "编辑当前公式文本。"))
        var operations: [(String, FormulaAccessibilityAction)] = []
        if !composing {
            if let selection {
                operations = [("朗读所选整个\(selection.name)", .readSelection), ("复制整个\(selection.name)", .copy)]
                if canDelete { operations.append(("删除整个\(selection.name)", .delete)) }
                if onClearStructuralSelection != nil { operations.append(("取消结构选择", .cancel)) }
            }
            if canSelectParent { operations.append((selection == nil ? "选择所在结构" : "选择外层结构", .selectParent)) }
        }
        setAccessibilityCustomActions(operations.map { title, operation in
            NSAccessibilityCustomAction(name: title) { [weak self] in
                guard let self, !self.hasMarkedText(), !self.isPerformingTextTransaction else { return false }
                return self.onFormulaAccessibilityAction?(operation, selection) ?? false
            }
        })
    }

    func resetFormulaAccessibility() {
        structuralSelectionActive = false
        setAccessibilityHelp(nil)
        setAccessibilityCustomActions(nil)
        onFormulaAccessibilityAction = nil
    }

    /// The document and the editor commit each keystroke immediately.
    /// Only the cancellable calculation and drawing jobs wait for a pause.
    static func waitForTypingPause() async throws {
        if NSApplication.shared.keyWindow?.firstResponder is NativeFormulaTextView {
            try await Task.sleep(for: .milliseconds(110))
        }
        try Task.checkCancellation()
    }

    func configure(fontSize: CGFloat, monospaced: Bool = false) {
        guard !hasMarkedText(), inputDepth == 0 else { return }
        guard configuredFontSize != fontSize || configuredMonospaced != monospaced else { return }
        configuredFontSize = fontSize; configuredMonospaced = monospaced
        isEditable = true; isSelectable = true; isRichText = false; importsGraphics = false
        allowsUndo = false
        drawsBackground = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        textColor = .labelColor
        insertionPointColor = .controlAccentColor
        if monospaced { font = .monospacedSystemFont(ofSize: fontSize, weight: .regular) }
        else {
            let base = NSFont.systemFont(ofSize: fontSize)
            font = base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: fontSize) } ?? base
        }
        textContainerInset = NSSize(width: 3, height: 3)
        textContainer?.lineFragmentPadding = 0
        invalidateIntrinsicContentSize()
    }

    private var appliedSourceRevision: UInt64?

    /// SwiftUI may deliver an earlier snapshot while the editor publishes
    /// its own text. Replacing storage for those echoes can reset the caret
    /// to the beginning of the next edit. Real undo, redo, template changes
    /// and external replacements each advance the source revision.
    func applySourceModelText(_ value: String, revision: UInt64) {
        guard !hasMarkedText(), !isPerformingTextTransaction else { return }
        if let last = appliedSourceRevision, revision <= last { return }
        appliedSourceRevision = revision
        applyModelText(value)
    }

    func applyModelText(_ value: String) {
        // The editor retains marked text until AppKit commits or cancels it.
        // FormulaEditor separately offers a conflict choice for external edits.
        guard !hasMarkedText(), inputDepth == 0 else { return }
        publishedText = value
        guard string != value else { return }
        let selected = selectedRange()
        applyingModel = true
        performAppKitEdit {
            string = value
            let length = (value as NSString).length
            let start = validCaretBoundary(min(selected.location == NSNotFound ? length : selected.location, length))
            let end = validCaretBoundary(min(length, start + min(selected.length, length - start)))
            setSelectedRange(NSRange(location: start, length: max(0, end - start)))
        }
        applyingModel = false
        invalidateIntrinsicContentSize()
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        performAppKitEdit {
            super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        }
        reportComposition()
        invalidateIntrinsicContentSize()
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        performAppKitEdit { super.insertText(insertString, replacementRange: replacementRange) }
        publishCompletedEdit(force: structuralSelectionActive)
    }

    override func unmarkText() {
        performAppKitEdit { super.unmarkText() }
        publishCompletedEdit()
    }

    override func deleteBackward(_ sender: Any?) {
        if !hasMarkedText(), onDeleteStructure?() == true { return }
        performAppKitEdit { super.deleteBackward(sender) }
        publishCompletedEdit()
    }

    override func deleteForward(_ sender: Any?) {
        if !hasMarkedText(), onDeleteStructure?() == true { return }
        performAppKitEdit { super.deleteForward(sender) }
        publishCompletedEdit()
    }

    override func cut(_ sender: Any?) {
        if !hasMarkedText(), onCopyStructure?(NSPasteboard.general) == true { _ = onDeleteStructure?(); return }
        performAppKitEdit { super.cut(sender) }
        publishCompletedEdit()
    }

    override func paste(_ sender: Any?) {
        if !hasMarkedText(), let input = FormulaClipboard.input(from: .general),
           onPasteFormula?(input.text, input.format, selectedRange()) == true { return }
        performAppKitEdit { super.paste(sender) }
        publishCompletedEdit()
    }

    override func copy(_ sender: Any?) {
        if onCopyStructure?(NSPasteboard.general) == true { return }
        super.copy(sender)
    }

    override func selectAll(_ sender: Any?) {
        if !hasMarkedText(), onSelectAllStructure?() == true { return }
        super.selectAll(sender)
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        FormulaClipboard.mathMLTypes + [FormulaClipboard.xmlType] + super.readablePasteboardTypes
    }

    override func readSelection(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        if !hasMarkedText(), let input = FormulaClipboard.input(from: pasteboard),
           onPasteFormula?(input.text, input.format, selectedRange()) == true { return true }
        return super.readSelection(from: pasteboard, type: type)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let shortcuts: [String: FormulaTree.Kind] = ["f": .fraction, "r": .root, "p": .power, "i": .subscripted, "m": .matrix, "b": .cases]
        if window?.firstResponder === self, !hasMarkedText(), modifiers == [.command, .option],
           let key = event.charactersIgnoringModifiers?.lowercased(), let onTemplate,
           let kind = shortcuts[key] {
            onTemplate(kind); return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func doCommand(by selector: Selector) {
        // Resolve structural navigation while the completed text state is
        // available. AppKit asks its delegate from inside super.doCommand;
        // by then a storage transaction deliberately suppresses re-entrant
        // input callbacks, so deferring navigation to that delegate would
        // accidentally disable boundary arrows and Tab.
        if handleCommand(selector) { return }
        // Deletion and other key-binding commands can mutate storage without
        // passing through insertText. Publish only after AppKit has finished
        // their entire transaction, just as for text-input/IME commits.
        // History actions must stay outside the registration-suppressed scope.
        switch NSStringFromSelector(selector) {
        case "undo:", "redo:", "copy:", "cut:", "paste:", "selectAll:": super.doCommand(by: selector)
        default:
            performAppKitEdit { super.doCommand(by: selector) }
            publishCompletedEdit()
        }
    }

    override func didChangeText() {
        super.didChangeText()
        invalidateIntrinsicContentSize()
        publishCompletedEdit()
    }

    /// The document records the completed edit. AppKit may still perform
    /// internal marked-text/selection bookkeeping when allowsUndo is false,
    /// so exclude only this synchronous storage mutation from that history.
    /// Re-enable registration before publishing the one model transaction.
    private func performAppKitEdit(_ edit: () -> Void) {
        var managers: [UndoManager] = []
        for manager in [sharedUndoManager, super.undoManager, window?.undoManager].compactMap({ $0 }) {
            if manager.isUndoRegistrationEnabled, !managers.contains(where: { $0 === manager }) {
                managers.append(manager)
                manager.disableUndoRegistration()
            }
        }
        inputDepth += 1
        defer {
            inputDepth -= 1
            for manager in managers.reversed() { manager.enableUndoRegistration() }
        }
        edit()
    }

    /// NSTextView's own text undo is disabled. These standard responder-chain
    /// actions therefore target the shared document/draft history explicitly.
    @objc(undo:) func undoFormulaEdit(_ sender: Any?) {
        guard !hasMarkedText(), inputDepth == 0, let manager = undoManager, manager.canUndo else { return }
        manager.undo()
    }

    @objc(redo:) func redoFormulaEdit(_ sender: Any?) {
        guard !hasMarkedText(), inputDepth == 0, let manager = undoManager, manager.canRedo else { return }
        manager.redo()
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if let allowed = validateHistoryAction(menuItem.action) { return allowed }
        if let allowed = validateStructuralAction(menuItem.action) { return allowed }
        return super.validateMenuItem(menuItem)
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if let allowed = validateHistoryAction(item.action) { return allowed }
        if let allowed = validateStructuralAction(item.action) { return allowed }
        return super.validateUserInterfaceItem(item)
    }

    private func validateStructuralAction(_ action: Selector?) -> Bool? {
        guard structuralSelectionActive, let action else { return nil }
        switch NSStringFromSelector(action) {
        case "copy:": return !hasMarkedText() && onCopyStructure != nil
        case "cut:": return !hasMarkedText() && onCopyStructure != nil && onDeleteStructure != nil
        default: return nil
        }
    }

    private func validateHistoryAction(_ action: Selector?) -> Bool? {
        guard let action else { return nil }
        switch NSStringFromSelector(action) {
        case "undo:": return !hasMarkedText() && inputDepth == 0 && (undoManager?.canUndo ?? false)
        case "redo:": return !hasMarkedText() && inputDepth == 0 && (undoManager?.canRedo ?? false)
        default: return nil
        }
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { wantsInitialFocus = false; onFocus?(true) }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted {
            if hasMarkedText() { unmarkText() }
            onFocus?(false)
        }
        return accepted
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if wantsInitialFocus, let window { _ = window.makeFirstResponder(self) }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if showsEmptySlot, string.isEmpty {
            ("□" as NSString).draw(at: CGPoint(x: textContainerInset.width, y: textContainerInset.height),
                withAttributes: [.font: font ?? NSFont.systemFont(ofSize: 22), .foregroundColor: NSColor.placeholderTextColor])
        }
    }

    private func publishCompletedEdit(force: Bool = false) {
        guard !applyingModel, inputDepth == 0 else { return }
        if !hasMarkedText(), publishedText != string || force {
            publishedText = string
            onCommittedText?(string)
        }
        reportComposition()
    }

    private func reportComposition() {
        let value = hasMarkedText()
        guard value != previousComposition else { return }
        previousComposition = value
        onComposition?(value)
    }

    /// Character movement stays with AppKit. Boundary movement crosses slots;
    /// boundary Shift-arrows select a visible complete structure. Candidate
    /// navigation during marked text remains entirely with the input method.
    func handleCommand(_ selector: Selector) -> Bool {
        guard !hasMarkedText(), inputDepth == 0 else { return false }
        let selected = selectedRange(), length = (string as NSString).length
        let offset = min(max(0, selected.location == NSNotFound ? 0 : selected.location), length)
        if structuralSelectionActive {
            let directions: [String: FormulaNavigationDirection] = ["moveLeft:": .left, "moveRight:": .right, "moveUp:": .up, "moveDown:": .down]
            if let direction = directions[NSStringFromSelector(selector)], onNavigate?(direction, offset) == true { return true }
        }
        switch NSStringFromSelector(selector) {
        case "deleteBackward:", "deleteForward:": return onDeleteStructure?() == true
        case "cancelOperation:":
            guard onClearStructuralSelection?() == true else { return false }
            setSelectedRange(NSRange(location: min(length, offset + selected.length), length: 0)); return true
        case "moveToBeginningOfParagraph:":
            // Option-Up is an explicit select-enclosing-structure action only
            // in a single-line formula field; source text keeps AppKit motion.
            return !allowsLineBreaks && onSelectParent?() == true
        case "moveLeftAndModifySelection:":
            return offset == 0 && onExtendSelection?(.left) == true
        case "moveRightAndModifySelection:":
            return offset + selected.length == length && onExtendSelection?(.right) == true
        case "moveUpAndModifySelection:":
            return !(string as NSString).substring(to: offset).contains("\n") && onExtendSelection?(.up) == true
        case "moveDownAndModifySelection:":
            return !(string as NSString).substring(from: min(length, offset + selected.length)).contains("\n") && onExtendSelection?(.down) == true
        case "insertTab:":
            if onNavigate?(.next, offset) == true { return true }
            guard let window else { return false }
            window.selectNextKeyView(self); return true
        case "insertBacktab:":
            if onNavigate?(.previous, offset) == true { return true }
            guard let window else { return false }
            window.selectPreviousKeyView(self); return true
        case "insertNewline:":
            guard !allowsLineBreaks else { return false }
            if onNavigate?(.down, offset) == true || onNavigate?(.next, offset) == true { return true }
            guard let window else { return false }
            window.selectNextKeyView(self); return true
        case "moveLeft:":
            return selected.length == 0 && offset == 0 && onNavigate?(.left, offset) == true
        case "moveRight:":
            return selected.length == 0 && offset == length && onNavigate?(.right, offset) == true
        case "moveUp:":
            guard selected.length == 0, !(string as NSString).substring(to: offset).contains("\n") else { return false }
            return onNavigate?(.up, offset) == true
        case "moveDown:":
            guard selected.length == 0, !(string as NSString).substring(from: offset).contains("\n") else { return false }
            return onNavigate?(.down, offset) == true
        default: return false
        }
    }

    func validCaretBoundary(_ location: Int) -> Int {
        let utf16 = string.utf16
        var offset = min(max(0, location), utf16.count)
        while offset > 0 {
            let index = utf16.index(utf16.startIndex, offsetBy: offset)
            if let stringIndex = String.Index(index, within: string), string.indices.contains(stringIndex) || stringIndex == string.endIndex { return offset }
            offset -= 1
        }
        return 0
    }

    override var intrinsicContentSize: NSSize {
        let attributes: [NSAttributedString.Key: Any] = [.font: font ?? NSFont.systemFont(ofSize: 22)]
        let measured = ((string.isEmpty ? " " : string) as NSString).size(withAttributes: attributes)
        return NSSize(width: max(24, ceil(measured.width) + 2 * textContainerInset.width),
                      height: max((font?.pointSize ?? 22) + 6, ceil(measured.height) + 2 * textContainerInset.height))
    }
}

@MainActor class FormulaFieldDelegate: NSObject, NSTextViewDelegate {
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        (textView as? NativeFormulaTextView)?.handleCommand(commandSelector) ?? false
    }
    func textViewDidChangeSelection(_ notification: Notification) {
        guard let view = notification.object as? NativeFormulaTextView else { return }
        view.onSelectionChanged?(view.selectedRange())
    }
}

struct NativeFormulaField: NSViewRepresentable {
    @Binding var text: String
    var id: UUID
    var fontSize: CGFloat
    var label: String
    var keyboard: FormulaKeyboardController
    var undoManager: UndoManager?
    var showsEmptySlot = true

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NativeFormulaTextView {
        let view = NativeFormulaTextView(frame: .zero)
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.heightTracksTextView = false
        view.textContainer?.containerSize = NSSize(width: 10_000_000, height: 10_000_000)
        view.isHorizontallyResizable = true; view.isVerticallyResizable = true
        view.delegate = context.coordinator
        install(view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ view: NativeFormulaTextView, context: Context) {
        context.coordinator.parent = self
        install(view, coordinator: context.coordinator)
    }

    private func install(_ view: NativeFormulaTextView, coordinator: Coordinator) {
        view.sharedUndoManager = undoManager
        view.showsEmptySlot = showsEmptySlot
        view.configure(fontSize: fontSize)
        view.setAccessibilityLabel(label)
        view.onCommittedText = { [weak coordinator] value in
            guard let parent = coordinator?.parent else { return }
            if !parent.keyboard.replaceSelectedStructure(with: value, from: parent.id) { coordinator?.parent.text = value }
        }
        view.onComposition = { [weak coordinator] value in
            guard let parent = coordinator?.parent else { return }
            parent.keyboard.setComposing(value, id: parent.id)
        }
        view.onFocus = { [weak coordinator] value in
            guard let parent = coordinator?.parent else { return }
            if value { parent.keyboard.becameFocused(parent.id) }
            else if parent.keyboard.focusedID == parent.id { parent.keyboard.focusedID = nil }
        }
        view.onNavigate = { [weak coordinator] direction, offset in
            guard let parent = coordinator?.parent else { return false }
            return parent.keyboard.navigate(from: parent.id, direction: direction, caretOffset: offset)
        }
        view.onSelectionChanged = { [weak coordinator] range in
            guard let parent = coordinator?.parent else { return }
            parent.keyboard.recordSelection(id: parent.id, range: range)
        }
        view.onExtendSelection = { [weak coordinator] direction in
            guard let parent = coordinator?.parent else { return false }
            return parent.keyboard.extendSelection(from: parent.id, direction: direction)
        }
        view.onSelectParent = { [weak coordinator] in
            guard let parent = coordinator?.parent else { return false }
            return parent.keyboard.selectParent(from: parent.id)
        }
        view.onSelectAllStructure = { [weak coordinator] in
            guard let parent = coordinator?.parent else { return false }
            return parent.keyboard.selectAll(from: parent.id)
        }
        view.onClearStructuralSelection = { [weak coordinator] in
            guard let keyboard = coordinator?.parent.keyboard, keyboard.selectedStructureID != nil else { return false }
            keyboard.clearStructuralSelection(announceCancellation: true); return true
        }
        view.onDeleteStructure = { [weak coordinator] in coordinator?.parent.keyboard.deleteSelectedStructure() ?? false }
        view.onCopyStructure = { [weak coordinator] pasteboard in
            guard let keyboard = coordinator?.parent.keyboard, keyboard.selectedStructureID != nil else { return false }
            do { return try keyboard.copySelectedStructure(to: pasteboard) }
            catch { keyboard.reportError?(error.localizedDescription) }
            return true
        }
        view.onPasteFormula = { [weak coordinator] text, format, range in
            guard let parent = coordinator?.parent else { return false }
            return parent.keyboard.paste(text, format: format, at: FormulaTextSelection(id: parent.id, range: range))
        }
        view.onTemplate = { [weak coordinator] kind in coordinator?.parent.keyboard.requestTemplate(kind) }
        view.applyModelText(text)
        keyboard.register(view, id: id)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NativeFormulaTextView, context: Context) -> CGSize? { nsView.intrinsicContentSize }
    static func dismantleNSView(_ view: NativeFormulaTextView, coordinator: Coordinator) {
        coordinator.parent.keyboard.unregister(view, id: coordinator.parent.id)
        view.onCommittedText = nil; view.onComposition = nil; view.onFocus = nil; view.onNavigate = nil
        view.onExtendSelection = nil; view.onSelectParent = nil; view.onSelectAllStructure = nil
        view.onClearStructuralSelection = nil; view.onDeleteStructure = nil; view.onCopyStructure = nil
        view.onPasteFormula = nil; view.onTemplate = nil; view.onSelectionChanged = nil
    }
    @MainActor final class Coordinator: FormulaFieldDelegate {
        var parent: NativeFormulaField
        init(_ parent: NativeFormulaField) { self.parent = parent; super.init() }
    }
}

struct NativeFormulaSourceEditor: NSViewRepresentable {
    @Binding var text: String
    let revision: UInt64
    var undoManager: UndoManager?
    var composing: (Bool) -> Void
    var knownFunctions = MathEngine.builtinFunctionNames
    var customFunctions: Set<String> = []
    var reportError: (String) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        let view = NativeFormulaTextView(frame: .zero)
        view.allowsLineBreaks = true
        view.showsEmptySlot = false
        view.isHorizontallyResizable = false; view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.containerSize = NSSize(width: 0, height: 10_000_000)
        view.delegate = context.coordinator
        scroll.documentView = view
        install(view, coordinator: context.coordinator)
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        if let view = scroll.documentView as? NativeFormulaTextView { install(view, coordinator: context.coordinator) }
    }
    private func install(_ view: NativeFormulaTextView, coordinator: Coordinator) {
        view.sharedUndoManager = undoManager
        view.configure(fontSize: NSFont.systemFontSize, monospaced: true)
        view.setAccessibilityLabel("公式源表达式")
        view.setAccessibilityIdentifier("formula.source.input")
        view.onCommittedText = { [weak coordinator] value in coordinator?.parent.text = value }
        view.onComposition = { [weak coordinator] value in coordinator?.parent.composing(value) }
        view.onPasteFormula = { [weak coordinator, weak view] text, format, range in
            guard let parent = coordinator?.parent, let view else { return false }
            do {
                let source = try FormulaClipboard.importedSource(text, format: format, knownFunctions: parent.knownFunctions, customFunctions: parent.customFunctions)
                view.insertText(source, replacementRange: range)
            } catch { parent.reportError(error.localizedDescription) }
            return true
        }
        view.applySourceModelText(text, revision: revision)
    }
    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        if let view = scroll.documentView as? NativeFormulaTextView { view.onCommittedText = nil; view.onComposition = nil; view.onPasteFormula = nil }
        coordinator.parent.composing(false)
    }
    @MainActor final class Coordinator: FormulaFieldDelegate {
        var parent: NativeFormulaSourceEditor
        init(_ parent: NativeFormulaSourceEditor) { self.parent = parent; super.init() }
    }
}
#endif
