import AppKit
import NotesCore
import SwiftUI
import XCTest
@testable import NotchNotes

@MainActor
final class NotesCollectionTests: XCTestCase {
    func testDisabledHostedCollectionCannotActivateMenusKeysOrStealFocus() throws {
        prepareApp()
        let notes = fixtures()
        var actions = 0
        let collection = NotesCollection(notes: notes, selectedNoteID: notes[1].id, focusRequest: UUID(),
                                         onSelect: { _ in actions += 1 }, onDelete: { _ in actions += 1 },
                                         onTogglePin: { _ in actions += 1 }, onCancel: { actions += 1 })
        let host = NSHostingView(rootView: collection.disabled(true))
        host.sizingOptions = []
        let window = attach(host)
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        func descendants(_ view: NSView) -> [NSView] {
            view.subviews.flatMap { [$0] + descendants($0) }
        }
        let view = try XCTUnwrap(descendants(host).compactMap { $0 as? NotesCollectionView }.first)
        let tile = try XCTUnwrap(view.tiles[notes[1].id])
        XCTAssertFalse(view.isInteractionEnabled)
        XCTAssertFalse(tile.button.isEnabled)
        XCTAssertFalse(tile.pinButton.isEnabled)
        XCTAssertNil(tile.button.menu)
        XCTAssertFalse(tile.button.canBecomeKeyView)
        XCTAssertFalse(window.firstResponder === tile.button)
        tile.button.performClick(nil)
        tile.pinButton.performClick(nil)
        tile.button.keyDown(with: key(36))
        tile.button.keyDown(with: key(53))
        tile.contextMenu.performActionForItem(at: 0)
        tile.contextMenu.performActionForItem(at: 2)
        XCTAssertEqual(actions, 0)

        host.rootView = collection.disabled(false)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertTrue(view.isInteractionEnabled)
        XCTAssertTrue(tile.button.isEnabled)
        XCTAssertTrue(tile.pinButton.isEnabled)
        XCTAssertNotNil(tile.button.menu)
        tile.button.performClick(nil)
        XCTAssertEqual(actions, 1)
        XCTAssertFalse(window.isVisible)
    }

    func testTilePinAndContextDeletionAreSeparateProtectedActions() throws {
        prepareApp()
        var notes = fixtures()
        let view = NotesCollectionView()
        var selections: [UUID] = []
        var pinRequests: [UUID] = []
        var deleted: UUID?
        var cancelled = false
        let request = UUID()
        view.update(notes: notes, selectedNoteID: notes[0].id, focusRequest: request,
                    onSelect: { selections.append($0) }, onDelete: { deleted = $0 },
                    onTogglePin: { pinRequests.append($0) }, onCancel: { cancelled = true })
        let window = attach(view)
        defer { window.close() }
        view.layoutSubtreeIfNeeded()
        let scratchpad = try XCTUnwrap(view.tiles[notes[0].id])
        let note = try XCTUnwrap(view.tiles[notes[1].id])
        XCTAssertTrue(scratchpad.pinButton.isHidden)
        XCTAssertFalse(scratchpad.pinButton.isEnabled)
        XCTAssertEqual(scratchpad.button.menu?.items.filter { !$0.isHidden }.map(\.title), ["Быстрый просмотр"])
        XCTAssertFalse(note.pinButton.isHidden)
        XCTAssertTrue(note.pinButton.superview === note.button.superview)
        XCTAssertFalse(note.pinButton.isDescendant(of: note.button))
        let menu = try XCTUnwrap(note.button.menu)
        XCTAssertTrue(menu === note.contextMenu)
        XCTAssertTrue(note.pinButton.menu === menu)
        XCTAssertEqual(menu.item(at: 0)?.title, "Закрепить")
        XCTAssertEqual(menu.item(at: 0)?.state, .off)
        note.button.performClick(nil)
        XCTAssertEqual(selections, [notes[1].id])
        note.pinButton.performClick(nil)
        XCTAssertEqual(pinRequests, [notes[1].id])
        XCTAssertNil(deleted)
        XCTAssertEqual(selections.count, 1)
        scratchpad.pinButton.performClick(nil)
        XCTAssertEqual(pinRequests.count, 1)

        notes[1].isPinned = true
        view.update(notes: notes, selectedNoteID: notes[0].id, focusRequest: request,
                    onSelect: { selections.append($0) }, onDelete: { deleted = $0 },
                    onTogglePin: { pinRequests.append($0) }, onCancel: { cancelled = true })
        XCTAssertTrue(note.pinButton.isPinned)
        XCTAssertEqual(menu.item(at: 0)?.title, "Открепить")
        XCTAssertEqual(menu.item(at: 0)?.state, .on)
        menu.performActionForItem(at: 0)
        XCTAssertEqual(pinRequests, [notes[1].id, notes[1].id])

        let deleteIndex = try XCTUnwrap(menu.items.firstIndex { $0.title == "Удалить…" })
        menu.performActionForItem(at: deleteIndex)
        XCTAssertEqual(deleted, notes[1].id)
        XCTAssertEqual(selections.count, 1)
        view.menuWillOpen(menu)
        XCTAssertTrue(view.isContextMenuOpen)
        view.menuDidClose(menu)
        XCTAssertFalse(view.isContextMenuOpen)
        note.button.keyDown(with: key(53))
        XCTAssertTrue(cancelled)
        XCTAssertTrue(scratchpad.button.isCurrent)
        XCTAssertFalse(note.button.isCurrent)
        XCTAssertTrue(scratchpad.button.isAccessibilitySelected())
        XCTAssertFalse(note.button.isAccessibilitySelected())
        XCTAssertFalse(window.isVisible)
    }

    func testTileCellTracksPressAndDisabledAppearanceAndWindowFocusChanges() throws {
        prepareApp()
        let tile = NoteTileView(noteID: UUID())
        tile.update(note: Note(body: "# Запись\nТекст"), isCurrent: false)
        let window = attach(tile, size: NSSize(width: 156, height: 144))
        defer { window.close() }
        tile.layoutSubtreeIfNeeded()
        let button = tile.button
        let point = NSPoint(x: 8, y: 80)
        let normal = try cellGray(button, at: point)
        button.highlight(true)
        let pressed = try cellGray(button, at: point)
        XCTAssertGreaterThan(pressed, normal + 0.07)
        button.isEnabled = false
        XCTAssertEqual(try cellGray(button, at: point), normal, accuracy: 0.02)
        button.highlight(false)
        button.isEnabled = true

        for control in [tile.button, tile.pinButton] {
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                control.needsDisplay = false
                NotificationCenter.default.post(name: name, object: window)
                XCTAssertTrue(control.needsDisplay)
            }
        }
        XCTAssertFalse(window.isVisible)
    }

    func testKeyboardNavigationActivationAndTabOrder() throws {
        prepareApp()
        let notes = fixtures()
        let view = NotesCollectionView()
        var selected: UUID?
        let request = UUID()
        view.update(notes: notes, selectedNoteID: notes[0].id, focusRequest: request,
                    onSelect: { selected = $0 }, onDelete: { _ in }, onTogglePin: { _ in }, onCancel: {})
        let window = attach(view)
        defer { window.close() }
        view.layoutSubtreeIfNeeded()
        let first = try XCTUnwrap(view.tiles[notes[0].id])
        let second = try XCTUnwrap(view.tiles[notes[1].id])
        let third = try XCTUnwrap(view.tiles[notes[2].id])
        window.makeFirstResponder(first.button)
        first.button.keyDown(with: key(124))
        XCTAssertTrue(window.firstResponder === second.button)
        second.button.keyDown(with: key(126))
        XCTAssertTrue(window.firstResponder === second.button, "Up at the top edge should keep focus in place")
        second.button.keyDown(with: key(36))
        XCTAssertEqual(selected, notes[1].id)
        second.button.keyDown(with: key(125))
        XCTAssertTrue(window.firstResponder === third.button)
        third.button.keyDown(with: key(49))
        XCTAssertEqual(selected, notes[1].id)
        XCTAssertEqual(view.quickPreview.noteID, notes[2].id)
        third.button.keyDown(with: key(36))
        XCTAssertEqual(selected, notes[2].id)
        third.button.keyDown(with: key(125))
        XCTAssertTrue(window.firstResponder === third.button, "Down at the bottom edge should keep focus in place")
        third.button.keyDown(with: key(126))
        XCTAssertTrue(window.firstResponder === first.button)
        XCTAssertTrue(first.button.nextKeyView === second.button)
        XCTAssertTrue(second.button.nextKeyView === second.pinButton)
        XCTAssertTrue(second.pinButton.nextKeyView === third.button)
        XCTAssertFalse(window.isVisible)
    }

    func testLayoutAdaptsAndScrollsWithoutOverflow() throws {
        prepareApp()
        let notes = (0..<21).map { Note(body: "# Заметка \($0)\nДлинный фрагмент текста, который должен помещаться в плитке и обрезаться по её границе.") }
        let view = NotesCollectionView()
        view.update(notes: notes, selectedNoteID: notes[0].id, focusRequest: UUID(),
                    onSelect: { _ in }, onDelete: { _ in }, onTogglePin: { _ in }, onCancel: {})
        let window = attach(view)
        defer { window.close() }
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.columnCount, 2)
        XCTAssertGreaterThan(try XCTUnwrap(view.documentView).frame.height, view.contentSize.height)
        for tile in view.tiles.values {
            XCTAssertGreaterThanOrEqual(tile.frame.minX, 0)
            XCTAssertLessThanOrEqual(tile.frame.maxX, view.contentSize.width + 0.1)
        }
        let last = try XCTUnwrap(view.tiles[notes.last!.id])
        window.makeFirstResponder(last.button)
        XCTAssertGreaterThan(view.contentView.bounds.minY, 0)
        view.frame.size.width = 240
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.columnCount, 1)
        for tile in view.tiles.values {
            XCTAssertEqual(tile.frame.minX, 0, accuracy: 0.1)
            XCTAssertEqual(tile.frame.width, view.contentSize.width, accuracy: 0.1)
        }
        XCTAssertFalse(window.isVisible)
    }

    func testUpdatesRetainButtonsAndFocusUntilExplicitRequest() throws {
        prepareApp()
        var notes = fixtures()
        let view = NotesCollectionView()
        var request = UUID()
        func update() {
            view.update(notes: notes, selectedNoteID: notes[0].id, focusRequest: request,
                        onSelect: { _ in }, onDelete: { _ in }, onTogglePin: { _ in }, onCancel: {})
        }
        update()
        let window = attach(view)
        defer { window.close() }
        view.layoutSubtreeIfNeeded()
        let second = try XCTUnwrap(view.tiles[notes[1].id])
        window.makeFirstResponder(second.button)
        notes[1].body = "# Обновлено\nНовый текст"
        update()
        XCTAssertTrue(view.tiles[notes[1].id] === second)
        XCTAssertEqual(second.button.noteTitle, "Обновлено")
        XCTAssertTrue(window.firstResponder === second.button)
        request = UUID()
        update()
        XCTAssertTrue(window.firstResponder === view.tiles[notes[0].id]?.button)
        let deletedID = notes[1].id
        window.makeFirstResponder(second.button)
        notes.remove(at: 1)
        update()
        XCTAssertNil(view.tiles[deletedID])
        XCTAssertNil(second.superview)
        XCTAssertTrue(window.firstResponder === view.tiles[notes[0].id]?.button)
        XCTAssertFalse(window.isVisible)
    }

    func testExcerptsUseTextWithoutDuplicatingTitle() {
        XCTAssertEqual(NoteTileView.excerpt(for: Note(body: "# **План**\n\n- [ ] Купить **чай**\n> Позвонить")), "Купить чай\nПозвонить")
        XCTAssertEqual(NoteTileView.excerpt(for: Note(body: "Одна строка")), "")
        XCTAssertEqual(NoteTileView.excerpt(for: Note(body: " \n ")), "Пустая заметка")
        XCTAssertEqual(NoteTileView.excerpt(for: Note(id: Note.scratchpadID, body: "Первая мысль\nВторая", isScratchpad: true)), "Первая мысль\nВторая")
        XCTAssertEqual(NoteTileView.excerpt(for: Note(body: "# Код\n```swift\nlet x = 1\n```")), "let x = 1")
    }

    func testTileContentRefreshesAfterBodyEditWithoutTimestampChangeAndMetadataStaysLive() throws {
        prepareApp()
        var note = Note(body: "# **Первый заголовок**\nСтарый **фрагмент**")
        let tile = NoteTileView(noteID: note.id)
        tile.update(note: note, isCurrent: false)
        XCTAssertEqual(tile.button.noteTitle, "Первый заголовок")
        XCTAssertEqual(tile.button.excerpt, "Старый фрагмент")

        note.isPinned = true
        tile.update(note: note, isCurrent: true)
        XCTAssertTrue(tile.button.isCurrent)
        XCTAssertTrue(tile.pinButton.isPinned)
        XCTAssertEqual(tile.contextMenu.item(at: 0)?.title, "Открепить")

        let timestamp = note.updatedAt
        note.body = "# Второй заголовок\nНовый [фрагмент](https://example.com)"
        tile.update(note: note, isCurrent: false)
        XCTAssertEqual(note.updatedAt, timestamp, "Cache invalidation must follow body changes, not timestamps")
        XCTAssertEqual(tile.button.noteTitle, "Второй заголовок")
        XCTAssertEqual(tile.button.excerpt, "Новый фрагмент")
        XCTAssertEqual(tile.button.accessibilityLabel(), "Второй заголовок")
        XCTAssertTrue(try XCTUnwrap(tile.button.accessibilityHelp()).hasPrefix("Новый фрагмент."))
        XCTAssertTrue(try XCTUnwrap(tile.pinButton.accessibilityLabel()).contains("Второй заголовок"))

        note.body = " \n "
        tile.update(note: note, isCurrent: false)
        XCTAssertEqual(tile.button.noteTitle, "Новая заметка")
        XCTAssertEqual(tile.button.excerpt, "Пустая заметка")
    }

    func testCaptureCollectionWithoutShowingWindows() throws {
        guard let path = ProcessInfo.processInfo.environment["NOTCHNOTES_SNAPSHOT_DIR"] else {
            throw XCTSkip("Set NOTCHNOTES_SNAPSHOT_DIR to capture offscreen previews.")
        }
        prepareApp()
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let scenarios: [(String, [Note], CGFloat)] = [
            ("notes-grid.png", fixtures(), 324),
            ("notes-grid-increased-contrast.png", fixtures(), 324),
            ("notes-grid-pinned.png", pinnedFixtures(), 324),
            ("notes-grid-many.png", fixtures() + (1...12).map { Note(body: "# Заметка \($0)\nФрагмент текста") }, 324),
            ("notes-grid-narrow.png", fixtures(), 240),
            ("notes-grid-empty.png", [], 324)
        ]
        for (name, notes, width) in scenarios {
            let view = NotesCollectionView()
            view.usesIncreasedContrast = name == "notes-grid-increased-contrast.png"
            view.update(notes: notes, selectedNoteID: notes.first?.id ?? UUID(), focusRequest: UUID(),
                        onSelect: { _ in }, onDelete: { _ in }, onTogglePin: { _ in }, onCancel: {})
            let window = attach(view, size: NSSize(width: width, height: 392))
            defer { window.close() }
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: directory.appendingPathComponent(name), options: .atomic)
            XCTAssertGreaterThan(data.count, 300)
            XCTAssertFalse(window.isVisible)
        }
    }

    private func fixtures() -> [Note] {
        [Note(id: Note.scratchpadID, body: "Позвонить в мастерскую\nЗаказать бумагу", isScratchpad: true),
         Note(body: "# На неделю\n- [ ] Забрать посылку\n- [x] Купить чай"),
         Note(body: "# Очень длинное название заметки, которое занимает несколько строк\nТекст заметки с **выделением** и ссылкой [проект](https://example.com).")]
    }

    private func pinnedFixtures() -> [Note] {
        var notes = fixtures()
        notes[1].isPinned = true
        return notes
    }

    private func prepareApp() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    private func cellGray(_ button: NSButton, at point: NSPoint) throws -> CGFloat {
        let image = NSImage(size: button.bounds.size, flipped: button.isFlipped) { bounds in
            NSColor.black.setFill()
            bounds.fill()
            button.cell?.draw(withFrame: bounds, in: button)
            return true
        }
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
        let x = Int(point.x * CGFloat(bitmap.pixelsWide) / button.bounds.width)
        let y = Int(point.y * CGFloat(bitmap.pixelsHigh) / button.bounds.height)
        return try XCTUnwrap(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.genericRGB)).redComponent
    }

    private func key(_ code: UInt16) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                         windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                         isARepeat: false, keyCode: code)!
    }

    private func attach(_ view: NSView, size: NSSize = NSSize(width: 324, height: 392)) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        view.frame = NSRect(origin: .zero, size: size)
        window.contentView = view
        XCTAssertFalse(window.isVisible)
        return window
    }
}
