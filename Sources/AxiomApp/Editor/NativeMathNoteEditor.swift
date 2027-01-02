#if os(macOS)
import SwiftUI
import AppKit
import AxiomDocument
import AxiomMath
import AxiomAutomation

struct NativeMathNoteEditor: NSViewRepresentable {
    @Binding var source: String
    var values: [String: MathNoteValue]
    var parsedFormulas: [String: MathExpression]
    var command: MathNoteCommand?
    var colorScheme: ColorScheme
    var undoManager: UndoManager?
    var customFunctions: Set<String> = []
    var requestEdit: (MathNoteEdit) -> Void
    var reportMessage: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        container.widthTracksTextView = true
        let text = MathNoteTextView(frame: .zero, textContainer: container)
        text.delegate = context.coordinator
        text.documentUndoManager = undoManager
        text.isEditable = true
        text.isSelectable = true
        text.isRichText = true
        text.importsGraphics = false
        text.allowsUndo = false // The shared document records every source edit.
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.minSize = .zero
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.textContainerInset = NSSize(width: 8, height: 8)
        text.drawsBackground = false
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.usesFindBar = true
        text.setAccessibilityLabel("数学笔记，支持行内公式与动态变量")
        text.setAccessibilityHelp("双击公式或使用编辑所选公式按钮修改。复制会保留可编辑的公式源文本。")
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.documentView = text
        context.coordinator.textView = text
        context.coordinator.install(source: source, preserving: NSRange(location: 0, length: 0))
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let text = coordinator.textView else { return }
        text.documentUndoManager = undoManager
        if scroll.contentSize.width > 0 { text.setFrameSize(NSSize(width: scroll.contentSize.width, height: max(scroll.contentSize.height, text.frame.height))) }
        if !text.hasMarkedText(), coordinator.lastSource != source || coordinator.lastValues != values || coordinator.lastFormulas != parsedFormulas || coordinator.lastScheme != colorScheme || coordinator.lastCustomFunctions != customFunctions {
            coordinator.install(source: source, preserving: text.sourceRange(for: text.selectedRange()))
        }
        if let command, command.id != coordinator.lastCommand {
            coordinator.lastCommand = command.id
            Task { @MainActor [weak coordinator] in
                switch command.kind {
                case .insertFormula: coordinator?.beginInsert(.inlineFormula)
                case .insertValue: coordinator?.beginInsert(.value)
                case .editSelection: coordinator?.editSelection()
                }
            }
        }
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NativeMathNoteEditor
        weak var textView: MathNoteTextView?
        var lastSource = ""
        var lastValues: [String: MathNoteValue] = [:]
        var lastFormulas: [String: MathExpression] = [:]
        var lastCustomFunctions: Set<String> = []
        var lastScheme = ColorScheme.light
        var lastCommand: UUID?
        private var installing = false

        init(parent: NativeMathNoteEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard !installing, let text = textView, !text.hasMarkedText(), let storage = text.textStorage else { return }
            let selection = text.sourceRange(for: text.selectedRange())
            let source = MathNoteTextView.serialize(storage)
            lastSource = source
            parent.source = source
            install(source: source, preserving: selection)
        }

        func textView(_ textView: NSTextView, doubleClickedOn cell: any NSTextAttachmentCellProtocol, in cellFrame: NSRect, at charIndex: Int) {
            editAttachment(at: charIndex)
        }

        func install(source: String, preserving selection: NSRange) {
            guard let text = textView, !text.hasMarkedText() else { return }
            installing = true
            defer { installing = false }
            let rendered = NSMutableAttributedString(string: "")
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 5
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 15),
                .foregroundColor: NSColor.textColor,
                .paragraphStyle: paragraph
            ]
            var positions: [(source: NSRange, display: NSRange, token: Bool)] = []
            for run in MathNoteMarkup.runs(source) {
                let start = rendered.length
                if let kind = run.kind {
                    let value = parent.values[run.expression]
                    let image = attachmentImage(run, value: value)
                    let attachment = MathNoteAttachment(original: run.original, expression: run.expression, kind: kind, image: image)
                    let valueText = NSMutableAttributedString(attachment: attachment)
                    valueText.addAttributes(attributes, range: NSRange(location: 0, length: valueText.length))
                    valueText.addAttribute(.toolTip, value: value?.text ?? run.expression, range: NSRange(location: 0, length: valueText.length))
                    rendered.append(valueText)
                } else {
                    rendered.append(NSAttributedString(string: run.original, attributes: attributes))
                }
                positions.append((run.range, NSRange(location: start, length: rendered.length - start), run.kind != nil))
            }
            func displayOffset(_ sourceOffset: Int) -> Int {
                let offset = max(0, min((source as NSString).length, sourceOffset))
                for position in positions where offset <= NSMaxRange(position.source) {
                    if position.token { return offset >= NSMaxRange(position.source) ? NSMaxRange(position.display) : position.display.location }
                    return position.display.location + max(0, offset - position.source.location)
                }
                return rendered.length
            }
            text.textStorage?.setAttributedString(rendered)
            text.typingAttributes = attributes
            let start = displayOffset(selection.location), end = displayOffset(NSMaxRange(selection))
            text.setSelectedRange(NSRange(location: start, length: max(0, end - start)))
            lastSource = source
            lastValues = parent.values
            lastFormulas = parent.parsedFormulas
            lastScheme = parent.colorScheme
            lastCustomFunctions = parent.customFunctions
        }

        private func attachmentImage(_ run: MathNoteRun, value: MathNoteValue?) -> NSImage? {
            let content: AnyView
            if run.kind == .value {
                let text = value.map { $0.isError ? "\(run.expression) = ?" : "\(run.expression) = \($0.text)" } ?? "\(run.expression) …"
                content = AnyView(Text(text).font(.system(size: 15, design: .monospaced))
                    .foregroundStyle(value?.isError == true ? Color.red : Color.accentColor)
                    .padding(.horizontal, 5).padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 4)))
            } else if let expression = parent.parsedFormulas[run.expression] {
                content = AnyView(MathFormulaDisplay(expression: expression, size: run.kind == .displayedFormula ? 22 : 18,
                                                    inline: run.kind == .inlineFormula,
                                                    customFunctions: parent.customFunctions.union(WorkspaceEvaluator.declaredFunctionName(in: run.expression).map { [$0] } ?? []))
                    .padding(.horizontal, 3).padding(.vertical, 2))
            } else {
                content = AnyView(Text(run.expression.isEmpty ? "□" : run.expression)
                    .font(.system(size: 16, design: .serif)).foregroundStyle(.secondary).padding(3))
            }
            let renderer = ImageRenderer(content: content.environment(\.colorScheme, parent.colorScheme))
            renderer.scale = textView?.window?.backingScaleFactor ?? 2
            let image = renderer.nsImage
            image?.accessibilityDescription = run.kind == .value
                ? "动态值 \(run.expression)，\(value?.text ?? "正在计算")" : "公式 \(run.expression)"
            return image
        }

        func beginInsert(_ kind: MathNoteTokenKind) {
            guard let text = textView, let storage = text.textStorage else { return }
            let selection = text.selectedRange()
            let original = MathNoteTextView.serialize(storage.attributedSubstring(from: selection))
            let edit = MathNoteSourceEdit(source: MathNoteTextView.serialize(storage),
                                          range: text.sourceRange(for: selection), original: original)
            parent.requestEdit(MathNoteEdit(sourceEdit: edit, kind: kind, expression: original))
        }

        func editSelection() {
            guard let text = textView, let storage = text.textStorage else { return }
            let selection = text.selectedRange()
            if selection.location < storage.length,
               storage.attribute(.attachment, at: selection.location, effectiveRange: nil) is MathNoteAttachment {
                editAttachment(at: selection.location)
            } else if selection.location > 0,
                      storage.attribute(.attachment, at: selection.location - 1, effectiveRange: nil) is MathNoteAttachment {
                editAttachment(at: selection.location - 1)
            } else { parent.reportMessage("将插入点放在公式或变量标记旁，再选择“编辑所选公式”；也可以双击该标记。") }
        }

        private func editAttachment(at index: Int) {
            guard let text = textView, let storage = text.textStorage, index >= 0, index < storage.length,
                  let attachment = storage.attribute(.attachment, at: index, effectiveRange: nil) as? MathNoteAttachment else { return }
            let edit = MathNoteSourceEdit(source: MathNoteTextView.serialize(storage),
                                          range: text.sourceRange(for: NSRange(location: index, length: 1)), original: attachment.original)
            parent.requestEdit(MathNoteEdit(sourceEdit: edit, kind: attachment.tokenKind, expression: attachment.expression))
        }
    }
}

@MainActor final class MathNoteTextView: NSTextView {
    weak var documentUndoManager: UndoManager?
    override var undoManager: UndoManager? { documentUndoManager ?? super.undoManager }
    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

    override func writeSelection(to pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .string, let storage = textStorage else { return false }
        return pasteboard.setString(Self.serialize(storage.attributedSubstring(from: selectedRange())), forType: .string)
    }

    func sourceRange(for displayedRange: NSRange) -> NSRange {
        guard let storage = textStorage else { return NSRange(location: 0, length: 0) }
        let start = max(0, min(storage.length, displayedRange.location))
        let end = max(start, min(storage.length, NSMaxRange(displayedRange)))
        let prefix = Self.serialize(storage.attributedSubstring(from: NSRange(location: 0, length: start))) as NSString
        let selected = Self.serialize(storage.attributedSubstring(from: NSRange(location: start, length: end - start))) as NSString
        return NSRange(location: prefix.length, length: selected.length)
    }

    static func serialize(_ text: NSAttributedString) -> String {
        var source = ""
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { attachment, range, _ in
            if let attachment = attachment as? MathNoteAttachment { source += attachment.original }
            else { source += (text.string as NSString).substring(with: range) }
        }
        return source
    }
}

@MainActor final class MathNoteAttachment: NSTextAttachment {
    let original: String
    let expression: String
    let tokenKind: MathNoteTokenKind

    init(original: String, expression: String, kind: MathNoteTokenKind, image: NSImage?) {
        self.original = original
        self.expression = expression
        tokenKind = kind
        super.init(data: nil, ofType: nil)
        attachmentCell = NSTextAttachmentCell(imageCell: image)
    }

    required init?(coder: NSCoder) {
        guard let original = coder.decodeObject(of: NSString.self, forKey: "AxiomSource") as String?,
              let expression = coder.decodeObject(of: NSString.self, forKey: "AxiomExpression") as String?,
              let rawKind = coder.decodeObject(of: NSString.self, forKey: "AxiomKind") as String?,
              let kind = MathNoteTokenKind(rawValue: rawKind) else { return nil }
        self.original = original
        self.expression = expression
        tokenKind = kind
        super.init(coder: coder)
    }

    override func encode(with coder: NSCoder) {
        super.encode(with: coder)
        coder.encode(original, forKey: "AxiomSource")
        coder.encode(expression, forKey: "AxiomExpression")
        coder.encode(tokenKind.rawValue, forKey: "AxiomKind")
    }
}
#endif
