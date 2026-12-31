import AppKit
import NotesCore

/// The text storage always contains the original Markdown. Presentation never rewrites it.
public final class MarkdownTextView: NSTextView, NSTextViewDelegate, NSLayoutManagerDelegate {
    public var onTextChange: ((String) -> Void)?
    public override var isEditable: Bool {
        didSet {
            taskButtons.values.forEach { $0.isEnabled = isEditable }
            commandMenu.update()
        }
    }
    public var isShowingCommandMenu: Bool { commandMenu.isVisible }
    lazy var commandMenu = MarkdownCommandController(editor: self)
    public var showsSource = false {
        didSet { if oldValue != showsSource { refreshPresentation() } }
    }
    public var bodyFontSize: CGFloat {
        get { preferredBodyFontSize }
        set {
            let size = newValue.isFinite ? min(32, max(12, newValue)) : 16
            guard preferredBodyFontSize != size else { return }
            preferredBodyFontSize = size
            refreshPresentation(reparse: false)
            if !hasMarkedText() { sizeToFit() }
        }
    }

    private var preferredBodyFontSize: CGFloat = 16
    private var textScale: CGFloat { bodyFontSize / 16 }
    private var document = MarkdownDocument("")
    private var hiddenSyntax: [NSRange] = []
    private var taskButtons: [Int: TaskCheckbox] = [:]
    private var isApplyingPresentation = false
    private let ink = NSColor(white: 0.92, alpha: 1)
    private let secondaryInk = NSColor(white: 0.58, alpha: 1)

    public init() {
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        super.init(frame: .zero, textContainer: container)
        manager.delegate = self
        delegate = self
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        drawsBackground = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        minSize = .zero
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        textContainerInset = NSSize(width: 0, height: 8)
        font = .systemFont(ofSize: 16)
        textColor = ink
        insertionPointColor = .white
        selectedTextAttributes = [.backgroundColor: NSColor(white: 0.25, alpha: 1)]
        setAccessibilityLabel("Текст заметки")
        refreshPresentation()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public func loadSource(_ source: String, resetSelection: Bool = false) {
        commandMenu.reset()
        let selection = selectedRange()
        string = source
        let length = (source as NSString).length
        setSelectedRange(resetSelection ? NSRange(location: 0, length: 0) : NSRange(
            location: min(selection.location, length),
            length: min(selection.length, max(0, length - selection.location))
        ))
        refreshPresentation()
    }

    public func textDidChange(_ notification: Notification) {
        guard !isApplyingPresentation else { return }
        refreshPresentation()
        onTextChange?(string)
    }

    public func textViewDidChangeSelection(_ notification: Notification) {
        guard !isApplyingPresentation else { return }
        refreshPresentation(reparse: false)
    }

    public override func unmarkText() {
        super.unmarkText()
        refreshPresentation()
    }

    public override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        commandMenu.reset()
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }

    @objc public func toggleCurrentTask(_ sender: Any?) {
        let location = selectedRange().location
        guard let task = document.tasks.first(where: {
            NSLocationInRange(location, $0.lineRange) ||
                location == (string as NSString).length && NSMaxRange($0.contentRange) == location
        }) else { return }
        toggleTask(at: task.stateRange.location)
    }

    public override func keyDown(with event: NSEvent) {
        if commandMenu.handle(event) { return }
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.keyCode == 36 {
            toggleCurrentTask(nil)
            return
        }
        super.keyDown(with: event)
    }

    public override func deleteBackward(_ sender: Any?) {
        let selection = selectedRange()
        if !showsSource, !hasMarkedText(), selection.length == 0,
           let task = document.tasks.first(where: { $0.contentRange.location == selection.location }) {
            replaceSource(in: task.prefixRange, with: "", selection: NSRange(location: task.prefixRange.location, length: 0))
            return
        }
        super.deleteBackward(sender)
    }

    public override func insertNewline(_ sender: Any?) {
        let selection = selectedRange()
        guard !showsSource, selection.length == 0, !hasMarkedText(),
              let task = document.tasks.first(where: {
                  selection.location >= $0.contentRange.location && selection.location <= NSMaxRange($0.contentRange)
              }) else {
            super.insertNewline(sender)
            return
        }
        let source = string as NSString
        let label = source.substring(with: task.contentRange)
        if label.trimmingCharacters(in: .whitespaces).isEmpty {
            replaceSource(in: task.prefixRange, with: "", selection: NSRange(location: task.prefixRange.location, length: 0))
        } else {
            let leadingRange = NSRange(location: task.lineRange.location,
                                       length: task.prefixRange.location - task.lineRange.location)
            let marker: String
            if let line = document.lines.first(where: { $0.fullRange.location == task.lineRange.location }),
               case .ordered(let number) = line.listKind {
                let next = number.addingReportingOverflow(1)
                marker = "\(next.overflow ? number : next.partialValue)."
            } else {
                marker = String(source.substring(with: task.prefixRange).first ?? "-")
            }
            let prefix = source.substring(with: leadingRange) + marker + " [ ] "
            let inserted = "\n" + prefix
            replaceSource(in: selection, with: inserted,
                          selection: NSRange(location: selection.location + (inserted as NSString).length, length: 0))
        }
    }

    private func toggleTask(at location: Int) {
        guard let task = document.tasks.first(where: { $0.stateRange.location == location }) else { return }
        replaceSource(in: task.stateRange, with: task.isChecked ? " " : "x", selection: selectedRange())
    }

    func applyMarkdownCommand(_ edit: MarkdownCommandEdit) {
        replaceSource(in: edit.range, with: edit.replacement, selection: edit.selection, actionName: "Вставить Markdown")
        scrollRangeToVisible(edit.selection)
    }

    private func replaceSource(in range: NSRange, with replacement: String, selection: NSRange,
                               actionName: String = "Изменить задачу") {
        guard isEditable, !hasMarkedText() else { return }
        breakUndoCoalescing()
        guard shouldChangeText(in: range, replacementString: replacement) else { return }
        textStorage?.replaceCharacters(in: range, with: replacement)
        setSelectedRange(selection)
        didChangeText()
        breakUndoCoalescing()
        undoManager?.setActionName(actionName)
    }

    private func refreshPresentation(reparse: Bool = true) {
        guard !isApplyingPresentation, !hasMarkedText(), let storage = textStorage else { return }
        isApplyingPresentation = true
        defer { isApplyingPresentation = false }
        if reparse || document.source != string { document = MarkdownDocument(string) }
        let fullRange = NSRange(location: 0, length: storage.length)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5 * textScale
        paragraph.minimumLineHeight = 22 * textScale
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: bodyFontSize), .foregroundColor: ink, .paragraphStyle: paragraph
        ]
        storage.beginEditing()
        storage.setAttributes(base, range: fullRange)
        var hidden: [NSRange] = []
        if !showsSource {
            let selection = selectedRange()
            for line in document.lines {
                let active = isActive(line, selection: selection)
                if let level = line.headingLevel {
                    let sizes: [CGFloat] = [26, 23, 20, 18, 17, 16]
                    storage.addAttribute(.font, value: NSFont.systemFont(ofSize: sizes[min(5, level - 1)] * textScale, weight: .semibold), range: line.contentRange)
                }
                if line.isCodeBlock {
                    storage.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: 14 * textScale, weight: .regular), range: line.contentRange)
                }
                if line.quoteDepth > 0 {
                    storage.addAttribute(.foregroundColor, value: NSColor(white: 0.72, alpha: 1), range: line.contentRange)
                }
                if !active {
                    // Quote prefixes collapse independently of list markers, which remain visible.
                    hidden.append(contentsOf: line.listKind == nil
                                  ? line.syntaxRanges : Array(line.syntaxRanges.prefix(line.quoteDepth)))
                }
                for syntax in line.syntaxRanges {
                    storage.addAttribute(.foregroundColor, value: secondaryInk, range: syntax)
                }
                if let task = document.tasks.first(where: { $0.lineRange.location == line.fullRange.location }) {
                    if !active {
                        let style = paragraph.mutableCopy() as! NSMutableParagraphStyle
                        let indent = indentation(for: line)
                        style.firstLineHeadIndent = indent + max(22, 24 * textScale)
                        style.headIndent = indent + max(22, 24 * textScale)
                        storage.addAttribute(.paragraphStyle, value: style, range: line.fullRange)
                        // An empty task keeps one invisible source glyph to give TextKit a row anchor.
                        let prefixLength = task.contentRange.location - line.contentRange.location
                        hidden.append(NSRange(location: line.contentRange.location,
                                              length: max(0, prefixLength - (task.contentRange.length == 0 ? 1 : 0))))
                        if task.contentRange.length == 0, prefixLength > 0 {
                            storage.addAttribute(.foregroundColor, value: NSColor.clear,
                                                 range: NSRange(location: task.contentRange.location - 1, length: 1))
                        }
                    }
                    if task.isChecked {
                        storage.addAttributes([.foregroundColor: secondaryInk,
                                               .strikethroughStyle: NSUnderlineStyle.single.rawValue], range: task.contentRange)
                    }
                }
            }
            for span in document.spans {
                switch span.kind {
                case .strong: addFontTrait(.boldFontMask, in: span.contentRange, storage: storage)
                case .emphasis: addFontTrait(.italicFontMask, in: span.contentRange, storage: storage)
                case .strikethrough:
                    storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: span.contentRange)
                case .code:
                    storage.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: 14 * textScale, weight: .regular), range: span.contentRange)
                case .link:
                    storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: span.contentRange)
                }
                let line = document.lines.first { NSLocationInRange(span.contentRange.location, $0.fullRange) }
                if let line, !isActive(line, selection: selection) { hidden.append(contentsOf: span.syntaxRanges) }
                for syntax in span.syntaxRanges {
                    storage.addAttribute(.foregroundColor, value: secondaryInk, range: syntax)
                }
            }
        }
        storage.endEditing()
        typingAttributes = base
        defaultParagraphStyle = paragraph
        let hiddenChanged = hiddenSyntax != hidden
        hiddenSyntax = hidden
        if hiddenChanged, fullRange.length > 0 {
            layoutManager?.invalidateGlyphs(forCharacterRange: fullRange, changeInLength: 0, actualCharacterRange: nil)
        }
        synchronizeTaskButtons()
        commandMenu.update()
        needsLayout = true
        needsDisplay = true
    }

    private func isActive(_ line: MarkdownLine, selection: NSRange) -> Bool {
        if selection.length == 0 {
            return selection.location >= line.fullRange.location &&
                (selection.location < NSMaxRange(line.fullRange) || line.fullRange.length == 0 ||
                 NSMaxRange(line.contentRange) == (string as NSString).length && selection.location == NSMaxRange(line.fullRange))
        }
        return NSIntersectionRange(line.fullRange, selection).length > 0
    }

    private func indentation(for line: MarkdownLine) -> CGFloat {
        let source = (string as NSString).substring(with: line.contentRange)
        var indent: CGFloat = CGFloat(line.quoteDepth) * 14
        for character in source {
            if character == " " { indent += 4 }
            else if character == "\t" { indent += 16 }
            else { break }
        }
        return indent * textScale
    }

    private func addFontTrait(_ trait: NSFontTraitMask, in range: NSRange, storage: NSTextStorage) {
        storage.enumerateAttribute(.font, in: range) { value, run, _ in
            guard let font = value as? NSFont else { return }
            storage.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: trait), range: run)
        }
    }

    public func layoutManager(_ layoutManager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                              properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
                              characterIndexes: UnsafePointer<Int>, font: NSFont, forGlyphRange glyphRange: NSRange) -> Int {
        guard !hiddenSyntax.isEmpty else { return 0 }
        var properties = Array(UnsafeBufferPointer(start: props, count: glyphRange.length))
        var changed = false
        for index in 0..<glyphRange.length where hiddenSyntax.contains(where: { NSLocationInRange(characterIndexes[index], $0) }) {
            properties[index].insert(.null)
            changed = true
        }
        guard changed else { return 0 }
        properties.withUnsafeBufferPointer { buffer in
            layoutManager.setGlyphs(glyphs, properties: buffer.baseAddress!, characterIndexes: characterIndexes, font: font, forGlyphRange: glyphRange)
        }
        return glyphRange.length
    }

    private func synchronizeTaskButtons() {
        let selection = selectedRange()
        let tasks = showsSource ? [] : document.tasks.filter { task in
            guard let line = document.lines.first(where: { $0.fullRange.location == task.lineRange.location }) else { return false }
            return !isActive(line, selection: selection)
        }
        let locations = Set(tasks.map { $0.stateRange.location })
        for (location, button) in taskButtons where !locations.contains(location) {
            button.removeFromSuperview()
            taskButtons.removeValue(forKey: location)
        }
        for task in tasks {
            let location = task.stateRange.location
            let button = taskButtons[location] ?? {
                let button = TaskCheckbox(checkboxWithTitle: "", target: self, action: #selector(clickedTask(_:)))
                button.tag = location
                addSubview(button)
                taskButtons[location] = button
                return button
            }()
            button.state = task.isChecked ? .on : .off
            button.isEnabled = isEditable
            let label = (string as NSString).substring(with: task.contentRange)
            button.setAccessibilityLabel(label.isEmpty ? "Задача без текста" : label)
            button.setAccessibilityHelp("Отметить или снять отметку задачи. Command + Return в строке задачи.")
            button.needsDisplay = true
        }
    }

    @objc private func clickedTask(_ sender: NSButton) { toggleTask(at: sender.tag) }

    public override func layout() {
        super.layout()
        guard let layoutManager, let textContainer else { return }
        layoutManager.ensureLayout(for: textContainer)
        for task in document.tasks {
            guard let button = taskButtons[task.stateRange.location],
                  task.prefixRange.location < (string as NSString).length,
                  let line = document.lines.first(where: { $0.fullRange.location == task.lineRange.location }) else { continue }
            let anchor = task.contentRange.length > 0 ? task.contentRange.location : task.contentRange.location - 1
            let glyph = layoutManager.glyphIndexForCharacter(at: anchor)
            let row = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let controlSize = max(20, 22 * textScale)
            button.frame = NSRect(x: textContainerOrigin.x + indentation(for: line),
                                  y: textContainerOrigin.y + row.minY + max(0, (row.height - controlSize) / 2),
                                  width: controlSize, height: controlSize)
        }
        commandMenu.reposition()
    }

    public override func accessibilityChildren() -> [Any]? {
        var children = super.accessibilityChildren() ?? []
        for button in taskButtons.sorted(by: { $0.key < $1.key }).map(\.value) {
            if !children.contains(where: { ($0 as AnyObject) === button }) { children.append(button) }
        }
        return children
    }
}

/// A native checkbox retains its accessibility role and keyboard behavior with a monochrome face.
private final class TaskCheckbox: NSButton {
    override func draw(_ dirtyRect: NSRect) {
        let scale = bounds.width / 22
        let square = bounds.insetBy(dx: 3.5 * scale, dy: 3.5 * scale)
        let path = NSBezierPath(roundedRect: square, xRadius: 3 * scale, yRadius: 3 * scale)
        let checked = state == .on
        (checked ? NSColor(white: isHighlighted ? 0.7 : 0.92, alpha: 1) : .black).setFill()
        path.fill()
        NSColor(white: isHighlighted ? 1 : 0.65, alpha: 1).setStroke()
        path.lineWidth = 1
        path.stroke()
        if checked {
            let tick = NSBezierPath()
            func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
                NSPoint(x: x * scale, y: isFlipped ? y * scale : bounds.height - y * scale)
            }
            tick.move(to: point(7, 11))
            tick.line(to: point(10, 14))
            tick.line(to: point(15.5, 8))
            tick.lineWidth = 1.8 * scale
            tick.lineCapStyle = .round
            tick.lineJoinStyle = .round
            NSColor.black.setStroke()
            tick.stroke()
        }
        if window?.firstResponder === self {
            NSColor(white: 0.8, alpha: 1).setStroke()
            let focus = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
            focus.lineWidth = 1
            focus.stroke()
        }
    }
}
