import AppKit
import NotesCore

@MainActor
final class NoteQuickPreview: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private weak var anchor: NSView?
    private var restoresFocus = true
    private(set) var noteID: UUID?
    var isShown: Bool { popover.isShown }

    override init() {
        super.init()
        popover.behavior = .transient
        popover.delegate = self
        popover.appearance = NSAppearance(named: .darkAqua)
    }

    func show(note: Note, from anchor: NSView, bodyFontSize: CGFloat = 16) {
        guard let window = anchor.window else { return }
        close(restoringFocus: false)
        self.anchor = anchor
        noteID = note.id
        restoresFocus = true
        let screenSize = window.screen?.visibleFrame.size ?? NSSize(width: 800, height: 600)
        let size = NSSize(width: min(360, max(200, screenSize.width - 48)),
                          height: min(420, max(180, screenSize.height - 80)))
        let controller = NoteQuickPreviewController(note: note, size: size, bodyFontSize: bodyFontSize)
        controller.onClose = { [weak self] in self?.close() }
        popover.contentViewController = controller
        popover.contentSize = size
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // A hidden panel must not display an auxiliary window.
        guard window.isVisible else { return }
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minX)
    }

    func close(restoringFocus: Bool = true) {
        restoresFocus = restoringFocus
        if popover.isShown {
            popover.performClose(nil)
        } else {
            anchor = nil
            noteID = nil
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if restoresFocus, let anchor, let window = anchor.window,
           (anchor as? NSControl)?.isEnabled != false, !anchor.isHiddenOrHasHiddenAncestor {
            window.makeFirstResponder(anchor)
        }
        anchor = nil
        noteID = nil
    }
}

@MainActor
final class NoteQuickPreviewController: NSViewController {
    let note: Note
    let titleLabel = NSTextField(labelWithString: "")
    let textView = NSTextView(frame: .zero)
    let closeButton = NSButton()
    var onClose: (() -> Void)?
    private let contentSize: NSSize
    private let bodyFontSize: CGFloat

    init(note: Note, size: NSSize = NSSize(width: 360, height: 420), bodyFontSize: CGFloat = 16) {
        self.note = note
        contentSize = size
        self.bodyFontSize = bodyFontSize
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = QuickPreviewContentView(frame: NSRect(origin: .zero, size: contentSize))
        root.onClose = { [weak self] in self?.onClose?() }
        root.setAccessibilityLabel("Быстрый просмотр заметки «\(note.title)»")
        titleLabel.stringValue = note.title
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = NSColor(white: 0.92, alpha: 1)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1

        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Закрыть быстрый просмотр")
        closeButton.imagePosition = .imageOnly
        closeButton.bezelStyle = .regularSquare
        closeButton.isBordered = false
        closeButton.contentTintColor = NSColor(white: 0.72, alpha: 1)
        closeButton.target = self
        closeButton.action = #selector(closePreview)
        closeButton.keyEquivalent = "\u{1b}"
        closeButton.keyEquivalentModifierMask = []
        closeButton.toolTip = "Закрыть быстрый просмотр (Escape)"
        closeButton.setAccessibilityLabel("Закрыть быстрый просмотр")

        let scroll = QuickPreviewScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = NSSize(width: 0, height: 8)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: contentSize.width - 40, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.lineFragmentPadding = 0
        textView.setAccessibilityLabel("Текст заметки, только чтение")
        textView.textStorage?.setAttributedString(MarkdownRenderer.render(
            note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Пустая заметка" : note.body,
            bodyFontSize: bodyFontSize
        ))
        textView.sizeToFit()
        scroll.documentView = textView
        for child in [titleLabel, closeButton, scroll] {
            child.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(child)
        }
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            titleLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 17),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: closeButton.leadingAnchor, constant: -10),
            closeButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 28),
            closeButton.heightAnchor.constraint(equalToConstant: 28),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            scroll.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 12),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16)
        ])
        view = root
    }

    @objc private func closePreview() { onClose?() }
    override func cancelOperation(_ sender: Any?) { onClose?() }
}

private final class QuickPreviewContentView: NSView {
    var onClose: (() -> Void)?
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        dirtyRect.fill()
    }

    override func cancelOperation(_ sender: Any?) { onClose?() }
}

private final class QuickPreviewScrollView: NSScrollView {
    override func layout() {
        super.layout()
        guard let textView = documentView as? NSTextView else { return }
        textView.minSize = NSSize(width: 0, height: contentSize.height)
        let size = NSSize(width: contentSize.width, height: max(contentSize.height, textView.frame.height))
        if textView.frame.size != size { textView.setFrameSize(size) }
    }
}
