import AppKit
import NotesCore

@MainActor
final class MarkdownCommandController: NSObject {
    private weak var editor: MarkdownTextView?
    private let menu = MarkdownCommandMenu()
    private var context: MarkdownCommandContext?
    private var commands: [MarkdownCommand] = []
    private var selectedIndex = 0
    private var dismissedSource: String?
    private var dismissedSelection: NSRange?
    private weak var observedClipView: NSClipView?

    var isVisible: Bool { menu.superview != nil }
    var visibleCommands: [MarkdownCommand] { commands }
    var selectedCommand: MarkdownCommand? { commands.indices.contains(selectedIndex) ? commands[selectedIndex] : nil }

    init(editor: MarkdownTextView) {
        self.editor = editor
        super.init()
        menu.onChoose = { [weak self] index in self?.choose(index) }
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    func update() {
        observeViewport()
        guard let editor, editor.isEditable, !editor.hasMarkedText(),
              let context = MarkdownCommandContext(source: editor.string, selection: editor.selectedRange()),
              editor.string != dismissedSource || editor.selectedRange() != dismissedSelection else {
            hide()
            return
        }
        let matches = MarkdownCommand.matching(context.query)
        if self.context != context || matches != commands { selectedIndex = 0 }
        self.context = context
        commands = matches
        menu.show(commands, selectedIndex: selectedIndex)
        if menu.superview == nil { editor.addSubview(menu) }
        reposition()
    }

    private func observeViewport() {
        guard let clip = editor?.enclosingScrollView?.contentView, observedClipView !== clip else { return }
        if let observedClipView {
            NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: observedClipView)
        }
        observedClipView = clip
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(viewportChanged),
                                               name: NSView.boundsDidChangeNotification, object: clip)
    }

    @objc private func viewportChanged() { update() }

    func dismiss() {
        dismissedSource = editor?.string
        dismissedSelection = editor?.selectedRange()
        hide()
    }

    func reset() {
        dismissedSource = nil
        dismissedSelection = nil
        hide()
    }

    private func hide() {
        menu.removeFromSuperview()
        context = nil
        commands = []
    }

    func handle(_ event: NSEvent) -> Bool {
        guard isVisible, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        switch event.keyCode {
        case 53:
            dismiss()
        case 125, 126:
            if !commands.isEmpty {
                selectedIndex = (selectedIndex + (event.keyCode == 125 ? 1 : commands.count - 1)) % commands.count
                menu.show(commands, selectedIndex: selectedIndex)
            }
        case 36, 76, 48:
            guard !commands.isEmpty else { return false }
            choose(selectedIndex)
        default:
            return false
        }
        return true
    }

    private func choose(_ index: Int) {
        guard let editor, commands.indices.contains(index),
              let current = MarkdownCommandContext(source: editor.string, selection: editor.selectedRange()),
              current == context else { hide(); return }
        let command = commands[index]
        let edit = current.edit(for: command, in: editor.string)
        hide()
        editor.applyMarkdownCommand(edit)
    }

    func reposition() {
        guard isVisible, let editor, let manager = editor.layoutManager, let container = editor.textContainer else { return }
        manager.ensureLayout(for: container)
        let visible = editor.visibleRect
        guard visible.width > 0, visible.height > 0 else { return }
        let location = editor.selectedRange().location
        var caret = NSRect(origin: editor.textContainerOrigin, size: NSSize(width: 1, height: 22))
        if manager.numberOfGlyphs > 0 {
            if location < (editor.string as NSString).length {
                let glyph = manager.glyphIndexForCharacter(at: location)
                let row = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                let point = manager.location(forGlyphAt: glyph)
                caret.origin.x += row.minX + point.x
                caret.origin.y += row.minY
                caret.size.height = row.height
            } else {
                let glyph = manager.numberOfGlyphs - 1
                let row = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                let box = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
                caret.origin.x += box.maxX
                caret.origin.y += row.minY
                caret.size.height = row.height
                if editor.string.last?.isNewline == true {
                    caret.origin.x = editor.textContainerOrigin.x
                    caret.origin.y += row.height
                }
            }
        }
        let width = min(296, max(0, visible.width - 4))
        let height = min(menu.preferredHeight, max(0, visible.height - 4))
        guard visible.intersects(caret) else { hide(); return }
        let x = min(max(caret.minX, visible.minX + 2), visible.maxX - width - 2)
        let below = caret.maxY + 4
        let preferredY = below + height <= visible.maxY - 2 ? below : caret.minY - height - 4
        let y = min(max(visible.minY + 2, preferredY), visible.maxY - height - 2)
        menu.frame = NSRect(x: x, y: y, width: width, height: height)
        menu.layoutSubtreeIfNeeded()
    }
}

private final class MarkdownCommandMenu: NSView {
    var onChoose: ((Int) -> Void)?
    private var rows: [MarkdownCommandRow] = []
    private let emptyLabel = NSTextField(labelWithString: "Нет подходящих команд")
    var preferredHeight: CGFloat { CGFloat(max(1, rows.count)) * 30 + 12 }
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.055, alpha: 1).cgColor
        layer?.borderColor = NSColor(white: 0.28, alpha: 1).cgColor
        layer?.borderWidth = 1
        layer?.cornerRadius = 8
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = NSColor(white: 0.65, alpha: 1)
        addSubview(emptyLabel)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Вставить Markdown")
    }

    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ commands: [MarkdownCommand], selectedIndex: Int) {
        if rows.map(\.command) != commands {
            rows.forEach { $0.removeFromSuperview() }
            rows = commands.enumerated().map { index, command in
                let row = MarkdownCommandRow(command: command)
                row.tag = index
                row.target = self
                row.action = #selector(choose(_:))
                addSubview(row)
                return row
            }
        }
        emptyLabel.isHidden = !commands.isEmpty
        for (index, row) in rows.enumerated() { row.isCurrent = index == selectedIndex }
        needsLayout = true
    }

    @objc private func choose(_ sender: NSButton) { onChoose?(sender.tag) }

    override func layout() {
        super.layout()
        // Compress rows only when the editor's visible area cannot fit the whole menu.
        let height = min(30, max(0, (bounds.height - 12) / CGFloat(max(1, rows.count))))
        for (index, row) in rows.enumerated() {
            row.frame = NSRect(x: 6, y: 6 + CGFloat(index) * height, width: max(0, bounds.width - 12), height: height)
        }
        emptyLabel.frame = bounds.insetBy(dx: 12, dy: 12)
    }
}

private final class MarkdownCommandRow: NSButton {
    let command: MarkdownCommand
    var isCurrent = false { didSet { needsDisplay = true } }
    private var isHovered = false
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    init(command: MarkdownCommand) {
        self.command = command
        super.init(frame: .zero)
        title = command.title
        isBordered = false
        setButtonType(.momentaryPushIn)
        setAccessibilityLabel(command.title)
        setAccessibilityHelp("Вставить \(command.marker)")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        if isCurrent || isHovered || isHighlighted {
            NSColor(white: isHighlighted ? 0.25 : 0.16, alpha: 1).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill()
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let y = max(0, (bounds.height - 17) / 2)
        (command.title as NSString).draw(in: NSRect(x: 8, y: y, width: max(0, bounds.width - 68), height: 18),
                                         withAttributes: [.font: NSFont.systemFont(ofSize: 13),
                                                          .foregroundColor: NSColor(white: 0.92, alpha: 1), .paragraphStyle: paragraph])
        paragraph.alignment = .right
        (command.marker as NSString).draw(in: NSRect(x: max(0, bounds.width - 58), y: y, width: 48, height: 18),
                                          withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                                                           .foregroundColor: NSColor(white: 0.72, alpha: 1), .paragraphStyle: paragraph])
    }
}
