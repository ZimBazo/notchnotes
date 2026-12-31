import AppKit
import NotesCore
import SwiftUI

struct NotesCollection: NSViewRepresentable {
    let notes: [Note]
    let selectedNoteID: UUID
    let focusRequest: UUID
    let onSelect: (UUID) -> Void
    let onDelete: (UUID) -> Void
    let onCancel: () -> Void

    func makeNSView(context: Context) -> NotesCollectionView { NotesCollectionView() }

    func updateNSView(_ view: NotesCollectionView, context: Context) {
        view.update(notes: notes, selectedNoteID: selectedNoteID, focusRequest: focusRequest,
                    onSelect: onSelect, onDelete: onDelete, onCancel: onCancel)
    }
}

final class NotesCollectionView: NSScrollView {
    private let grid = NotesGridDocument()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "Заметок пока нет. Нажмите +, чтобы создать заметку.")
    private(set) var tiles: [UUID: NoteTileView] = [:]
    private(set) var orderedIDs: [UUID] = []
    private(set) var columnCount = 2
    private var selectedNoteID: UUID?
    private var lastFocusRequest: UUID?
    private var needsCollectionFocus = false
    private var onSelect: ((UUID) -> Void)?
    private var onDelete: ((UUID) -> Void)?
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
                onCancel: @escaping () -> Void) {
        let focusedID = tiles.first { _, tile in
            window?.firstResponder === tile.button || window?.firstResponder === tile.deleteButton
        }?.key
        self.onSelect = onSelect
        self.onDelete = onDelete
        self.onCancel = onCancel
        self.selectedNoteID = selectedNoteID
        let ids = Set(notes.map(\.id))
        for id in Array(tiles.keys) where !ids.contains(id) {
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
            tile.button.onActivate = { [weak self] in self?.onSelect?(note.id) }
            tile.deleteButton.onActivate = { [weak self] in
                guard !note.isScratchpad else { return }
                self?.onDelete?(note.id)
            }
            for button in [tile.button, tile.deleteButton] {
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
        focusCollectionIfNeeded()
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
            if !tile.deleteButton.isHidden { focusOrder.append(tile.deleteButton) }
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
        guard needsCollectionFocus, let window,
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
    let deleteButton = NoteTileDeleteButton()
    let noteID: UUID
    override var isFlipped: Bool { true }

    init(noteID: UUID) {
        self.noteID = noteID
        super.init(frame: .zero)
        addSubview(button)
        addSubview(deleteButton)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    func update(note: Note, isCurrent: Bool) {
        button.noteTitle = note.title
        button.excerpt = Self.excerpt(for: note)
        button.isCurrent = isCurrent
        button.hasDeleteButton = !note.isScratchpad
        button.setAccessibilityLabel(note.title)
        button.setAccessibilityValue(isCurrent ? "Текущая заметка" : "")
        button.setAccessibilityHelp(button.excerpt)
        button.toolTip = "Открыть: \(note.title)"
        deleteButton.isHidden = note.isScratchpad
        deleteButton.isEnabled = !note.isScratchpad
        deleteButton.setAccessibilityLabel("Удалить заметку «\(note.title)»")
        deleteButton.toolTip = "Удалить заметку…"
        button.needsDisplay = true
    }

    override func layout() {
        super.layout()
        button.frame = bounds
        deleteButton.frame = NSRect(x: max(0, bounds.width - 32), y: 4, width: 28, height: 28)
    }

    static func excerpt(for note: Note) -> String {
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
        if !note.isScratchpad, let titleIndex = lines.firstIndex(of: note.title) {
            lines.removeFirst(titleIndex + 1)
        }
        return String(lines.joined(separator: "\n").prefix(600))
    }
}

class CollectionActionButton: NSButton {
    var onActivate: (() -> Void)?
    var onCancel: (() -> Void)?
    var onMove: ((UInt16) -> Void)?
    private var hoverTrackingArea: NSTrackingArea?
    private(set) var isHovered = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setButtonType(.momentaryChange)
        isBordered = false
        focusRingType = .none
        title = ""
        target = self
        action = #selector(activate)
    }

    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }
    override var isFlipped: Bool { true }

    @objc private func activate() { onActivate?() }

    override func keyDown(with event: NSEvent) {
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

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; needsDisplay = true }
}

final class NoteTileButton: CollectionActionButton {
    var noteTitle = ""
    var excerpt = ""
    var isCurrent = false
    var hasDeleteButton = true

    override func draw(_ dirtyRect: NSRect) {
        let pressed = cell?.isHighlighted == true
        let focused = window?.firstResponder === self
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        NSColor(white: pressed ? 0.16 : isHovered ? 0.10 : 0.055, alpha: 1).setFill()
        path.fill()
        NSColor(white: focused ? 0.92 : isCurrent ? 0.65 : isHovered ? 0.38 : 0.22, alpha: 1).setStroke()
        path.lineWidth = focused ? 2 : 1
        path.stroke()
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        let titleRect = NSRect(x: 12, y: 13, width: max(0, bounds.width - (hasDeleteButton ? 44 : 24)), height: 34)
        (noteTitle as NSString).draw(with: titleRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor(white: 0.92, alpha: 1), .paragraphStyle: paragraph
        ])
        (excerpt as NSString).draw(with: NSRect(x: 12, y: 57, width: max(0, bounds.width - 24), height: 71),
                                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor(white: 0.65, alpha: 1),
            .paragraphStyle: paragraph
        ])
    }
}

final class NoteTileDeleteButton: CollectionActionButton {
    override func draw(_ dirtyRect: NSRect) {
        let pressed = cell?.isHighlighted == true
        let focused = window?.firstResponder === self
        if isHovered || pressed || focused {
            NSColor(white: pressed ? 0.22 : 0.14, alpha: 1).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6).fill()
        }
        if focused {
            NSColor(white: 0.92, alpha: 1).setStroke()
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
            path.lineWidth = 1
            path.stroke()
        }
        let image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .regular)
                .applying(.init(paletteColors: [NSColor(white: 0.92, alpha: 1)])))
        image?.draw(in: NSRect(x: 8, y: 7, width: 12, height: 14), from: .zero,
                    operation: .sourceOver, fraction: isHovered || focused || pressed ? 1 : 0.65,
                    respectFlipped: true, hints: nil)
    }
}
