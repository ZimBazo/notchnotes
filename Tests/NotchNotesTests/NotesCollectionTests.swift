import AppKit
import NotesCore
import XCTest
@testable import NotchNotes

@MainActor
final class NotesCollectionTests: XCTestCase {
    func testTilesActivateAndDeletionIsASeparateProtectedAction() throws {
        prepareApp()
        let notes = fixtures()
        let view = NotesCollectionView()
        var selected: UUID?
        var deleted: UUID?
        var cancelled = false
        view.update(notes: notes, selectedNoteID: notes[0].id, focusRequest: UUID(),
                    onSelect: { selected = $0 }, onDelete: { deleted = $0 }, onCancel: { cancelled = true })
        let window = attach(view)
        defer { window.close() }
        view.layoutSubtreeIfNeeded()
        let scratchpad = try XCTUnwrap(view.tiles[notes[0].id])
        let note = try XCTUnwrap(view.tiles[notes[1].id])
        XCTAssertTrue(scratchpad.deleteButton.isHidden)
        XCTAssertFalse(scratchpad.deleteButton.isEnabled)
        XCTAssertFalse(note.deleteButton.isHidden)
        XCTAssertTrue(note.deleteButton.superview === note.button.superview)
        XCTAssertFalse(note.deleteButton.isDescendant(of: note.button))
        note.button.performClick(nil)
        XCTAssertEqual(selected, notes[1].id)
        note.deleteButton.performClick(nil)
        XCTAssertEqual(deleted, notes[1].id)
        scratchpad.deleteButton.performClick(nil)
        XCTAssertEqual(deleted, notes[1].id)
        XCTAssertEqual(selected, notes[1].id)
        note.button.keyDown(with: key(53))
        XCTAssertTrue(cancelled)
        XCTAssertTrue(scratchpad.button.isCurrent)
        XCTAssertFalse(note.button.isCurrent)
        XCTAssertFalse(window.isVisible)
    }

    func testKeyboardNavigationActivationAndTabOrder() throws {
        prepareApp()
        let notes = fixtures()
        let view = NotesCollectionView()
        var selected: UUID?
        let request = UUID()
        view.update(notes: notes, selectedNoteID: notes[0].id, focusRequest: request,
                    onSelect: { selected = $0 }, onDelete: { _ in }, onCancel: {})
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
        XCTAssertEqual(selected, notes[2].id)
        third.button.keyDown(with: key(125))
        XCTAssertTrue(window.firstResponder === third.button, "Down at the bottom edge should keep focus in place")
        third.button.keyDown(with: key(126))
        XCTAssertTrue(window.firstResponder === first.button)
        XCTAssertTrue(first.button.nextKeyView === second.button)
        XCTAssertTrue(second.button.nextKeyView === second.deleteButton)
        XCTAssertTrue(second.deleteButton.nextKeyView === third.button)
        XCTAssertFalse(window.isVisible)
    }

    func testLayoutAdaptsAndScrollsWithoutOverflow() throws {
        prepareApp()
        let notes = (0..<21).map { Note(body: "# Заметка \($0)\nДлинный фрагмент текста, который должен помещаться в плитке и обрезаться по её границе.") }
        let view = NotesCollectionView()
        view.update(notes: notes, selectedNoteID: notes[0].id, focusRequest: UUID(),
                    onSelect: { _ in }, onDelete: { _ in }, onCancel: {})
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
                        onSelect: { _ in }, onDelete: { _ in }, onCancel: {})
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

    func testCaptureCollectionWithoutShowingWindows() throws {
        guard let path = ProcessInfo.processInfo.environment["NOTCHNOTES_SNAPSHOT_DIR"] else {
            throw XCTSkip("Set NOTCHNOTES_SNAPSHOT_DIR to capture offscreen previews.")
        }
        prepareApp()
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let scenarios: [(String, [Note], CGFloat)] = [
            ("notes-grid.png", fixtures(), 324),
            ("notes-grid-many.png", fixtures() + (1...12).map { Note(body: "# Заметка \($0)\nФрагмент текста") }, 324),
            ("notes-grid-narrow.png", fixtures(), 240),
            ("notes-grid-empty.png", [], 324)
        ]
        for (name, notes, width) in scenarios {
            let view = NotesCollectionView()
            view.update(notes: notes, selectedNoteID: notes.first?.id ?? UUID(), focusRequest: UUID(),
                        onSelect: { _ in }, onDelete: { _ in }, onCancel: {})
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

    private func prepareApp() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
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
