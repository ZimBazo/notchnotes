import AppKit
import NotesCore
import SwiftUI

struct NotesCollection: NSViewRepresentable {
    let notes: [Note]
    let selectedNoteID: UUID
    let focusRequest: UUID
    let onSelect: (UUID) -> Void
    let onDelete: (UUID) -> Void
    let onTogglePin: (UUID) -> Void
    let onCancel: () -> Void
    var bodyFontSize: CGFloat = 16
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> NotesCollectionView { NotesCollectionView() }

    func updateNSView(_ view: NotesCollectionView, context: Context) {
        view.usesIncreasedContrast = contrast == .increased
        view.usesReducedMotion = reduceMotion
        view.isInteractionEnabled = isEnabled
        view.bodyFontSize = bodyFontSize
        view.update(notes: notes, selectedNoteID: selectedNoteID, focusRequest: focusRequest,
                    onSelect: onSelect, onDelete: onDelete, onTogglePin: onTogglePin, onCancel: onCancel)
    }
}

final class NotesCollectionView: NSScrollView, NSMenuDelegate {
    private let grid = NotesGridDocument()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "Заметок пока нет. Нажмите +, чтобы создать заметку.")
    private(set) var tiles: [UUID: NoteTileView] = [:]
    private(set) var orderedIDs: [UUID] = []
    private(set) var columnCount = 2
    private(set) var isContextMenuOpen = false
    let quickPreview = NoteQuickPreview()
    var bodyFontSize: CGFloat = 16
    var usesReducedMotion = false {
        didSet {
            guard usesReducedMotion != oldValue else { return }
            for tile in tiles.values {
                tile.button.usesReducedMotion = usesReducedMotion
                tile.pinButton.usesReducedMotion = usesReducedMotion
            }
        }
    }
    var isQuickPreviewOpen: Bool { quickPreview.isShown }
    var isInteractionEnabled = true {
        didSet {
            guard isInteractionEnabled != oldValue else { return }
            if !isInteractionEnabled { quickPreview.close(restoringFocus: false) }
            for tile in tiles.values { tile.isInteractionEnabled = isInteractionEnabled }
            if isInteractionEnabled { focusCollectionIfNeeded() }
        }
    }
    var usesIncreasedContrast = false {
        didSet {
            guard usesIncreasedContrast != oldValue else { return }
            for tile in tiles.values {
                tile.button.usesIncreasedContrast = usesIncreasedContrast
                tile.pinButton.usesIncreasedContrast = usesIncreasedContrast
            }
        }
    }
    private var selectedNoteID: UUID?
    private var lastFocusRequest: UUID?
    private var needsCollectionFocus = false
    private var onSelect: ((UUID) -> Void)?
    private var onDelete: ((UUID) -> Void)?
    private var onTogglePin: ((UUID) -> Void)?
    private var onCancel: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        drawsBackground = true
        backgroundColor = .black
        borderType = .noBorder
        hasVerticalScroller = true
        autohidesScrollers = true
        scrollerStyle = .overlay
        documentView = grid
        setAccessibilityLabel("Заметки")
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = NSColor(white: 0.65, alpha: 1)
        grid.addSubview(emptyLabel)
    }

    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }

    func update(notes: [Note], selectedNoteID: UUID, focusRequest: UUID,
                onSelect: @escaping (UUID) -> Void, onDelete: @escaping (UUID) -> Void,
                onTogglePin: @escaping (UUID) -> Void,
                onCancel: @escaping () -> Void) {
        let previousOrder = orderedIDs
        let focusedID = tiles.first { _, tile in
            window?.firstResponder === tile.button || window?.firstResponder === tile.pinButton
        }?.key
        self.onSelect = onSelect
        self.onDelete = onDelete
        self.onTogglePin = onTogglePin
        self.onCancel = onCancel
        self.selectedNoteID = selectedNoteID
        let ids = Set(notes.map(\.id))
        for id in Array(tiles.keys) where !ids.contains(id) {
            if quickPreview.noteID == id { quickPreview.close(restoringFocus: false) }
            tiles.removeValue(forKey: id)?.removeFromSuperview()
        }
        orderedIDs = notes.map(\.id)
        for note in notes {
            let tile: NoteTileView
            if let existing = tiles[note.id] {
                tile = existing
            } else {
                tile = NoteTileView(noteID: note.id)
                tiles[note.id] = tile
                grid.addSubview(tile)
            }
            tile.update(note: note, isCurrent: note.id == selectedNoteID)
            tile.isInteractionEnabled = isInteractionEnabled
            tile.button.usesIncreasedContrast = usesIncreasedContrast
            tile.pinButton.usesIncreasedContrast = usesIncreasedContrast
            tile.button.usesReducedMotion = usesReducedMotion
            tile.pinButton.usesReducedMotion = usesReducedMotion
            tile.contextMenu.delegate = self
            tile.button.onActivate = { [weak self] in self?.onSelect?(note.id) }
            tile.button.onQuickPreview = { [weak self, weak tile] in
                guard let self, self.isInteractionEnabled, let tile else { return }
                self.quickPreview.show(note: note, from: tile.button, bodyFontSize: self.bodyFontSize)
            }
            tile.pinButton.onActivate = { [weak self] in
                guard !note.isScratchpad else { return }
                self?.onTogglePin?(note.id)
            }
            tile.onDelete = { [weak self] in
                guard !note.isScratchpad else { return }
                self?.onDelete?(note.id)
            }
            for button in [tile.button, tile.pinButton] {
                button.onCancel = { [weak self] in self?.onCancel?() }
                button.onMove = { [weak self] keyCode in self?.moveFocus(from: note.id, keyCode: keyCode) }
            }
        }
        emptyLabel.isHidden = !notes.isEmpty
        if lastFocusRequest != focusRequest {
            lastFocusRequest = focusRequest
            needsCollectionFocus = true
        } else if let focusedID, !ids.contains(focusedID) {
            needsCollectionFocus = true
        }
        needsLayout = true
        layoutSubtreeIfNeeded()
        if previousOrder != orderedIDs, let focusedID, let tile = tiles[focusedID] {
            tile.scrollToVisible(tile.bounds)
        }
        focusCollectionIfNeeded()
    }

    func menuWillOpen(_ menu: NSMenu) { isContextMenuOpen = true }
    func menuDidClose(_ menu: NSMenu) { isContextMenuOpen = false }

    func closeQuickPreview() { quickPreview.close() }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window { quickPreview.close(restoringFocus: false) }
        super.viewWillMove(toWindow: newWindow)
    }

    override func layout() {
        super.layout()
        let width = contentSize.width
        columnCount = width < 280 ? 1 : 2
        let gap: CGFloat = 10
        let height: CGFloat = 144
        let tileWidth = max(0, (width - CGFloat(columnCount - 1) * gap) / CGFloat(columnCount))
        let rows = (orderedIDs.count + columnCount - 1) / columnCount
        let documentHeight = max(contentSize.height, CGFloat(rows) * (height + gap) - (rows > 0 ? gap : 0))
        let documentSize = NSSize(width: width, height: documentHeight)
        if grid.frame.size != documentSize { grid.setFrameSize(documentSize) }
        var focusOrder: [NSView] = []
        for (index, id) in orderedIDs.enumerated() {
            guard let tile = tiles[id] else { continue }
            tile.frame = NSRect(x: CGFloat(index % columnCount) * (tileWidth + gap),
                                y: CGFloat(index / columnCount) * (height + gap), width: tileWidth, height: height)
            tile.layoutSubtreeIfNeeded()
            focusOrder.append(tile.button)
            if !tile.pinButton.isHidden { focusOrder.append(tile.pinButton) }
        }
        for (index, view) in focusOrder.enumerated() {
            view.nextKeyView = index + 1 < focusOrder.count ? focusOrder[index + 1] : nil
        }
        emptyLabel.frame = NSRect(x: 8, y: 14, width: max(0, width - 16), height: 60)
        focusCollectionIfNeeded()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // SwiftUI installs the view before laying out the surrounding panel.
        DispatchQueue.main.async { [weak self] in self?.focusCollectionIfNeeded() }
    }

    private func focusCollectionIfNeeded() {
        guard isInteractionEnabled, needsCollectionFocus, let window,
              let id = selectedNoteID.flatMap({ tiles[$0] == nil ? nil : $0 }) ?? orderedIDs.first,
              let tile = tiles[id] else { return }
        needsCollectionFocus = false
        window.makeFirstResponder(tile.button)
        tile.scrollToVisible(tile.bounds)
    }

    private func moveFocus(from id: UUID, keyCode: UInt16) {
        guard let index = orderedIDs.firstIndex(of: id) else { return }
        let destination: Int
        switch keyCode {
        case 123: destination = index % columnCount > 0 ? index - 1 : index
        case 124: destination = index % columnCount < columnCount - 1 ? min(index + 1, orderedIDs.count - 1) : index
        case 125:
            let lastRow = (orderedIDs.count - 1) / columnCount
            destination = index / columnCount < lastRow ? min(index + columnCount, orderedIDs.count - 1) : index
        case 126: destination = index >= columnCount ? index - columnCount : index
        default: return
        }
        guard let tile = tiles[orderedIDs[destination]] else { return }
        window?.makeFirstResponder(tile.button)
        tile.scrollToVisible(tile.bounds)
    }
}

private final class NotesGridDocument: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        dirtyRect.fill()
    }
}

final class NoteTileView: NSView {
    let button = NoteTileButton()
    let pinButton = NoteTilePinButton()
    let contextMenu = NSMenu(title: "Заметка")
    var onDelete: (() -> Void)?
    let noteID: UUID
    var isInteractionEnabled = true {
        didSet { updateEnabledState() }
    }
    private let pinMenuItem = NSMenuItem(title: "Закрепить", action: #selector(togglePin), keyEquivalent: "")
    private let deleteMenuItem = NSMenuItem(title: "Удалить…", action: #selector(deleteNote), keyEquivalent: "")
    private let previewMenuItem = NSMenuItem(title: "Быстрый просмотр", action: #selector(previewNote), keyEquivalent: "")
    private let deleteSeparator = NSMenuItem.separator()
    private let previewSeparator = NSMenuItem.separator()
    private var renderedContent: (body: String, isScratchpad: Bool)?
    override var isFlipped: Bool { true }

    init(noteID: UUID) {
        self.noteID = noteID
        super.init(frame: .zero)
        addSubview(button)
        addSubview(pinButton)
        contextMenu.autoenablesItems = false
        pinMenuItem.target = self
        deleteMenuItem.target = self
        previewMenuItem.target = self
        contextMenu.addItem(pinMenuItem)
        contextMenu.addItem(deleteSeparator)
        contextMenu.addItem(deleteMenuItem)
        contextMenu.addItem(previewSeparator)
        contextMenu.addItem(previewMenuItem)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    func update(note: Note, isCurrent: Bool) {
        // Swipe progress can update the host without changing any note text.
        if renderedContent?.body != note.body || renderedContent?.isScratchpad != note.isScratchpad {
            let title = note.title
            button.noteTitle = title
            button.excerpt = Self.excerpt(for: note, title: title)
            renderedContent = (note.body, note.isScratchpad)
        }
        let title = button.noteTitle
        button.isCurrent = isCurrent
        button.hasPinButton = !note.isScratchpad
        button.setAccessibilityLabel(title)
        button.setAccessibilitySelected(isCurrent)
        button.setAccessibilityValue([isCurrent ? "Текущая заметка" : nil,
                                      note.isPinned ? "Закреплена" : nil].compactMap { $0 }.joined(separator: ". "))
        button.setAccessibilityHelp(button.excerpt + ". Быстрый просмотр: Пробел или усиленное нажатие. Действия с заметкой: Shift+F10.")
        button.toolTip = "Открыть: \(title). Быстрый просмотр: Пробел или усиленное нажатие."
        pinButton.isPinned = note.isPinned
        pinButton.isHidden = note.isScratchpad
        let pinAction = note.isPinned ? "Открепить" : "Закрепить"
        pinButton.setAccessibilityLabel("\(pinAction) заметку «\(title)»")
        pinButton.setAccessibilityValue(note.isPinned ? "Закреплена" : "Не закреплена")
        pinButton.toolTip = "\(pinAction) заметку"
        pinMenuItem.title = pinAction
        pinMenuItem.state = note.isPinned ? .on : .off
        updateEnabledState()
        button.needsDisplay = true
        pinButton.needsDisplay = true
    }

    private func updateEnabledState() {
        button.isEnabled = isInteractionEnabled
        pinButton.isEnabled = isInteractionEnabled && !pinButton.isHidden
        pinMenuItem.isEnabled = pinButton.isEnabled
        deleteMenuItem.isEnabled = pinButton.isEnabled
        previewMenuItem.isEnabled = isInteractionEnabled
        for item in [pinMenuItem, deleteSeparator, deleteMenuItem, previewSeparator] {
            item.isHidden = pinButton.isHidden
        }
        button.menu = isInteractionEnabled ? contextMenu : nil
        pinButton.menu = button.menu
    }

    @objc private func togglePin() { if pinButton.isEnabled { pinButton.performClick(nil) } }
    @objc private func deleteNote() { if deleteMenuItem.isEnabled { onDelete?() } }
    @objc private func previewNote() { if previewMenuItem.isEnabled { button.onQuickPreview?() } }

    override func layout() {
        super.layout()
        button.frame = bounds
        pinButton.frame = NSRect(x: max(0, bounds.width - 32), y: 4, width: 28, height: 28)
    }

    static func excerpt(for note: Note) -> String {
        excerpt(for: note, title: note.title)
    }

    private static func excerpt(for note: Note, title: String) -> String {
        if note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Пустая заметка" }
        let source = note.body as NSString
        let document = MarkdownDocument(note.body)
        var lines: [String] = document.lines.compactMap { line in
            guard !line.isCodeFence else { return nil }
            var text = source.substring(with: line.textRange)
            if !line.isCodeBlock,
               let inline = try? AttributedString(markdown: text, options: .init(
                interpretedSyntax: .inlineOnlyPreservingWhitespace,
                failurePolicy: .returnPartiallyParsedIfPossible
               )) { text = String(inline.characters) }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        if !note.isScratchpad, let titleIndex = lines.firstIndex(of: title) {
            lines.removeFirst(titleIndex + 1)
        }
        return String(lines.joined(separator: "\n").prefix(600))
    }
}

class CollectionActionButton: PanelControlButton {
    var onActivate: (() -> Void)?
    var onCancel: (() -> Void)?
    var onMove: ((UInt16) -> Void)?
    private var hoverTrackingArea: NSTrackingArea?
    var usesIncreasedContrast = false {
        didSet { if usesIncreasedContrast != oldValue { needsDisplay = true } }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setButtonType(.momentaryChange)
        title = ""
        target = self
        action = #selector(activate)
    }

    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }
    override var isFlipped: Bool { true }

    @objc private func activate() { if isEnabled { onActivate?() } }

    override func keyDown(with event: NSEvent) {
        guard isEnabled else { return }
        if event.keyCode == 109, event.modifierFlags.contains(.shift), let menu {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.maxY), in: self)
            return
        }
        switch event.keyCode {
        case 36, 49, 76: performClick(nil)
        case 53: onCancel?()
        case 123...126: onMove?(event.keyCode)
        default: super.keyDown(with: event)
        }
    }

    override func becomeFirstResponder() -> Bool {
        let result = super.becomeFirstResponder()
        needsDisplay = true
        scrollToVisible(bounds)
        return result
    }

    override func resignFirstResponder() -> Bool {
        let result = super.resignFirstResponder()
        needsDisplay = true
        return result
    }

    override func updateTrackingAreas() {
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let tracking = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(tracking)
        hoverTrackingArea = tracking
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) { setHovered(true) }
    override func mouseExited(with event: NSEvent) { setHovered(false) }
}

final class NoteTileButton: CollectionActionButton {
    var onQuickPreview: (() -> Void)?
    var noteTitle = ""
    var excerpt = ""
    var isCurrent = false
    var hasPinButton = true
    private var didForceClick = false
    private var isTrackingPress = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        pressureConfiguration = NSPressureConfiguration(pressureBehavior: .primaryDeepClick)
    }

    required init?(coder: NSCoder) { nil }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49 {
            if isEnabled, !event.isARepeat { onQuickPreview?() }
            return
        }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled, let window else { return }
        if event.modifierFlags.contains(.control), let menu {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
            return
        }
        window.makeFirstResponder(self)
        didForceClick = false
        isTrackingPress = true
        highlight(true)
        defer {
            isTrackingPress = false
            highlight(false)
        }
        // Track pressure alongside the click so releasing a Force click cannot open the note.
        while let next = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged, .pressure],
                                          until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            switch next.type {
            case .pressure:
                pressureChange(with: next)
            case .leftMouseDragged:
                highlight(isEnabled && !didForceClick && bounds.contains(convert(next.locationInWindow, from: nil)))
            case .leftMouseUp:
                if isEnabled, !didForceClick, bounds.contains(convert(next.locationInWindow, from: nil)) {
                    _ = sendAction(action, to: target)
                }
                return
            default: break
            }
        }
    }

    override func pressureChange(with event: NSEvent) {
        guard isEnabled, isTrackingPress, event.stage >= 2, !didForceClick,
              bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        didForceClick = true
        highlight(false)
        onQuickPreview?()
    }

    override func drawAppearance(in bounds: NSRect) {
        let pressed = isEnabled && cell?.isHighlighted == true
        let hover = isEnabled ? hoverAmount : 0
        let focused = isEnabled && window?.isKeyWindow == true && window?.firstResponder === self
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        NSColor(white: pressed ? 0.16 : 0.055 + 0.045 * hover, alpha: 1).setFill()
        path.fill()
        NSColor(white: focused ? 1 : isCurrent ? (usesIncreasedContrast ? 0.92 : 0.65) : usesIncreasedContrast ? 0.65 : 0.22 + 0.16 * hover, alpha: 1).setStroke()
        path.lineWidth = focused ? 2 : 1
        path.stroke()
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        let titleRect = NSRect(x: 12, y: 13, width: max(0, bounds.width - (hasPinButton ? 44 : 24)), height: 34)
        (noteTitle as NSString).draw(with: titleRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor(white: isEnabled ? 0.92 : 0.40, alpha: 1), .paragraphStyle: paragraph
        ])
        (excerpt as NSString).draw(with: NSRect(x: 12, y: 57, width: max(0, bounds.width - 24), height: 71),
                                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor(white: isEnabled ? 0.65 : 0.40, alpha: 1),
            .paragraphStyle: paragraph
        ])
    }
}

final class NoteTilePinButton: CollectionActionButton {
    var isPinned = false

    override func drawAppearance(in bounds: NSRect) {
        let pressed = isEnabled && cell?.isHighlighted == true
        let hover = isEnabled ? hoverAmount : 0
        let focused = isEnabled && window?.isKeyWindow == true && window?.firstResponder === self
        if hover > 0 || pressed || focused {
            NSColor(white: pressed ? 0.22 : focused ? 0.14 : 0.14 * hover, alpha: 1).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6).fill()
        }
        if focused || usesIncreasedContrast {
            NSColor(white: focused ? 1 : 0.65, alpha: 1).setStroke()
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
            path.lineWidth = 1
            path.stroke()
        }
        let image = NSImage(systemSymbolName: isPinned ? "pin.fill" : "pin", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .regular)
                .applying(.init(paletteColors: [NSColor(white: 0.92, alpha: 1)])))
        image?.draw(in: NSRect(x: 8, y: 7, width: 12, height: 14), from: .zero,
                    operation: .sourceOver, fraction: !isEnabled ? 0.40 : isPinned || focused || pressed ? 1 : 0.65 + 0.35 * hover,
                    respectFlipped: true, hints: nil)
    }
}
