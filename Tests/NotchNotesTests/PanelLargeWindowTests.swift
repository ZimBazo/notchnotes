import AppKit
import NotesCore
import NotesEditor
import XCTest
@testable import NotchNotes

@MainActor
final class PanelLargeWindowTests: XCTestCase {
    func testCompletedPinchesOpenAndReturnWithoutChangingTextSize() throws {
        let fixture = try LargeWindowFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let compactFrame = fixture.window.frame
        let pointSize = controller.textPreferences.pointSize

        fixture.sendPinch(phase: .began, amount: 0.10)
        fixture.sendPinch(phase: .changed, amount: 0.06)
        XCTAssertFalse(controller.isLargeWindow, "Crossing the threshold must wait for the completed gesture")
        fixture.sendPinch(phase: .ended, amount: 0)
        fixture.pump()
        XCTAssertTrue(controller.isLargeWindow)
        XCTAssertFalse(controller.isChangingWindowMode)
        XCTAssertEqual(fixture.recorder.transitions, 1)
        XCTAssertFalse(fixture.window.styleMask.contains(.fullScreen))

        fixture.sendPinch(phase: .began, amount: -0.08)
        fixture.sendPinch(phase: .changed, amount: -0.08)
        XCTAssertTrue(controller.isLargeWindow)
        fixture.sendPinch(phase: .ended, amount: 0)
        fixture.pump()
        XCTAssertFalse(controller.isLargeWindow)
        XCTAssertTrue(controller.isExpanded)
        XCTAssertEqual(fixture.window.frame, compactFrame)
        XCTAssertEqual(controller.textPreferences.pointSize, pointSize)
        XCTAssertEqual(fixture.recorder.transitions, 2)
        XCTAssertEqual(fixture.recorder.alignments, 0)
    }

    func testCancelledSmallWrongDirectionAndInvalidPinchesKeepCompactMode() throws {
        let fixture = try LargeWindowFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let pointSize = controller.textPreferences.pointSize
        let compactFrame = fixture.window.frame

        fixture.sendPinch(phase: .began, amount: 0.30)
        fixture.sendPinch(phase: .cancelled, amount: 0)
        fixture.sendPinch(phase: .began, amount: 0.149)
        fixture.sendPinch(phase: .ended, amount: 0)
        fixture.sendPinch(phase: .began, amount: -0.30)
        fixture.sendPinch(phase: .ended, amount: 0)
        fixture.sendPinch(phase: .began, amount: .nan)
        fixture.sendPinch(phase: .changed, amount: .infinity)
        fixture.sendPinch(phase: .changed, amount: -.infinity)
        fixture.sendPinch(phase: .ended, amount: 0)
        fixture.sendPinch(phase: .began, amount: 0.30, modifiers: .command)
        fixture.sendPinch(phase: .ended, amount: 0, modifiers: .command)
        fixture.sendPinch(phase: .began, amount: 0.30, location: NSPoint(x: -100, y: -100))
        fixture.sendPinch(phase: .changed, amount: 0.30)
        fixture.sendPinch(phase: .ended, amount: 0)

        XCTAssertFalse(controller.isLargeWindow)
        XCTAssertEqual(fixture.window.frame, compactFrame)
        XCTAssertEqual(fixture.recorder.transitions, 0)
        XCTAssertEqual(controller.textPreferences.pointSize, pointSize)
        fixture.sendPinch(phase: .began, amount: 0.15)
        fixture.sendPinch(phase: .ended, amount: 0)
        XCTAssertTrue(controller.isLargeWindow, "A rejected sequence must release ownership for the next pinch")
        XCTAssertEqual(controller.textPreferences.pointSize, pointSize)
    }

    func testPinchOverTheCollectionPreservesItsNavigationState() throws {
        let fixture = try LargeWindowFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        controller.toggleNotes()
        fixture.pump()
        let collection = try XCTUnwrap(fixture.descendants.compactMap { $0 as? NotesCollectionView }.first)
        let point = collection.convert(NSPoint(x: collection.bounds.midX, y: collection.bounds.midY), to: nil)
        let selectedID = fixture.store.selectedNoteID

        fixture.sendPinch(phase: .began, amount: 0.20, location: point)
        fixture.sendPinch(phase: .ended, amount: 0, location: point)
        fixture.pump()
        XCTAssertTrue(controller.isLargeWindow)
        XCTAssertTrue(controller.isShowingNotes)
        controller.setLargeWindow(false)
        fixture.pump()
        XCTAssertFalse(controller.isLargeWindow)
        XCTAssertTrue(controller.isShowingNotes)
        XCTAssertTrue(controller.isExpanded)
        XCTAssertEqual(fixture.store.selectedNoteID, selectedID)
    }

    func testLargeWindowHasNativeControlsAndRestoresTheSameCompactPanelOnBothEdges() throws {
        for edge in ScreenEdge.allCases {
            let fixture = try LargeWindowFixture(edge: edge)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = fixture.window
            controller.adjustSize(by: 36)
            fixture.pump()
            let compactFrame = window.frame
            let compactStyle = window.styleMask
            let compactBehavior = window.collectionBehavior
            let compactLevel = window.level
            controller.isPinned = true

            controller.setLargeWindow(true)
            fixture.pump()
            XCTAssertTrue(controller.isLargeWindow)
            XCTAssertTrue(controller.canToggleLargeWindow)
            XCTAssertFalse(controller.isChangingWindowMode)
            XCTAssertTrue(window.styleMask.contains([.titled, .closable, .miniaturizable, .resizable]))
            XCTAssertFalse(window.styleMask.contains(.fullScreen))
            XCTAssertFalse(window.styleMask.contains(.fullSizeContentView))
            XCTAssertTrue(window.collectionBehavior.contains(.managed))
            XCTAssertTrue(window.collectionBehavior.contains(.fullScreenNone))
            XCTAssertFalse(window.collectionBehavior.contains(.fullScreenPrimary))
            XCTAssertFalse(window.collectionBehavior.contains(.canJoinAllSpaces))
            XCTAssertEqual(window.level, .normal)
            XCTAssertTrue(window.hasShadow)
            XCTAssertTrue(window.isMovable)
            XCTAssertEqual(window.titleVisibility, .hidden)
            XCTAssertTrue(window.titlebarAppearsTransparent)
            XCTAssertNotNil(window.standardWindowButton(.closeButton))
            XCTAssertNotNil(window.standardWindowButton(.miniaturizeButton))
            XCTAssertNotNil(window.standardWindowButton(.zoomButton))
            let visible = fixture.screen.visibleFrame
            XCTAssertTrue(visible.contains(window.frame))
            XCTAssertEqual(window.frame.midX, visible.midX, accuracy: 1)
            XCTAssertEqual(window.frame.midY, visible.midY, accuracy: 1)
            XCTAssertLessThan(window.frame.width, visible.width)
            XCTAssertLessThan(window.frame.height, visible.height)
            XCTAssertEqual(controller.contentSize, try XCTUnwrap(window.contentView).bounds.size)
            XCTAssertLessThan(controller.contentSize.height, window.frame.height,
                              "The native titlebar must remain outside the writing surface")
            XCTAssertEqual(fixture.recorder.transitions, 1)

            controller.setLargeWindow(false)
            fixture.pump()
            XCTAssertFalse(controller.isLargeWindow)
            XCTAssertEqual(window.styleMask, compactStyle)
            XCTAssertEqual(window.collectionBehavior, compactBehavior)
            XCTAssertEqual(window.level, compactLevel)
            XCTAssertEqual(window.frame, compactFrame)
            XCTAssertEqual(controller.contentSize, compactFrame.size)
            XCTAssertFalse(window.hasShadow)
            XCTAssertFalse(window.isMovable)
            XCTAssertEqual(controller.edge, edge)
            XCTAssertTrue(controller.isExpanded)
            XCTAssertTrue(controller.isPinned)
            XCTAssertEqual(fixture.recorder.transitions, 2)
        }
    }

    func testMovingAndResizingTheLargeWindowDoesNotChangeCompactPreferences() throws {
        let fixture = try LargeWindowFixture(edge: .left)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        controller.adjustSize(by: 40)
        let compactFrame = fixture.window.frame
        let preferredWidth = fixture.defaults.double(forKey: "panel.expandedWidth")
        let preferredHeight = fixture.defaults.double(forKey: "panel.expandedHeight")
        controller.setLargeWindow(true)
        fixture.pump()
        try assertCompactCommandsAreBlocked(fixture)

        let start = fixture.window.frame
        let resized = NSRect(x: start.minX + 20, y: start.minY + 10,
                             width: start.width - 30, height: start.height - 20)
        fixture.window.setFrame(resized, display: true)
        controller.windowDidResize(Notification(name: NSWindow.didResizeNotification, object: fixture.window))
        fixture.pump()
        XCTAssertEqual(controller.contentSize, try XCTUnwrap(fixture.window.contentView).bounds.size)
        XCTAssertEqual(fixture.defaults.double(forKey: "panel.expandedWidth"), preferredWidth)
        XCTAssertEqual(fixture.defaults.double(forKey: "panel.expandedHeight"), preferredHeight)
        controller.setLargeWindow(false)
        fixture.pump()
        XCTAssertEqual(fixture.window.frame, compactFrame)
        XCTAssertEqual(controller.edge, .left)
        XCTAssertEqual(fixture.defaults.double(forKey: "panel.expandedWidth"), preferredWidth)
        XCTAssertEqual(fixture.defaults.double(forKey: "panel.expandedHeight"), preferredHeight)
    }

    func testRejectedCollapseDuringContextMenuDoesNotAffectLaterReturn() throws {
        let fixture = try LargeWindowFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        controller.toggleNotes()
        fixture.pump()
        controller.setLargeWindow(true)
        fixture.pump()
        let collection = try XCTUnwrap(fixture.descendants.compactMap { $0 as? NotesCollectionView }.first)
        let menu = NSMenu()
        collection.menuWillOpen(menu)
        XCTAssertFalse(controller.canToggleLargeWindow)
        controller.collapse()
        XCTAssertTrue(controller.isLargeWindow)
        XCTAssertTrue(controller.isExpanded)
        collection.menuDidClose(menu)

        controller.setLargeWindow(false)
        fixture.pump()
        XCTAssertFalse(controller.isLargeWindow)
        XCTAssertTrue(controller.isExpanded, "A rejected collapse must not hide the panel after a later return")
        XCTAssertTrue(controller.isShowingNotes)
    }

    func testNativeCloseReturnsToTheEdgeAndHidesWithoutDestroyingThePanel() throws {
        let fixture = try LargeWindowFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        controller.setLargeWindow(true)
        fixture.pump()
        let closeButton = try XCTUnwrap(fixture.window.standardWindowButton(.closeButton))
        XCTAssertTrue(closeButton.isEnabled)
        closeButton.performClick(nil)
        fixture.pump()
        XCTAssertFalse(controller.isLargeWindow)
        XCTAssertFalse(controller.isExpanded)
        XCTAssertTrue(controller.showsCollapsedTab)
        XCTAssertTrue(controller.window === fixture.window)
        controller.expand()
        fixture.pump()
        XCTAssertTrue(controller.isExpanded)
        XCTAssertTrue(controller.canToggleLargeWindow)
    }

    func testNativeZoomButtonReturnsToTheEdgeWithoutEnteringFullScreen() throws {
        let fixture = try LargeWindowFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        controller.setLargeWindow(true)
        fixture.pump()
        let zoomButton = try XCTUnwrap(fixture.window.standardWindowButton(.zoomButton))
        XCTAssertTrue(zoomButton.isEnabled)
        zoomButton.performClick(nil)
        fixture.pump()
        XCTAssertFalse(controller.isLargeWindow)
        XCTAssertTrue(controller.isExpanded)
        XCTAssertFalse(fixture.window.styleMask.contains(.fullScreen))
    }

    func testMenuCommandTogglesWindowAndDisablesCompactControls() throws {
        let fixture = try LargeWindowFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let commands = PanelCommands(controller: controller, textPreferences: controller.textPreferences)
        let menu = NSMenu()
        let toggle = commands.item(.toggleLargeWindow)
        let left = commands.item(.leftEdge)
        let right = commands.item(.rightEdge)
        let pin = commands.item(.togglePin)
        menu.addItem(toggle)
        let sizeMenu = PanelSizeMenu(controller: controller)
        let sizeItem = try XCTUnwrap(sizeMenu.items.first)
        XCTAssertTrue(commands.validateMenuItem(toggle))
        XCTAssertEqual(toggle.keyEquivalent, "f")
        XCTAssertEqual(toggle.keyEquivalentModifierMask, [.control, .command])
        XCTAssertTrue(sizeMenu.validateMenuItem(sizeItem))

        menu.performActionForItem(at: 0)
        fixture.pump()
        XCTAssertTrue(controller.isLargeWindow)
        XCTAssertTrue(commands.validateMenuItem(toggle))
        XCTAssertFalse(commands.validateMenuItem(left))
        XCTAssertFalse(commands.validateMenuItem(right))
        XCTAssertFalse(commands.validateMenuItem(pin))
        XCTAssertFalse(sizeMenu.validateMenuItem(sizeItem))
        menu.performActionForItem(at: 0)
        fixture.pump()
        XCTAssertFalse(controller.isLargeWindow)
        XCTAssertTrue(commands.validateMenuItem(left))
        XCTAssertTrue(commands.validateMenuItem(right))
        XCTAssertTrue(commands.validateMenuItem(pin))
        XCTAssertTrue(sizeMenu.validateMenuItem(sizeItem))
        XCTAssertEqual(right.state, .on)
        XCTAssertEqual(left.state, .off)
    }

    func testCollapsedAndPullingPanelsRejectLargeModeAndEscapeReturnsToTheExpandedPanel() throws {
        let fixture = try LargeWindowFixture(expanded: false)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        XCTAssertFalse(controller.canToggleLargeWindow)
        controller.setLargeWindow(true)
        fixture.sendPinch(phase: .began, amount: 0.30)
        fixture.sendPinch(phase: .ended, amount: 0)
        XCTAssertFalse(controller.isLargeWindow)
        controller.expand()
        fixture.pump()
        XCTAssertTrue(controller.beginPanelPull())
        controller.setLargeWindow(true)
        XCTAssertFalse(controller.isLargeWindow)
        controller.endPanelPull(true)
        fixture.pump()
        controller.toggleNotes()
        fixture.pump()
        controller.setLargeWindow(true)
        fixture.pump()
        controller.handleEscape()
        fixture.pump()
        XCTAssertFalse(controller.isLargeWindow)
        XCTAssertTrue(controller.isExpanded)
        XCTAssertTrue(controller.isShowingNotes)
        controller.handleEscape()
        XCTAssertFalse(controller.isShowingNotes)
        XCTAssertTrue(controller.isExpanded)
    }

    func testRoundTripKeepsTheMountedEditorSelectionUndoAndFirstResponder() throws {
        let fixture = try LargeWindowFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let editor = try XCTUnwrap(fixture.descendants.compactMap { $0 as? MarkdownTextView }.first)
        XCTAssertTrue(fixture.window.makeFirstResponder(editor))
        let source = editor.string
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        editor.insertText("!", replacementRange: editor.selectedRange())
        editor.breakUndoCoalescing()
        fixture.pump()
        let selection = NSRange(location: 4, length: 6)
        editor.setSelectedRange(selection)
        let undo = try XCTUnwrap(editor.undoManager)
        XCTAssertTrue(undo.canUndo)
        let selectedID = fixture.store.selectedNoteID

        controller.setLargeWindow(true)
        fixture.pump()
        controller.setLargeWindow(false)
        fixture.pump()
        let restored = try XCTUnwrap(fixture.descendants.compactMap { $0 as? MarkdownTextView }.first)
        XCTAssertTrue(restored === editor)
        XCTAssertTrue(fixture.window.firstResponder === editor)
        XCTAssertEqual(editor.selectedRange(), selection)
        XCTAssertEqual(editor.string, source + "!")
        XCTAssertEqual(fixture.store.selectedNoteID, selectedID)
        XCTAssertEqual(fixture.store.selectedNote.body, source + "!")
        XCTAssertTrue(undo.canUndo)
        undo.undo()
        fixture.pump()
        XCTAssertEqual(editor.string, source)
        XCTAssertEqual(fixture.store.selectedNote.body, source)
    }

    func testAnimationBlocksReentrantCommandsAndOnlySignalsCompletedTransitions() throws {
        let fixture = try LargeWindowFixture(reduceMotion: false)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let compactFrame = fixture.window.frame
        controller.setLargeWindow(true)
        XCTAssertTrue(controller.isLargeWindow)
        XCTAssertTrue(controller.isChangingWindowMode)
        XCTAssertFalse(controller.canToggleLargeWindow)
        XCTAssertEqual(fixture.recorder.transitions, 0)
        controller.setLargeWindow(false)
        fixture.pump(for: 0.05)
        XCTAssertTrue(controller.isLargeWindow)
        XCTAssertNotEqual(fixture.window.frame, compactFrame)
        fixture.finishTransition()
        XCTAssertTrue(controller.isLargeWindow)
        XCTAssertFalse(controller.isChangingWindowMode)
        XCTAssertEqual(fixture.recorder.transitions, 1)

        controller.setLargeWindow(false)
        XCTAssertTrue(controller.isChangingWindowMode)
        XCTAssertFalse(controller.canToggleLargeWindow)
        controller.setLargeWindow(true)
        fixture.finishTransition()
        XCTAssertFalse(controller.isLargeWindow)
        XCTAssertFalse(controller.isChangingWindowMode)
        XCTAssertEqual(fixture.window.frame, compactFrame)
        XCTAssertEqual(fixture.recorder.transitions, 2)
        XCTAssertTrue(controller.isExpanded)
    }

    func testHapticPreferenceIsReadWhenTheAnimationCompletes() throws {
        let fixture = try LargeWindowFixture(reduceMotion: false)
        defer { fixture.cleanUp() }
        fixture.controller.setLargeWindow(true)
        fixture.preferences.usesHapticFeedback = false
        fixture.finishTransition()
        XCTAssertEqual(fixture.recorder.transitions, 0)
        fixture.controller.setLargeWindow(false)
        fixture.preferences.usesHapticFeedback = true
        fixture.finishTransition()
        XCTAssertEqual(fixture.recorder.transitions, 1)
    }

    func testNativeLiveResizeFinishesTheCurrentModeTransitionBeforeTakingOver() throws {
        let fixture = try LargeWindowFixture(reduceMotion: false)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let compactFrame = fixture.window.frame
        let notification = Notification(name: NSWindow.willStartLiveResizeNotification, object: fixture.window)
        controller.setLargeWindow(true)
        fixture.pump(for: 0.04)
        XCTAssertTrue(controller.isChangingWindowMode)
        controller.windowWillStartLiveResize(notification)
        fixture.pump()
        XCTAssertTrue(controller.isLargeWindow)
        XCTAssertFalse(controller.isChangingWindowMode)
        XCTAssertEqual(fixture.window.frame, PanelGeometry.largeWindowFrame(visibleFrame: fixture.screen.visibleFrame))
        XCTAssertEqual(fixture.recorder.transitions, 1)
        XCTAssertEqual(controller.contentSize, try XCTUnwrap(fixture.window.contentView).bounds.size)

        controller.setLargeWindow(false)
        fixture.pump(for: 0.04)
        XCTAssertTrue(controller.isChangingWindowMode)
        controller.windowWillStartLiveResize(notification)
        fixture.pump(for: 0.25)
        XCTAssertFalse(controller.isLargeWindow)
        XCTAssertFalse(controller.isChangingWindowMode)
        XCTAssertTrue(controller.isExpanded)
        XCTAssertEqual(fixture.window.frame, compactFrame)
        XCTAssertEqual(fixture.recorder.transitions, 2, "The cancelled animation timer must not finish a second time")
        XCTAssertEqual(controller.contentSize, compactFrame.size)
    }

    func testLargeWindowEditorAndCollectionOffscreenSnapshots() throws {
        guard let path = ProcessInfo.processInfo.environment["NOTCHNOTES_SNAPSHOT_DIR"] else {
            throw XCTSkip("Set NOTCHNOTES_SNAPSHOT_DIR to capture offscreen previews.")
        }
        let fixture = try LargeWindowFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        for body in [
            "# На неделю\n\n- [ ] Забрать посылку\n- [x] Купить чай",
            "# Идеи\n\nБыстрые заметки рядом с рабочими окнами.",
            "# Место для мыслей\n\nСосредоточиться на тексте.\n\n## Проверить\n\n- [ ] Жесты трекпада\n- [x] Сохранение заметок\n\n**Выделение**, *курсив* и `код` остаются на месте."
        ] {
            fixture.store.createNote()
            fixture.store.updateSelectedBody(body)
        }
        fixture.pump()
        let editor = try XCTUnwrap(fixture.descendants.compactMap { $0 as? MarkdownTextView }.first)
        XCTAssertTrue(fixture.window.makeFirstResponder(editor))
        let source = editor.string
        let selectedID = fixture.store.selectedNoteID
        let selection = NSRange(location: 2, length: 5)
        editor.setSelectedRange(selection)
        controller.setLargeWindow(true)
        fixture.pump()
        let content = try XCTUnwrap(fixture.window.contentView)
        let pages = try XCTUnwrap(controller.swipeContentView)
        let resize = try XCTUnwrap(fixture.descendants.compactMap { $0 as? PanelResizeView }.first)
        XCTAssertEqual(controller.contentSize, content.bounds.size)
        XCTAssertGreaterThan(pages.document.bounds.width, 0)
        XCTAssertLessThanOrEqual(pages.document.bounds.width, 900)
        XCTAssertFalse(pages.document.isHidden)
        XCTAssertTrue(pages.collection.isHidden)
        XCTAssertFalse(editor.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(editor.isEditable)
        XCTAssertTrue(editor.isSelectable)
        XCTAssertFalse(resize.isEnabled)
        XCTAssertEqual(editor.selectedRange(), selection)
        XCTAssertTrue(fixture.window.firstResponder === editor)

        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        func capture(_ name: String) throws {
            let frameView = try XCTUnwrap(content.superview)
            let bitmap = try XCTUnwrap(frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds))
            frameView.cacheDisplay(in: frameView.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            XCTAssertGreaterThan(data.count, 300)
            try data.write(to: directory.appendingPathComponent(name), options: .atomic)
            XCTAssertFalse(fixture.window.isVisible)
            XCTAssertFalse(fixture.window.isKeyWindow)
        }
        try capture("notes-large-window-editor.png")
        controller.toggleNotes()
        fixture.pump()
        let collection = try XCTUnwrap(fixture.descendants.compactMap { $0 as? NotesCollectionView }.first)
        XCTAssertTrue(pages.document.isHidden)
        XCTAssertFalse(pages.collection.isHidden)
        XCTAssertTrue(collection.isInteractionEnabled)
        XCTAssertTrue(try XCTUnwrap(collection.tiles[selectedID]).button.isEnabled)
        XCTAssertEqual(fixture.store.selectedNoteID, selectedID)
        try capture("notes-large-window-collection.png")
        controller.closeNotes()
        fixture.pump()
        controller.setLargeWindow(false)
        fixture.pump()
        let restored = try XCTUnwrap(fixture.descendants.compactMap { $0 as? MarkdownTextView }.first)
        XCTAssertTrue(restored === editor)
        XCTAssertEqual(restored.string, source)
        XCTAssertEqual(restored.selectedRange(), selection)
        XCTAssertEqual(fixture.store.selectedNoteID, selectedID)
    }

    func testShutdownDuringAWindowModeAnimationCancelsItsCompletionAndAllowsReuse() throws {
        let fixture = try LargeWindowFixture(reduceMotion: false)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        controller.setLargeWindow(true)
        XCTAssertTrue(controller.isChangingWindowMode)
        controller.shutdown()
        fixture.pump(for: 0.25)
        XCTAssertNil(controller.window)
        XCTAssertFalse(controller.isExpanded)
        XCTAssertFalse(controller.isLargeWindow)
        XCTAssertFalse(controller.isChangingWindowMode)
        XCTAssertEqual(controller.contentOpacity, 0)
        XCTAssertEqual(fixture.recorder.transitions, 0)

        fixture.recorder.reduceMotion = true
        controller.preparePanel(on: fixture.screen)
        let replacement = try XCTUnwrap(controller.window)
        XCTAssertFalse(replacement === fixture.window)
        controller.expand()
        controller.setLargeWindow(true)
        replacement.contentView?.layoutSubtreeIfNeeded()
        XCTAssertTrue(controller.isLargeWindow)
        XCTAssertTrue(controller.isExpanded)
        XCTAssertTrue(replacement.canBecomeKey)
        XCTAssertFalse(replacement.styleMask.contains(.fullScreen))
        XCTAssertEqual(fixture.recorder.transitions, 1)
        XCTAssertFalse(replacement.isVisible)
    }

    private func assertCompactCommandsAreBlocked(_ fixture: LargeWindowFixture,
                                                  file: StaticString = #filePath, line: UInt = #line) throws {
        let controller = fixture.controller
        let frame = fixture.window.frame
        let overlay = try XCTUnwrap(fixture.descendants.compactMap { $0 as? PanelResizeView }.first)
        controller.setEdge(.right)
        controller.adjustSize(by: 100)
        controller.resetSize()
        XCTAssertFalse(controller.beginPanelPull(), file: file, line: line)
        XCTAssertFalse(overlay.isEnabled, file: file, line: line)
        XCTAssertEqual(controller.edge, .left, file: file, line: line)
        XCTAssertEqual(fixture.window.frame, frame, file: file, line: line)
    }
}

@MainActor
private final class LargeWindowFixture {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NotchNotes.LargeWindow.\(UUID())")
    private let suite = "NotchNotes.LargeWindow.\(UUID())"
    let defaults: UserDefaults
    let store: NotesStore
    let preferences: ToolbarPreferences
    let controller: PanelController
    let window: NSPanel
    let screen: NSScreen
    let recorder: LargeWindowRecorder

    init(edge: ScreenEdge = .right, expanded: Bool = true, reduceMotion: Bool = true) throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.screens.first else { throw XCTSkip("A display is required for window layout") }
        self.screen = screen
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(edge.rawValue, forKey: "panel.screenEdge")
        store = NotesStore(fileURL: directory.appendingPathComponent("notes.json"))
        store.updateSelectedBody("# Большое окно\n\nСохранить текст, выделение и историю отмены.")
        preferences = ToolbarPreferences(defaults: defaults)
        let recorder = LargeWindowRecorder()
        self.recorder = recorder
        let haptics = PanelHaptics(preferences: preferences,
                                   performAlignment: { recorder.alignments += 1 },
                                   performTransition: { recorder.transitions += 1 })
        controller = PanelController(store: store, toolbarPreferences: preferences, defaults: defaults,
                                     haptics: haptics, shouldReduceMotion: { recorder.reduceMotion })
        controller.preparePanel(on: screen)
        window = try XCTUnwrap(controller.window)
        if expanded { controller.expand() }
        pump()
        recorder.reduceMotion = reduceMotion
    }

    var descendants: [NSView] {
        func collect(_ view: NSView) -> [NSView] {
            view.subviews.flatMap { [$0] + collect($0) }
        }
        return window.contentView.map(collect) ?? []
    }

    func sendPinch(phase: NSEvent.Phase, amount: CGFloat,
                   location: NSPoint = NSPoint(x: 100, y: 100), modifiers: NSEvent.ModifierFlags = []) {
        window.sendEvent(LargeWindowPinchEvent(phase: phase, amount: amount, location: location,
                                              modifiers: modifiers, window: window))
    }

    func pump(for interval: TimeInterval = 0.04) {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: interval))
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(window.isKeyWindow)
    }

    func finishTransition() {
        let deadline = Date(timeIntervalSinceNow: 0.8)
        while controller.isChangingWindowMode, Date() < deadline { pump(for: 0.01) }
        XCTAssertFalse(controller.isChangingWindowMode, "Window transitions must finish without native Spaces callbacks")
        pump()
    }

    func cleanUp() {
        controller.shutdown()
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }
}

private final class LargeWindowRecorder {
    var transitions = 0
    var alignments = 0
    var reduceMotion = true
}

private final class LargeWindowPinchEvent: NSEvent {
    private let eventPhase: NSEvent.Phase
    private let amount: CGFloat
    private let point: NSPoint
    private let modifiers: NSEvent.ModifierFlags
    private weak var targetWindow: NSWindow?

    init(phase: NSEvent.Phase, amount: CGFloat, location: NSPoint,
         modifiers: NSEvent.ModifierFlags, window: NSWindow) {
        eventPhase = phase
        self.amount = amount
        point = location
        self.modifiers = modifiers
        targetWindow = window
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var type: NSEvent.EventType { .magnify }
    override var phase: NSEvent.Phase { eventPhase }
    override var magnification: CGFloat { amount }
    override var locationInWindow: NSPoint { point }
    override var modifierFlags: NSEvent.ModifierFlags { modifiers }
    override var window: NSWindow? { targetWindow }
    override var windowNumber: Int { targetWindow?.windowNumber ?? 0 }
}
