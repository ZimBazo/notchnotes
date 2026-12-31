import AppKit
import NotesCore
import NotesEditor
import SwiftUI
import XCTest
@testable import NotchNotes

@MainActor
final class PanelNavigationTests: XCTestCase {
    func testCollectionSelectionOpensLiveEditorAndRejectsMissingNotes() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let original = fixture.store.createNote()
        fixture.store.updateSelectedBody("# Первая\nТекст")
        let destination = fixture.store.createNote()
        fixture.store.updateSelectedBody("# Вторая\nДругой текст")
        fixture.store.selectNote(original)
        fixture.controller.toggleMarkdownPreview()
        fixture.controller.toggleNotes()
        XCTAssertTrue(fixture.controller.isShowingNotes)

        fixture.controller.showNote(UUID())
        XCTAssertTrue(fixture.controller.isShowingNotes)
        XCTAssertEqual(fixture.store.selectedNoteID, original)

        let previousFocus = fixture.controller.focusRequest
        fixture.controller.showNote(destination)
        XCTAssertEqual(fixture.store.selectedNoteID, destination)
        XCTAssertFalse(fixture.controller.isShowingNotes)
        XCTAssertFalse(fixture.controller.isPreviewingMarkdown)
        XCTAssertFalse(fixture.controller.isShowingMarkdownSource)
        XCTAssertNotEqual(fixture.controller.focusRequest, previousFocus)
        XCTAssertEqual(fixture.store.selectedNote.body, "# Вторая\nДругой текст")

        fixture.controller.toggleMarkdownSource()
        fixture.controller.toggleNotes()
        fixture.controller.showNote(destination)
        XCTAssertFalse(fixture.controller.isShowingNotes)
        XCTAssertFalse(fixture.controller.isShowingMarkdownSource)
    }

    func testEscapeAndTitleToggleReturnWithoutChangingCurrentNote() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        fixture.store.updateSelectedBody("Несохранённых переключений здесь нет")
        let original = fixture.store.selectedNote
        fixture.controller.toggleNotes()
        XCTAssertTrue(fixture.controller.isShowingNotes)
        let previousFocus = fixture.controller.focusRequest
        fixture.controller.handleEscape()
        XCTAssertFalse(fixture.controller.isShowingNotes)
        XCTAssertEqual(fixture.store.selectedNote, original)
        XCTAssertNotEqual(fixture.controller.focusRequest, previousFocus)

        fixture.controller.toggleNotes()
        fixture.controller.toggleNotes()
        XCTAssertFalse(fixture.controller.isShowingNotes)
        XCTAssertEqual(fixture.store.selectedNote, original)
        XCTAssertFalse(fixture.controller.isExpanded)
    }

    func testCreateAndMarkdownCommandsLeaveCollection() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        fixture.controller.toggleMarkdownSource()
        fixture.controller.toggleNotes()
        let count = fixture.store.notes.count
        fixture.controller.createNote()
        XCTAssertEqual(fixture.store.notes.count, count + 1)
        XCTAssertFalse(fixture.store.selectedNote.isScratchpad)
        XCTAssertEqual(fixture.store.selectedNote.body, "")
        XCTAssertFalse(fixture.controller.isShowingNotes)
        XCTAssertFalse(fixture.controller.isShowingMarkdownSource)
        XCTAssertFalse(fixture.controller.isPreviewingMarkdown)

        fixture.controller.toggleNotes()
        fixture.controller.toggleMarkdownPreview()
        XCTAssertFalse(fixture.controller.isShowingNotes)
        XCTAssertTrue(fixture.controller.isPreviewingMarkdown)

        fixture.controller.toggleNotes()
        fixture.controller.toggleMarkdownSource()
        XCTAssertFalse(fixture.controller.isShowingNotes)
        XCTAssertFalse(fixture.controller.isPreviewingMarkdown)
        XCTAssertTrue(fixture.controller.isShowingMarkdownSource)
    }

    func testHiddenPanelKeepsSameEditorCaretAndUndoWhenReturningToCurrentNote() throws {
        prepareApp()
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let source = "# Запись\n\nСтрока для редактирования"
        fixture.store.updateSelectedBody(source)
        let (view, window) = attach(fixture)
        defer { window.close() }
        settle(view)
        let editor = try XCTUnwrap(descendants(of: view).compactMap { $0 as? MarkdownTextView }.first)
        window.makeFirstResponder(editor)
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        editor.insertText("!", replacementRange: editor.selectedRange())
        editor.breakUndoCoalescing()
        settle(view)
        XCTAssertEqual(fixture.store.selectedNote.body, source + "!")
        let selection = NSRange(location: 12, length: 6)
        editor.setSelectedRange(selection)
        let undo = try XCTUnwrap(editor.undoManager)
        XCTAssertTrue(undo.canUndo)

        let picker = try XCTUnwrap(descendants(of: view).compactMap { $0 as? NotePickerControl }.first)
        picker.performClick(nil)
        settle(view)
        XCTAssertTrue(fixture.controller.isShowingNotes)
        XCTAssertFalse(editor.isEditable)
        XCTAssertTrue(descendants(of: view).contains { $0 === editor })
        try captureIfRequested(view, in: window, name: "notes-panel-grid.png")

        fixture.controller.showNote(fixture.store.selectedNoteID)
        settle(view)
        let restored = try XCTUnwrap(descendants(of: view).compactMap { $0 as? MarkdownTextView }.first)
        XCTAssertTrue(restored === editor)
        XCTAssertTrue(restored.isEditable)
        XCTAssertEqual(restored.selectedRange(), selection)
        XCTAssertEqual(restored.string, source + "!")
        XCTAssertTrue(undo.canUndo)
        undo.undo()
        settle(view)
        XCTAssertEqual(restored.string, source)
        XCTAssertEqual(fixture.store.selectedNote.body, source)
        XCTAssertFalse(window.isVisible)
    }

    func testHiddenPanelSwitchingNotesUpdatesEditorAndTitle() throws {
        prepareApp()
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let first = fixture.store.createNote()
        fixture.store.updateSelectedBody("# Первая\nПервый текст")
        let second = fixture.store.createNote()
        fixture.store.updateSelectedBody("# Вторая\nВторой текст")
        fixture.store.selectNote(first)
        let (view, window) = attach(fixture)
        defer { window.close() }
        settle(view)
        let editor = try XCTUnwrap(descendants(of: view).compactMap { $0 as? MarkdownTextView }.first)
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        editor.insertText("!", replacementRange: editor.selectedRange())
        settle(view)
        XCTAssertTrue(try XCTUnwrap(editor.undoManager).canUndo)

        fixture.controller.toggleNotes()
        settle(view)
        let collection = try XCTUnwrap(descendants(of: view).compactMap { $0 as? NotesCollectionView }.first)
        let tile = try XCTUnwrap(collection.tiles[second])
        tile.button.performClick(nil)
        settle(view)
        XCTAssertEqual(editor.string, "# Вторая\nВторой текст")
        XCTAssertFalse(try XCTUnwrap(editor.undoManager).canUndo)
        let picker = try XCTUnwrap(descendants(of: view).compactMap { $0 as? NotePickerControl }.first)
        XCTAssertEqual(picker.displayTitle, "Вторая")
        XCTAssertFalse(fixture.controller.isShowingNotes)
        XCTAssertFalse(window.isVisible)
    }

    func testHostedCollectionTabAndShiftTabTraverseTilesAndReturnToTitle() throws {
        prepareApp()
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        fixture.store.createNote()
        fixture.store.updateSelectedBody("# Первая\nПервый текст")
        fixture.store.createNote()
        fixture.store.updateSelectedBody("# Вторая\nВторой текст")
        fixture.store.selectNote(Note.scratchpadID)
        fixture.controller.toggleNotes()
        let (view, window) = attach(fixture)
        defer { window.close() }
        settle(view)
        let collection = try XCTUnwrap(descendants(of: view).compactMap { $0 as? NotesCollectionView }.first)
        let picker = try XCTUnwrap(descendants(of: view).compactMap { $0 as? NotePickerControl }.first)
        let editor = try XCTUnwrap(descendants(of: view).compactMap { $0 as? MarkdownTextView }.first)
        let controls: [NSView] = collection.orderedIDs.flatMap { id in
            guard let tile = collection.tiles[id] else { return [NSView]() }
            return tile.pinButton.isHidden ? [tile.button] : [tile.button, tile.pinButton]
        }
        XCTAssertEqual(controls.count, 5)
        XCTAssertFalse(editor.isEditable)
        XCTAssertFalse(editor.isSelectable)
        XCTAssertTrue(window.makeFirstResponder(controls[0]))
        XCTAssertTrue(controls[1].canBecomeKeyView, "Tile should participate in the native key loop")
        XCTAssertTrue(controls[0].nextKeyView === controls[1], "Hosting should preserve the collection key loop")
        for control in controls.dropFirst() {
            window.selectNextKeyView(nil)
            XCTAssertTrue(window.firstResponder === control, "Tab should focus \(control), got \(String(describing: window.firstResponder))")
            XCTAssertFalse(window.firstResponder === editor)
        }
        window.selectNextKeyView(nil)
        XCTAssertTrue(window.firstResponder === picker, "Tab after the last pin control should return to the title")
        XCTAssertFalse(window.firstResponder === editor)
        window.selectPreviousKeyView(nil)
        XCTAssertTrue(window.firstResponder === controls.last, "Shift+Tab from the title should return to the last pin control")
        for control in controls.dropLast().reversed() {
            window.selectPreviousKeyView(nil)
            XCTAssertTrue(window.firstResponder === control, "Shift+Tab should follow the reverse tile and pin order")
            XCTAssertFalse(window.firstResponder === editor)
        }
        XCTAssertFalse(window.isVisible)
    }

    func testHostedPinReordersCollectionWithoutChangingSelectionOrLosingFocus() throws {
        prepareApp()
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let first = fixture.store.createNote()
        fixture.store.updateSelectedBody("# Первая\nПервый текст")
        let second = fixture.store.createNote()
        fixture.store.updateSelectedBody("# Вторая\nВторой текст")
        fixture.store.selectNote(Note.scratchpadID)
        fixture.controller.toggleNotes()
        let (view, window) = attach(fixture)
        defer { window.close() }
        settle(view)
        let collection = try XCTUnwrap(descendants(of: view).compactMap { $0 as? NotesCollectionView }.first)
        let firstTile = try XCTUnwrap(collection.tiles[first])
        let secondTile = try XCTUnwrap(collection.tiles[second])
        XCTAssertEqual(collection.orderedIDs, [Note.scratchpadID, second, first])
        XCTAssertTrue(window.makeFirstResponder(firstTile.pinButton))

        firstTile.pinButton.performClick(nil)
        settle(view)
        XCTAssertTrue(fixture.controller.isShowingNotes)
        XCTAssertEqual(fixture.store.selectedNoteID, Note.scratchpadID)
        XCTAssertEqual(collection.orderedIDs, [Note.scratchpadID, first, second])
        XCTAssertTrue(collection.tiles[first] === firstTile)
        XCTAssertTrue(firstTile.pinButton.isPinned)
        XCTAssertTrue(window.firstResponder === firstTile.pinButton)
        XCTAssertTrue(firstTile.pinButton.nextKeyView === secondTile.button)
        window.selectNextKeyView(nil)
        XCTAssertTrue(window.firstResponder === secondTile.button)

        let menu = try XCTUnwrap(firstTile.button.menu)
        let unpinIndex = try XCTUnwrap(menu.items.firstIndex { $0.title == "Открепить" })
        menu.performActionForItem(at: unpinIndex)
        settle(view)
        XCTAssertTrue(fixture.controller.isShowingNotes)
        XCTAssertEqual(fixture.store.selectedNoteID, Note.scratchpadID)
        XCTAssertFalse(firstTile.pinButton.isPinned)
        XCTAssertTrue(window.firstResponder === secondTile.button)
        XCTAssertFalse(window.isVisible)
    }

    private func makeFixture() throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NotchNotes.Navigation.\(UUID().uuidString)")
        let suite = "NotchNotes.Navigation.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = NotesStore(fileURL: directory.appendingPathComponent("notes.json"))
        let preferences = ToolbarPreferences(defaults: defaults)
        let controller = PanelController(store: store, toolbarPreferences: preferences, defaults: defaults)
        return Fixture(directory: directory, suite: suite, defaults: defaults, store: store,
                       preferences: preferences, controller: controller)
    }

    private func prepareApp() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    private func attach(_ fixture: Fixture) -> (NSView, NSWindow) {
        let size = NSSize(width: 380, height: 520)
        let view = NSHostingView(rootView: NavigationHarness(
            store: fixture.store, controller: fixture.controller, preferences: fixture.preferences
        ))
        view.sizingOptions = []
        view.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.contentView = view
        XCTAssertFalse(window.isVisible)
        return (view, window)
    }

    private func settle(_ view: NSView) {
        for _ in 0..<3 {
            view.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        view.layoutSubtreeIfNeeded()
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    private func captureIfRequested(_ view: NSView, in window: NSWindow, name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["NOTCHNOTES_SNAPSHOT_DIR"] else { return }
        XCTAssertFalse(window.isVisible)
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
        XCTAssertFalse(window.isVisible)
    }
}

@MainActor
private struct Fixture {
    let directory: URL
    let suite: String
    let defaults: UserDefaults
    let store: NotesStore
    let preferences: ToolbarPreferences
    let controller: PanelController

    func cleanUp() {
        controller.shutdown()
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }
}

@MainActor
private struct NavigationHarness: View {
    @ObservedObject var store: NotesStore
    @ObservedObject var controller: PanelController
    @ObservedObject var preferences: ToolbarPreferences

    var body: some View {
        NotesPanelView(store: store, controller: controller, toolbarPreferences: preferences)
            .editorPanel
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .background(.black)
            .foregroundStyle(Color(white: 0.92))
            .preferredColorScheme(.dark)
    }
}
