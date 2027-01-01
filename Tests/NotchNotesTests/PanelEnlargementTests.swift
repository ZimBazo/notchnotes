import AppKit
import NotesCore
import NotesEditor
import XCTest
@testable import NotchNotes

@MainActor
final class PanelEnlargementTests: XCTestCase {
    func testCompletedPinchesOpenAndReturnWithoutChangingTextSize() throws {
        let fixture = try EnlargementFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let compactFrame = fixture.window.frame
        let pointSize = controller.textPreferences.pointSize

        fixture.sendPinch(phase: .began, amount: 0.10)
        fixture.sendPinch(phase: .changed, amount: 0.06)
        XCTAssertFalse(controller.isEnlarged, "Crossing the threshold must wait for the completed gesture")
        fixture.sendPinch(phase: .ended, amount: 0)
        fixture.pump()
        XCTAssertTrue(controller.isEnlarged)
        XCTAssertFalse(controller.isChangingPanelSize)
        XCTAssertEqual(fixture.recorder.transitions, 1)
        XCTAssertFalse(fixture.window.styleMask.contains(.fullScreen))

        fixture.sendPinch(phase: .began, amount: -0.08)
        fixture.sendPinch(phase: .changed, amount: -0.08)
        XCTAssertTrue(controller.isEnlarged)
        fixture.sendPinch(phase: .ended, amount: 0)
        fixture.pump()
        XCTAssertFalse(controller.isEnlarged)
        XCTAssertTrue(controller.isExpanded)
        XCTAssertEqual(fixture.window.frame, compactFrame)
        XCTAssertEqual(controller.textPreferences.pointSize, pointSize)
        XCTAssertEqual(fixture.recorder.transitions, 2)
        XCTAssertEqual(fixture.recorder.alignments, 0)
    }

    func testCancelledSmallWrongDirectionAndInvalidPinchesKeepCompactMode() throws {
        let fixture = try EnlargementFixture()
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

        XCTAssertFalse(controller.isEnlarged)
        XCTAssertEqual(fixture.window.frame, compactFrame)
        XCTAssertEqual(fixture.recorder.transitions, 0)
        XCTAssertEqual(controller.textPreferences.pointSize, pointSize)
        fixture.sendPinch(phase: .began, amount: 0.15)
        fixture.sendPinch(phase: .ended, amount: 0)
        XCTAssertTrue(controller.isEnlarged, "A rejected sequence must release ownership for the next pinch")
        XCTAssertEqual(controller.textPreferences.pointSize, pointSize)
    }

    func testCancelledSmallAndWrongDirectionPinchesKeepTheEnlargedSize() throws {
        let fixture = try EnlargementFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        controller.setEnlargedPanel(true)
        let enlargedFrame = fixture.window.frame
        fixture.sendPinch(phase: .began, amount: -0.30)
        fixture.sendPinch(phase: .cancelled, amount: 0)
        fixture.sendPinch(phase: .began, amount: -0.149)
        fixture.sendPinch(phase: .ended, amount: 0)
        fixture.sendPinch(phase: .began, amount: 0.30)
        fixture.sendPinch(phase: .ended, amount: 0)
        XCTAssertTrue(controller.isEnlarged)
        XCTAssertEqual(fixture.window.frame, enlargedFrame)
        XCTAssertEqual(fixture.recorder.transitions, 1)
        fixture.sendPinch(phase: .began, amount: -0.15)
        fixture.sendPinch(phase: .ended, amount: 0)
        XCTAssertFalse(controller.isEnlarged)
        XCTAssertEqual(fixture.recorder.transitions, 2)
    }

    func testEnlargedPanelSwipesNavigateCancelAndCollapseOnBothEdges() throws {
        for edge in ScreenEdge.allCases {
            let fixture = try EnlargementFixture(edge: edge)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            controller.adjustSize(by: 30)
            let compactFrame = fixture.window.frame
            controller.setEnlargedPanel(true)
            fixture.pump()
            let enlargedFrame = fixture.window.frame
            let selectedID = fixture.store.selectedNoteID

            fixture.beginSwipe(x: 20)
            XCTAssertTrue(controller.isSwipingToNotes)
            fixture.swipes.deliver(amount: 0.5, phase: .changed)
            fixture.sendPinch(phase: .began, amount: -0.30)
            fixture.sendPinch(phase: .ended, amount: 0)
            XCTAssertTrue(controller.isEnlarged, "An active swipe must retain ownership over a pinch")
            fixture.swipes.deliver(amount: 1, complete: true)
            fixture.pump()
            XCTAssertTrue(controller.isShowingNotes)
            XCTAssertTrue(controller.isEnlarged)

            fixture.beginSwipe(x: -20)
            XCTAssertTrue(controller.isSwipingFromNotes)
            fixture.swipes.deliver(amount: -1, complete: true)
            fixture.pump()
            XCTAssertFalse(controller.isShowingNotes)
            XCTAssertTrue(controller.isEnlarged)
            XCTAssertEqual(fixture.window.frame, enlargedFrame)
            XCTAssertEqual(fixture.store.selectedNoteID, selectedID)

            fixture.beginSwipe(x: 20)
            fixture.swipes.deliver(amount: 1, complete: true)
            fixture.pump()
            fixture.beginSwipe(x: 20)
            XCTAssertTrue(controller.isPullingPanel)
            fixture.swipes.deliver(amount: 0.4, phase: .changed)
            XCTAssertLessThan(fixture.window.frame.width, enlargedFrame.width)
            XCTAssertEqual(edge == .right ? fixture.window.frame.maxX : fixture.window.frame.minX,
                           edge == .right ? enlargedFrame.maxX : enlargedFrame.minX)
            fixture.swipes.deliver(amount: 0, phase: .cancelled, complete: true)
            fixture.pump()
            XCTAssertTrue(controller.isEnlarged)
            XCTAssertTrue(controller.isExpanded)
            XCTAssertTrue(controller.isShowingNotes)
            XCTAssertEqual(fixture.window.frame, enlargedFrame)

            fixture.beginSwipe(x: 20)
            fixture.swipes.deliver(amount: 1, complete: true)
            fixture.pump()
            XCTAssertFalse(controller.isExpanded)
            XCTAssertFalse(controller.isEnlarged)
            XCTAssertTrue(controller.showsCollapsedTab)
            controller.expand()
            fixture.pump()
            XCTAssertEqual(fixture.window.frame, compactFrame)
        }
    }

    func testPinchOverTheCollectionPreservesItsNavigationState() throws {
        let fixture = try EnlargementFixture()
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
        XCTAssertTrue(controller.isEnlarged)
        XCTAssertTrue(controller.isShowingNotes)
        controller.setEnlargedPanel(false)
        fixture.pump()
        XCTAssertFalse(controller.isEnlarged)
        XCTAssertTrue(controller.isShowingNotes)
        XCTAssertTrue(controller.isExpanded)
        XCTAssertEqual(fixture.store.selectedNoteID, selectedID)
    }

    func testEnlargementKeepsTheSameEdgeSurfaceAndRestoresCompactGeometryOnBothEdges() throws {
        for edge in ScreenEdge.allCases {
            let fixture = try EnlargementFixture(edge: edge)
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

            controller.setEnlargedPanel(true)
            fixture.pump()
            XCTAssertTrue(controller.isEnlarged)
            XCTAssertTrue(controller.canToggleEnlargedPanel)
            XCTAssertFalse(controller.isChangingPanelSize)
            XCTAssertTrue(controller.window === window)
            XCTAssertEqual(window.styleMask, compactStyle)
            XCTAssertEqual(window.collectionBehavior, compactBehavior)
            XCTAssertEqual(window.level, compactLevel)
            XCTAssertFalse(window.hasShadow)
            XCTAssertFalse(window.isMovable)
            XCTAssertEqual(window.frame, PanelGeometry.enlargedPanelFrame(
                screenFrame: fixture.screen.frame, visibleFrame: fixture.screen.visibleFrame,
                edge: edge, compactSize: compactFrame.size, centerY: compactFrame.midY))
            XCTAssertGreaterThanOrEqual(window.frame.width, compactFrame.width)
            XCTAssertGreaterThanOrEqual(window.frame.height, compactFrame.height)
            XCTAssertEqual(edge == .right ? window.frame.maxX : window.frame.minX,
                           edge == .right ? fixture.screen.frame.maxX : fixture.screen.frame.minX)
            XCTAssertEqual(controller.contentSize, try XCTUnwrap(window.contentView).bounds.size)
            XCTAssertEqual(controller.contentSize, window.frame.size)
            let overlay = try XCTUnwrap(fixture.descendants.compactMap { $0 as? PanelResizeView }.first)
            XCTAssertTrue(overlay.isEnabled)
            XCTAssertEqual(fixture.recorder.transitions, 1)

            controller.setEnlargedPanel(false)
            fixture.pump()
            XCTAssertFalse(controller.isEnlarged)
            XCTAssertEqual(window.frame, compactFrame)
            XCTAssertEqual(controller.contentSize, compactFrame.size)
            XCTAssertEqual(controller.edge, edge)
            XCTAssertTrue(controller.isExpanded)
            XCTAssertTrue(controller.isPinned)
            XCTAssertEqual(fixture.recorder.transitions, 2)
        }
    }

    func testResizingTheEnlargedPanelKeepsCompactPreferencesAndEdgeControlsAvailable() throws {
        let fixture = try EnlargementFixture(edge: .left)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        controller.adjustSize(by: 40)
        let compactFrame = fixture.window.frame
        let preferredWidth = fixture.defaults.double(forKey: "panel.expandedWidth")
        let preferredHeight = fixture.defaults.double(forKey: "panel.expandedHeight")
        controller.setEnlargedPanel(true)
        fixture.pump()
        let enlargedFrame = fixture.window.frame
        controller.adjustSize(by: -40)
        fixture.pump()
        XCTAssertLessThan(fixture.window.frame.width, enlargedFrame.width)
        XCTAssertEqual(fixture.defaults.double(forKey: "panel.expandedWidth"), preferredWidth)
        XCTAssertEqual(fixture.defaults.double(forKey: "panel.expandedHeight"), preferredHeight)

        let overlay = try XCTUnwrap(fixture.descendants.compactMap { $0 as? PanelResizeView }.first)
        XCTAssertTrue(overlay.isEnabled)
        XCTAssertTrue(try XCTUnwrap(overlay.onBegin)())
        try XCTUnwrap(overlay.onResize)(NSPoint(x: -30, y: 0), .width)
        overlay.onEnd?()
        fixture.pump()
        XCTAssertEqual(fixture.defaults.double(forKey: "panel.expandedWidth"), preferredWidth)
        XCTAssertEqual(fixture.defaults.double(forKey: "panel.expandedHeight"), preferredHeight)
        controller.setEdge(.right)
        fixture.pump()
        XCTAssertEqual(controller.edge, .right)
        XCTAssertEqual(fixture.window.frame.maxX, fixture.screen.frame.maxX)
        XCTAssertTrue(controller.beginPanelPull())
        controller.endPanelPull(true)
        fixture.pump()
        XCTAssertTrue(controller.isEnlarged)

        controller.setEnlargedPanel(false)
        fixture.pump()
        XCTAssertEqual(fixture.window.frame.size, compactFrame.size)
        XCTAssertEqual(fixture.window.frame.midY, compactFrame.midY)
        XCTAssertEqual(fixture.defaults.double(forKey: "panel.expandedWidth"), preferredWidth)
        XCTAssertEqual(fixture.defaults.double(forKey: "panel.expandedHeight"), preferredHeight)
    }

    func testRejectedCollapseDuringContextMenuDoesNotAffectLaterReturn() throws {
        let fixture = try EnlargementFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        controller.toggleNotes()
        fixture.pump()
        controller.setEnlargedPanel(true)
        fixture.pump()
        let collection = try XCTUnwrap(fixture.descendants.compactMap { $0 as? NotesCollectionView }.first)
        let menu = NSMenu()
        collection.menuWillOpen(menu)
        XCTAssertFalse(controller.canToggleEnlargedPanel)
        controller.collapse()
        XCTAssertTrue(controller.isEnlarged)
        XCTAssertTrue(controller.isExpanded)
        collection.menuDidClose(menu)

        controller.setEnlargedPanel(false)
        fixture.pump()
        XCTAssertFalse(controller.isEnlarged)
        XCTAssertTrue(controller.isExpanded, "A rejected collapse must not hide the panel after a later return")
        XCTAssertTrue(controller.isShowingNotes)
    }

    func testCollapsingAnEnlargedPanelReopensAtTheSavedCompactSize() throws {
        let fixture = try EnlargementFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        controller.adjustSize(by: 40)
        let compactFrame = fixture.window.frame
        controller.setEnlargedPanel(true)
        fixture.pump()
        controller.adjustSize(by: -20)
        controller.collapse()
        fixture.pump()
        XCTAssertFalse(controller.isEnlarged)
        XCTAssertFalse(controller.isExpanded)
        XCTAssertTrue(controller.showsCollapsedTab)
        XCTAssertTrue(controller.window === fixture.window)
        controller.expand()
        fixture.pump()
        XCTAssertTrue(controller.isExpanded)
        XCTAssertTrue(controller.canToggleEnlargedPanel)
        XCTAssertEqual(fixture.window.frame, compactFrame)
    }

    func testResetWhileEnlargedRestoresTheStandardPanelSize() throws {
        let fixture = try EnlargementFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        controller.adjustSize(by: 40)
        controller.setEnlargedPanel(true)
        controller.resetSize()
        fixture.pump()
        XCTAssertFalse(controller.isEnlarged)
        XCTAssertTrue(controller.isExpanded)
        var expectedFrame = PanelGeometry.expandedFrame(
            screenFrame: fixture.screen.frame, visibleFrame: fixture.screen.visibleFrame,
            edge: controller.edge, size: PanelGeometry.defaultSize)
        expectedFrame.origin.y.round(.down)
        XCTAssertEqual(fixture.window.frame, expectedFrame)
        XCTAssertNil(fixture.defaults.object(forKey: "panel.expandedWidth"))
        XCTAssertNil(fixture.defaults.object(forKey: "panel.expandedHeight"))
    }

    func testMenuCommandTogglesEnlargementAndKeepsPanelControlsAvailable() throws {
        let fixture = try EnlargementFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let commands = PanelCommands(controller: controller, textPreferences: controller.textPreferences)
        let menu = NSMenu()
        let toggle = commands.item(.toggleEnlargedPanel)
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
        XCTAssertTrue(controller.isEnlarged)
        XCTAssertTrue(commands.validateMenuItem(toggle))
        XCTAssertEqual(toggle.title, "Обычный размер панели")
        XCTAssertTrue(commands.validateMenuItem(left))
        XCTAssertTrue(commands.validateMenuItem(right))
        XCTAssertTrue(commands.validateMenuItem(pin))
        XCTAssertTrue(sizeMenu.validateMenuItem(sizeItem))
        menu.performActionForItem(at: 0)
        fixture.pump()
        XCTAssertFalse(controller.isEnlarged)
        XCTAssertTrue(commands.validateMenuItem(left))
        XCTAssertTrue(commands.validateMenuItem(right))
        XCTAssertTrue(commands.validateMenuItem(pin))
        XCTAssertTrue(sizeMenu.validateMenuItem(sizeItem))
        XCTAssertEqual(right.state, .on)
        XCTAssertEqual(left.state, .off)
    }

    func testCollapsedAndPullingPanelsRejectEnlargementAndEscapePreservesCollection() throws {
        let fixture = try EnlargementFixture(expanded: false)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        XCTAssertFalse(controller.canToggleEnlargedPanel)
        controller.setEnlargedPanel(true)
        fixture.sendPinch(phase: .began, amount: 0.30)
        fixture.sendPinch(phase: .ended, amount: 0)
        XCTAssertFalse(controller.isEnlarged)
        controller.expand()
        fixture.pump()
        XCTAssertTrue(controller.beginPanelPull())
        controller.setEnlargedPanel(true)
        XCTAssertFalse(controller.isEnlarged)
        controller.endPanelPull(true)
        fixture.pump()
        controller.toggleNotes()
        fixture.pump()
        controller.setEnlargedPanel(true)
        fixture.pump()
        controller.handleEscape()
        fixture.pump()
        XCTAssertFalse(controller.isEnlarged)
        XCTAssertTrue(controller.isExpanded)
        XCTAssertTrue(controller.isShowingNotes)
        controller.handleEscape()
        XCTAssertFalse(controller.isShowingNotes)
        XCTAssertTrue(controller.isExpanded)
    }

    func testRoundTripKeepsTheMountedEditorSelectionUndoAndFirstResponder() throws {
        let fixture = try EnlargementFixture()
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

        controller.setEnlargedPanel(true)
        fixture.pump()
        controller.setEnlargedPanel(false)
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

    func testSizeAnimationReversesFromVisibleFrameAndOnlySignalsCompletedTransitions() throws {
        let fixture = try EnlargementFixture(reduceMotion: false)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let compactFrame = fixture.window.frame
        controller.setEnlargedPanel(true)
        XCTAssertTrue(controller.isEnlarged)
        XCTAssertTrue(controller.isChangingPanelSize)
        XCTAssertTrue(controller.canToggleEnlargedPanel)
        XCTAssertEqual(fixture.recorder.transitions, 0)
        fixture.pump(for: 0.05)
        let reversingFrame = fixture.window.frame
        controller.setEnlargedPanel(false)
        XCTAssertEqual(fixture.window.frame, reversingFrame, "Reversing must keep the displayed frame")
        XCTAssertFalse(controller.isEnlarged)
        fixture.finishTransition()
        XCTAssertEqual(fixture.window.frame, compactFrame)
        XCTAssertFalse(controller.isEnlarged)
        XCTAssertEqual(fixture.recorder.transitions, 1, "An interrupted target must not emit feedback")

        controller.setEnlargedPanel(true)
        fixture.finishTransition()
        XCTAssertTrue(controller.isEnlarged)
        XCTAssertFalse(controller.isChangingPanelSize)
        XCTAssertEqual(fixture.recorder.transitions, 2)

        controller.setEnlargedPanel(false)
        XCTAssertTrue(controller.isChangingPanelSize)
        XCTAssertTrue(controller.canToggleEnlargedPanel)
        fixture.pump(for: 0.05)
        let returningFrame = fixture.window.frame
        controller.setEnlargedPanel(true)
        XCTAssertEqual(fixture.window.frame, returningFrame)
        fixture.finishTransition()
        XCTAssertTrue(controller.isEnlarged)
        XCTAssertFalse(controller.isChangingPanelSize)
        XCTAssertEqual(fixture.recorder.transitions, 3)
        controller.setEnlargedPanel(false)
        fixture.finishTransition()
        XCTAssertEqual(fixture.window.frame, compactFrame)
        XCTAssertEqual(fixture.recorder.transitions, 4)
        XCTAssertTrue(controller.isExpanded)
    }

    func testHapticPreferenceIsReadWhenTheAnimationCompletes() throws {
        let fixture = try EnlargementFixture(reduceMotion: false)
        defer { fixture.cleanUp() }
        fixture.controller.setEnlargedPanel(true)
        fixture.preferences.usesHapticFeedback = false
        fixture.finishTransition()
        XCTAssertEqual(fixture.recorder.transitions, 0)
        fixture.controller.setEnlargedPanel(false)
        fixture.preferences.usesHapticFeedback = true
        fixture.finishTransition()
        XCTAssertEqual(fixture.recorder.transitions, 1)
    }

    func testSizeAnimationKeepsTheOuterEdgeFixedAndBlocksResizeUntilCompletion() throws {
        for edge in ScreenEdge.allCases {
            let fixture = try EnlargementFixture(edge: edge, reduceMotion: false)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let compactFrame = fixture.window.frame
            let overlay = try XCTUnwrap(fixture.descendants.compactMap { $0 as? PanelResizeView }.first)
            controller.setEnlargedPanel(true)
            fixture.pump(for: 0.04)
            XCTAssertTrue(controller.isChangingPanelSize)
            XCTAssertFalse(overlay.isEnabled)
            XCTAssertFalse(try XCTUnwrap(overlay.onBegin)())
            XCTAssertEqual(edge == .right ? fixture.window.frame.maxX : fixture.window.frame.minX,
                           edge == .right ? compactFrame.maxX : compactFrame.minX)
            controller.setEdge(edge == .right ? .left : .right)
            controller.adjustSize(by: 100)
            controller.resetSize()
            XCTAssertEqual(controller.edge, edge)
            XCTAssertTrue(controller.isExpanded)
            fixture.finishTransition()
            XCTAssertTrue(overlay.isEnabled)
            XCTAssertTrue(controller.isEnlarged)
            XCTAssertEqual(fixture.recorder.transitions, 1)
            controller.setEnlargedPanel(false)
            fixture.finishTransition()
            XCTAssertEqual(fixture.window.frame, compactFrame)
            XCTAssertTrue(overlay.isEnabled)
            XCTAssertEqual(fixture.recorder.transitions, 2)
        }
    }

    func testEnlargementSpringFitsAvailableSpaceAndSettlesAtTheExactTargetOnBothEdges() throws {
        for edge in ScreenEdge.allCases {
            let fixture = try EnlargementFixture(edge: edge, reduceMotion: false)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let compact = fixture.window.frame
            var target = PanelGeometry.enlargedPanelFrame(screenFrame: fixture.screen.frame,
                                                          visibleFrame: fixture.screen.visibleFrame, edge: edge,
                                                          compactSize: compact.size, centerY: compact.midY)
            target.origin.y.round(.down)
            let available = PanelGeometry.expandedFrame(screenFrame: fixture.screen.frame,
                                                         visibleFrame: fixture.screen.visibleFrame, edge: edge,
                                                         size: NSSize(width: 1_000_000, height: 1_000_000))
            controller.setEnlargedPanel(true)
            var peakWidth = compact.width
            let deadline = Date(timeIntervalSinceNow: 0.5)
            while controller.isChangingPanelSize, Date() < deadline {
                fixture.pump(for: 0.002)
                let frame = fixture.window.frame
                peakWidth = max(peakWidth, frame.width)
                XCTAssertLessThanOrEqual(frame.width, target.width + (target.width - compact.width) * 0.02 + 1)
                XCTAssertLessThanOrEqual(frame.height, target.height + (target.height - compact.height) * 0.02 + 1)
                XCTAssertTrue(available.insetBy(dx: -1, dy: -1).contains(frame))
                XCTAssertEqual(edge == .right ? frame.maxX : frame.minX,
                               edge == .right ? fixture.screen.frame.maxX : fixture.screen.frame.minX, accuracy: 0.5)
            }
            XCTAssertFalse(controller.isChangingPanelSize)
            if available.width > target.width + 2, target.width > compact.width + 100 {
                XCTAssertGreaterThan(peakWidth, target.width + 0.5,
                                     "A visible enlargement should include the small spring peak")
            }
            XCTAssertEqual(fixture.window.frame, target)
            XCTAssertEqual(controller.contentSize, target.size)
            controller.setEnlargedPanel(false)
            fixture.finishTransition()
            XCTAssertEqual(fixture.window.frame, compact)

            controller.adjustSize(by: 1_000_000)
            let resizeDeadline = Date(timeIntervalSinceNow: 0.5)
            while controller.isTransitioning, Date() < resizeDeadline { fixture.pump(for: 0.002) }
            XCTAssertFalse(controller.isTransitioning)
            let maximum = fixture.window.frame
            controller.setEnlargedPanel(true)
            fixture.finishTransition()
            XCTAssertEqual(fixture.window.frame, maximum,
                           "A panel already at the display limit must not jump or shrink when enlarged")
            XCTAssertTrue(available.insetBy(dx: -1, dy: -1).contains(fixture.window.frame))
        }
    }

    func testPullAndCollapseCanInterruptEnlargementWithoutAStaleCompletion() throws {
        let fixture = try EnlargementFixture(reduceMotion: false)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let compactFrame = fixture.window.frame
        controller.setEnlargedPanel(true)
        fixture.pump(for: 0.05)
        let movingFrame = fixture.window.frame
        let handle = try XCTUnwrap(fixture.descendants.compactMap { $0 as? PanelPullControl }.first)
        XCTAssertTrue(handle.isEnabled, "The visible handle must accept an actual pointer grab")
        XCTAssertTrue(controller.beginPanelPull())
        XCTAssertFalse(controller.isChangingPanelSize)
        XCTAssertEqual(fixture.window.frame, movingFrame)
        controller.updatePanelPull(0)
        XCTAssertEqual(fixture.window.frame, movingFrame)
        controller.updatePanelPull(10_000)
        controller.endPanelPull(false)
        fixture.pump(for: 0.4)
        XCTAssertFalse(controller.isExpanded)
        XCTAssertFalse(controller.isEnlarged)
        XCTAssertEqual(fixture.recorder.transitions, 0)
        controller.expand()
        fixture.pump(for: 0.3)
        XCTAssertEqual(fixture.window.frame, compactFrame)
        controller.setEnlargedPanel(true)
        fixture.pump(for: 0.05)
        controller.collapse()
        fixture.pump(for: 0.4)
        XCTAssertFalse(controller.isExpanded)
        XCTAssertFalse(controller.isChangingPanelSize)
        XCTAssertEqual(fixture.recorder.transitions, 0)
    }

    func testPinchCanReverseAnEnlargementBeforeItsAnimationFinishes() throws {
        let fixture = try EnlargementFixture(reduceMotion: false)
        defer { fixture.cleanUp() }
        let compact = fixture.window.frame
        fixture.sendPinch(phase: .began, amount: 0.2)
        fixture.sendPinch(phase: .ended, amount: 0)
        fixture.pump(for: 0.05)
        XCTAssertTrue(fixture.controller.isChangingPanelSize)
        let moving = fixture.window.frame
        fixture.sendPinch(phase: .began, amount: -0.2)
        fixture.sendPinch(phase: .ended, amount: 0)
        XCTAssertEqual(fixture.window.frame, moving)
        XCTAssertFalse(fixture.controller.isEnlarged)
        fixture.finishTransition()
        XCTAssertEqual(fixture.window.frame, compact)
        XCTAssertEqual(fixture.recorder.transitions, 1)
    }

    func testReduceMotionDuringEnlargementFinishesAtTheTargetWithoutLateFrames() throws {
        let fixture = try EnlargementFixture(reduceMotion: false)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        controller.setEnlargedPanel(true)
        fixture.pump(for: 0.04)
        XCTAssertTrue(controller.isChangingPanelSize)
        fixture.recorder.reduceMotion = true
        controller.accessibilityMotionDidChange()
        XCTAssertFalse(controller.isChangingPanelSize)
        XCTAssertTrue(controller.isEnlarged)
        XCTAssertTrue(try XCTUnwrap(fixture.descendants.compactMap { $0 as? PanelResizeView }.first).isEnabled)
        let target = fixture.window.frame
        fixture.pump(for: 0.4)
        XCTAssertEqual(fixture.window.frame, target)
        XCTAssertEqual(fixture.recorder.transitions, 1)
    }

    func testPullInterruptingRestorationClearsTheOldEnlargedSizeBeforeLaterResizing() throws {
        let fixture = try EnlargementFixture(reduceMotion: false)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        controller.setEnlargedPanel(true)
        fixture.finishTransition()
        controller.setEnlargedPanel(false)
        fixture.pump(for: 0.05)
        XCTAssertTrue(controller.beginPanelPull())
        controller.endPanelPull(true)
        fixture.pump(for: 0.3)
        XCTAssertFalse(controller.isEnlarged)
        controller.adjustSize(by: 800)
        fixture.pump(for: 0.25)
        let resizedCompact = fixture.window.frame
        controller.setEnlargedPanel(true)
        fixture.finishTransition()
        XCTAssertGreaterThanOrEqual(fixture.window.frame.width, resizedCompact.width,
                                    "A cancelled restoration must not retain an obsolete smaller enlargement")
        XCTAssertGreaterThanOrEqual(fixture.window.frame.height, resizedCompact.height)
    }

    func testEnlargedPanelEditorAndCollectionOffscreenSnapshots() throws {
        guard let path = ProcessInfo.processInfo.environment["NOTCHNOTES_SNAPSHOT_DIR"] else {
            throw XCTSkip("Set NOTCHNOTES_SNAPSHOT_DIR to capture offscreen previews.")
        }
        let fixture = try EnlargementFixture()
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
        controller.setEnlargedPanel(true)
        fixture.pump()
        let content = try XCTUnwrap(fixture.window.contentView)
        let pages = try XCTUnwrap(controller.swipeContentView)
        let resize = try XCTUnwrap(fixture.descendants.compactMap { $0 as? PanelResizeView }.first)
        XCTAssertEqual(controller.contentSize, content.bounds.size)
        XCTAssertGreaterThan(pages.document.bounds.width, 0)
        XCTAssertLessThanOrEqual(pages.document.bounds.width, content.bounds.width)
        XCTAssertFalse(pages.document.isHidden)
        XCTAssertTrue(pages.collection.isHidden)
        XCTAssertFalse(editor.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(editor.isEditable)
        XCTAssertTrue(editor.isSelectable)
        XCTAssertTrue(resize.isEnabled)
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
        try capture("notes-enlarged-panel-editor.png")
        controller.toggleNotes()
        fixture.pump()
        let collection = try XCTUnwrap(fixture.descendants.compactMap { $0 as? NotesCollectionView }.first)
        XCTAssertTrue(pages.document.isHidden)
        XCTAssertFalse(pages.collection.isHidden)
        XCTAssertTrue(collection.isInteractionEnabled)
        XCTAssertTrue(try XCTUnwrap(collection.tiles[selectedID]).button.isEnabled)
        XCTAssertEqual(fixture.store.selectedNoteID, selectedID)
        try capture("notes-enlarged-panel-collection.png")
        controller.closeNotes()
        fixture.pump()
        controller.setEnlargedPanel(false)
        fixture.pump()
        let restored = try XCTUnwrap(fixture.descendants.compactMap { $0 as? MarkdownTextView }.first)
        XCTAssertTrue(restored === editor)
        XCTAssertEqual(restored.string, source)
        XCTAssertEqual(restored.selectedRange(), selection)
        XCTAssertEqual(fixture.store.selectedNoteID, selectedID)
    }

    func testShutdownDuringAPanelSizeAnimationCancelsItsCompletionAndAllowsReuse() throws {
        let fixture = try EnlargementFixture(reduceMotion: false)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        controller.setEnlargedPanel(true)
        XCTAssertTrue(controller.isChangingPanelSize)
        controller.shutdown()
        fixture.pump(for: 0.25)
        XCTAssertNil(controller.window)
        XCTAssertFalse(controller.isExpanded)
        XCTAssertFalse(controller.isEnlarged)
        XCTAssertFalse(controller.isChangingPanelSize)
        XCTAssertEqual(controller.contentOpacity, 0)
        XCTAssertEqual(fixture.recorder.transitions, 0)

        fixture.recorder.reduceMotion = true
        controller.preparePanel(on: fixture.screen)
        let replacement = try XCTUnwrap(controller.window)
        XCTAssertFalse(replacement === fixture.window)
        controller.expand()
        controller.setEnlargedPanel(true)
        replacement.contentView?.layoutSubtreeIfNeeded()
        XCTAssertTrue(controller.isEnlarged)
        XCTAssertTrue(controller.isExpanded)
        XCTAssertTrue(replacement.canBecomeKey)
        XCTAssertFalse(replacement.styleMask.contains(.fullScreen))
        XCTAssertEqual(fixture.recorder.transitions, 1)
        XCTAssertFalse(replacement.isVisible)
    }
}

@MainActor
private final class EnlargementFixture {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NotchNotes.Enlargement.\(UUID())")
    private let suite = "NotchNotes.Enlargement.\(UUID())"
    let defaults: UserDefaults
    let store: NotesStore
    let preferences: ToolbarPreferences
    let controller: PanelController
    let window: NSPanel
    let screen: NSScreen
    let recorder: EnlargementRecorder
    let swipes: EnlargementSwipeDriver

    init(edge: ScreenEdge = .right, expanded: Bool = true, reduceMotion: Bool = true) throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.screens.first else { throw XCTSkip("A display is required for window layout") }
        self.screen = screen
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(edge.rawValue, forKey: "panel.screenEdge")
        store = NotesStore(fileURL: directory.appendingPathComponent("notes.json"))
        store.updateSelectedBody("# Большая панель\n\nСохранить текст, выделение и историю отмены.")
        preferences = ToolbarPreferences(defaults: defaults)
        let recorder = EnlargementRecorder()
        self.recorder = recorder
        let haptics = PanelHaptics(preferences: preferences,
                                   performAlignment: { recorder.alignments += 1 },
                                   performTransition: { recorder.transitions += 1 })
        let swipes = EnlargementSwipeDriver()
        self.swipes = swipes
        controller = PanelController(store: store, toolbarPreferences: preferences, defaults: defaults,
                                     haptics: haptics, gestureHandler: swipes.handler,
                                     shouldReduceMotion: { recorder.reduceMotion })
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
        window.sendEvent(EnlargementPinchEvent(phase: phase, amount: amount, location: location,
                                              modifiers: modifiers, window: window))
    }

    func beginSwipe(x: CGFloat) {
        window.scrollWheel(with: EnlargementScrollEvent(x: x, window: window))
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
        while controller.isChangingPanelSize, Date() < deadline { pump(for: 0.01) }
        XCTAssertFalse(controller.isChangingPanelSize, "Panel size transitions must finish without native Spaces callbacks")
        pump()
    }

    func cleanUp() {
        controller.shutdown()
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }
}

private final class EnlargementRecorder {
    var transitions = 0
    var alignments = 0
    var reduceMotion = true
}

private final class EnlargementPinchEvent: NSEvent {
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

@MainActor
private final class EnlargementSwipeDriver {
    lazy var handler = PanelGestureHandler(isSwipeNavigationEnabled: { true }, trackSwipe: {
        [unowned self] _, _, _, _, callback in
        callbackID = UUID()
        trackingCallback = callback
        deliver(amount: 0, phase: .began)
    })
    private var trackingCallback: PanelGestureHandler.SwipeTrackingHandler?
    private var callbackID = UUID()

    func deliver(amount: CGFloat, phase: NSEvent.Phase = [], complete: Bool = false) {
        guard let callback = trackingCallback else { return }
        let id = callbackID
        var stop = ObjCBool(false)
        callback(amount, phase, complete, &stop)
        if (complete || stop.boolValue), callbackID == id { trackingCallback = nil }
    }
}

private final class EnlargementScrollEvent: NSEvent {
    private let x: CGFloat
    private weak var targetWindow: NSWindow?

    init(x: CGFloat, window: NSWindow) {
        self.x = x
        targetWindow = window
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var type: NSEvent.EventType { .scrollWheel }
    override var phase: NSEvent.Phase { .began }
    override var momentumPhase: NSEvent.Phase { [] }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
    override var deltaX: CGFloat { x }
    override var deltaY: CGFloat { 0 }
    override var scrollingDeltaX: CGFloat { x }
    override var scrollingDeltaY: CGFloat { 0 }
    override var hasPreciseScrollingDeltas: Bool { true }
    override var isDirectionInvertedFromDevice: Bool { true }
    override var locationInWindow: NSPoint { NSPoint(x: 100, y: 100) }
    override var window: NSWindow? { targetWindow }
    override var windowNumber: Int { targetWindow?.windowNumber ?? 0 }
}
