#if os(macOS)
import AppKit
import SwiftUI
import Observation

@MainActor @Observable
final class FormulaKeyboardController {
    var focusedID: UUID?
    private(set) var composingIDs: Set<UUID> = []
    var isComposing: Bool { !composingIDs.isEmpty }
    @ObservationIgnored private var tree = FormulaTree.atom()
    @ObservationIgnored private var fields: [UUID: WeakFormulaField] = [:]
    @ObservationIgnored private var pending: FormulaNavigationTarget?

    func configure(_ tree: FormulaTree) {
        self.tree = tree
        let valid = Set(tree.atomIDs)
        fields = fields.filter { valid.contains($0.key) && $0.value.value != nil }
        composingIDs.formIntersection(valid)
        if let focusedID, !valid.contains(focusedID) {
            self.focusedID = nil
            if let first = tree.firstAtomID { pending = FormulaNavigationTarget(id: first, caret: .end) }
        }
    }

    func register(_ field: NativeFormulaTextView, id: UUID) {
        fields[id] = WeakFormulaField(field)
        if let pending, pending.id == id {
            Task { @MainActor [weak self, weak field] in
                guard let self, let field, self.fields[id]?.value === field, self.pending?.id == id else { return }
                self.focus(pending)
            }
        }
    }

    func unregister(_ field: NativeFormulaTextView, id: UUID) {
        guard fields[id]?.value === field else { return }
        fields.removeValue(forKey: id)
        composingIDs.remove(id)
        if focusedID == id { focusedID = nil }
    }

    func setComposing(_ value: Bool, id: UUID) {
        if value { composingIDs.insert(id) } else { composingIDs.remove(id) }
    }

    @discardableResult func navigate(from id: UUID, direction: FormulaNavigationDirection, caretOffset: Int) -> Bool {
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
        switch target.caret { case .start: location = 0; case .end: location = length; case .offset(let value): location = min(max(0, value), length) }
        field.setSelectedRange(NSRange(location: field.validCaretBoundary(location), length: 0))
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
    var allowsLineBreaks = false
    var showsEmptySlot = true
    var wantsInitialFocus = false
    private var inputDepth = 0
    private var applyingModel = false
    private var publishedText = ""
    private var previousComposition = false
    private var configuredFontSize: CGFloat?
    private var configuredMonospaced = false
    override var undoManager: UndoManager? { sharedUndoManager ?? super.undoManager }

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
        publishCompletedEdit()
    }

    override func unmarkText() {
        performAppKitEdit { super.unmarkText() }
        publishCompletedEdit()
    }

    override func deleteBackward(_ sender: Any?) {
        performAppKitEdit { super.deleteBackward(sender) }
        publishCompletedEdit()
    }

    override func deleteForward(_ sender: Any?) {
        performAppKitEdit { super.deleteForward(sender) }
        publishCompletedEdit()
    }

    override func cut(_ sender: Any?) {
        performAppKitEdit { super.cut(sender) }
        publishCompletedEdit()
    }

    override func paste(_ sender: Any?) {
        performAppKitEdit { super.paste(sender) }
        publishCompletedEdit()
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
        case "undo:", "redo:": super.doCommand(by: selector)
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
        return super.validateMenuItem(menuItem)
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if let allowed = validateHistoryAction(item.action) { return allowed }
        return super.validateUserInterfaceItem(item)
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

    private func publishCompletedEdit() {
        guard !applyingModel, inputDepth == 0 else { return }
        if !hasMarkedText(), publishedText != string {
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

    /// Only unmodified arrows at field/line boundaries cross mathematical slots.
    /// Shift-selection and IME candidate navigation stay entirely with AppKit.
    func handleCommand(_ selector: Selector) -> Bool {
        guard !hasMarkedText(), inputDepth == 0 else { return false }
        let selected = selectedRange(), length = (string as NSString).length
        let offset = min(max(0, selected.location == NSNotFound ? 0 : selected.location), length)
        switch NSStringFromSelector(selector) {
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
}

struct NativeFormulaField: NSViewRepresentable {
    @Binding var text: String
    var id: UUID
    var fontSize: CGFloat
    var label: String
    var keyboard: FormulaKeyboardController
    var undoManager: UndoManager?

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
        view.configure(fontSize: fontSize)
        view.setAccessibilityLabel(label)
        view.onCommittedText = { [weak coordinator] value in coordinator?.parent.text = value }
        view.onComposition = { [weak coordinator] value in
            guard let parent = coordinator?.parent else { return }
            parent.keyboard.setComposing(value, id: parent.id)
        }
        view.onFocus = { [weak coordinator] value in
            guard let parent = coordinator?.parent else { return }
            if value { parent.keyboard.focusedID = parent.id }
            else if parent.keyboard.focusedID == parent.id { parent.keyboard.focusedID = nil }
        }
        view.onNavigate = { [weak coordinator] direction, offset in
            guard let parent = coordinator?.parent else { return false }
            return parent.keyboard.navigate(from: parent.id, direction: direction, caretOffset: offset)
        }
        view.applyModelText(text)
        keyboard.register(view, id: id)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NativeFormulaTextView, context: Context) -> CGSize? { nsView.intrinsicContentSize }
    static func dismantleNSView(_ view: NativeFormulaTextView, coordinator: Coordinator) {
        coordinator.parent.keyboard.unregister(view, id: coordinator.parent.id)
        view.onCommittedText = nil; view.onComposition = nil; view.onFocus = nil; view.onNavigate = nil
    }
    @MainActor final class Coordinator: FormulaFieldDelegate {
        var parent: NativeFormulaField
        init(_ parent: NativeFormulaField) { self.parent = parent; super.init() }
    }
}

struct NativeFormulaSourceEditor: NSViewRepresentable {
    @Binding var text: String
    var undoManager: UndoManager?
    var composing: (Bool) -> Void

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
        view.onCommittedText = { [weak coordinator] value in coordinator?.parent.text = value }
        view.onComposition = { [weak coordinator] value in coordinator?.parent.composing(value) }
        view.applyModelText(text)
    }
    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        if let view = scroll.documentView as? NativeFormulaTextView { view.onCommittedText = nil; view.onComposition = nil }
        coordinator.parent.composing(false)
    }
    @MainActor final class Coordinator: FormulaFieldDelegate {
        var parent: NativeFormulaSourceEditor
        init(_ parent: NativeFormulaSourceEditor) { self.parent = parent; super.init() }
    }
}
#endif
