import AppKit
import NotesCore
import XCTest
@testable import NotchNotes

@MainActor
final class NoteQuickPreviewTests: XCTestCase {
    func testForceClickPreviewsOnceAndReleasingDoesNotOpenNote() throws {
        let (button, window) = makeButton()
        defer { window.close() }
        var opened = 0
        var previewed = 0
        button.onActivate = { opened += 1 }
        button.onQuickPreview = { previewed += 1 }
        XCTAssertEqual(button.pressureConfiguration?.pressureBehavior, .primaryDeepClick)
        window.trackedEvents = [pressure(stage: 1), pressure(stage: 2), pressure(stage: 2),
                                try mouse(.leftMouseUp, in: window)]
        button.mouseDown(with: try mouse(.leftMouseDown, in: window))
        XCTAssertEqual(previewed, 1)
        XCTAssertEqual(opened, 0)
        XCTAssertFalse(button.cell?.isHighlighted ?? true)

        window.trackedEvents = [try mouse(.leftMouseUp, in: window)]
        button.mouseDown(with: try mouse(.leftMouseDown, in: window))
        XCTAssertEqual(opened, 1)
        XCTAssertEqual(previewed, 1)
        XCTAssertFalse(window.isVisible)
    }

    func testDisabledAndIdlePressureCannotPreviewOrOpen() throws {
        let (button, window) = makeButton()
        defer { window.close() }
        var actions = 0
        button.onActivate = { actions += 1 }
        button.onQuickPreview = { actions += 1 }
        button.isEnabled = false
        button.pressureChange(with: pressure(stage: 2))
        button.keyDown(with: key(49))
        button.mouseDown(with: try mouse(.leftMouseDown, in: window))
        XCTAssertEqual(actions, 0)
        button.isEnabled = true
        button.pressureChange(with: pressure(stage: 2))
        XCTAssertEqual(actions, 0)
    }

    func testSpaceAndContextMenuPreviewWithoutChangingSelectionAndDisableClearsPreview() throws {
        prepareApp()
        let notes = [Note(body: "# Первая\nТекущий текст"), Note(body: "# Вторая\nЧужой текст")]
        let collection = NotesCollectionView()
        var selected = notes[0].id
        collection.update(notes: notes, selectedNoteID: selected, focusRequest: UUID(),
                          onSelect: { selected = $0 }, onDelete: { _ in }, onTogglePin: { _ in }, onCancel: {})
        let window = attach(collection)
        defer { window.close() }
        let tile = try XCTUnwrap(collection.tiles[notes[1].id])
        tile.button.keyDown(with: key(49))
        XCTAssertEqual(collection.quickPreview.noteID, notes[1].id)
        XCTAssertEqual(selected, notes[0].id)
        collection.closeQuickPreview()
        XCTAssertNil(collection.quickPreview.noteID)
        let previewIndex = try XCTUnwrap(tile.contextMenu.items.firstIndex { $0.title == "Быстрый просмотр" })
        tile.contextMenu.performActionForItem(at: previewIndex)
        XCTAssertEqual(collection.quickPreview.noteID, notes[1].id)
        XCTAssertEqual(selected, notes[0].id)
        collection.isInteractionEnabled = false
        XCTAssertNil(collection.quickPreview.noteID)
        tile.contextMenu.performActionForItem(at: previewIndex)
        tile.button.keyDown(with: key(49))
        XCTAssertNil(collection.quickPreview.noteID)
        XCTAssertFalse(window.isVisible)
    }

    func testQuickPreviewRendersReadOnlyMarkdownAndHasWorkingCloseActions() throws {
        prepareApp()
        let note = Note(body: "# План\n- [ ] Купить **чай**\n- [x] Позвонить")
        let controller = NoteQuickPreviewController(note: note)
        let window = attach(controller.view)
        defer { window.close() }
        controller.view.layoutSubtreeIfNeeded()
        XCTAssertEqual(controller.titleLabel.stringValue, "План")
        XCTAssertTrue(controller.textView.string.contains("Купить чай"))
        XCTAssertTrue(controller.textView.string.contains("☐"))
        XCTAssertTrue(controller.textView.string.contains("☑"))
        XCTAssertFalse(controller.textView.isEditable)
        XCTAssertTrue(controller.textView.isSelectable)
        XCTAssertFalse(controller.textView.subviews.contains { $0 is NSButton })
        XCTAssertEqual(controller.note.body, note.body)
        var closes = 0
        controller.onClose = { closes += 1 }
        controller.closeButton.performClick(nil)
        controller.cancelOperation(nil)
        XCTAssertEqual(closes, 2)
        XCTAssertEqual(controller.closeButton.accessibilityLabel(), "Закрыть быстрый просмотр")
        XCTAssertFalse(window.isVisible)

        if let directory = ProcessInfo.processInfo.environment["NOTCHNOTES_SNAPSHOT_DIR"] {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            let bitmap = try XCTUnwrap(controller.view.bitmapImageRepForCachingDisplay(in: controller.view.bounds))
            controller.view.cacheDisplay(in: controller.view.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent("note-quick-preview.png"))
        }
    }

    private func prepareApp() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    private func makeButton() -> (NoteTileButton, TrackingWindow) {
        prepareApp()
        let window = TrackingWindow(contentRect: NSRect(x: 0, y: 0, width: 160, height: 144),
                                    styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let button = NoteTileButton(frame: NSRect(x: 0, y: 0, width: 160, height: 144))
        window.contentView = button
        return (button, window)
    }

    private func attach(_ view: NSView) -> NSWindow {
        prepareApp()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 420),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        view.frame = NSRect(x: 0, y: 0, width: 360, height: 420)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        return window
    }

    private func pressure(stage: Int, point: NSPoint = NSPoint(x: 30, y: 30)) -> NSEvent {
        TestPressureEvent(stage: stage, point: point)
    }

    private func mouse(_ type: NSEvent.EventType, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: 30, y: 30), modifierFlags: [],
                                        timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                        eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func key(_ code: UInt16) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                         windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ",
                         isARepeat: false, keyCode: code)!
    }
}

private final class TestPressureEvent: NSEvent {
    private let reportedStage: Int
    private let point: NSPoint
    init(stage: Int, point: NSPoint) {
        reportedStage = stage
        self.point = point
        super.init()
    }
    required init?(coder: NSCoder) { nil }
    override var type: NSEvent.EventType { .pressure }
    override var stage: Int { reportedStage }
    override var locationInWindow: NSPoint { point }
}

private final class TrackingWindow: NSWindow {
    var trackedEvents: [NSEvent] = []
    override func nextEvent(matching mask: NSEvent.EventTypeMask, until expiration: Date?,
                            inMode mode: RunLoop.Mode, dequeue deqFlag: Bool) -> NSEvent? {
        guard !trackedEvents.isEmpty else { return nil }
        return deqFlag ? trackedEvents.removeFirst() : trackedEvents.first
    }
}
