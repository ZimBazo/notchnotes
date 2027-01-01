import AppKit
import NotesCore
import NotesEditor
import XCTest
@testable import NotchNotes

@MainActor
final class PanelInteractionTests: XCTestCase {
    // Synthetic wheel events enter the panel responder directly to verify its
    // controller, mounted views and native callback lifecycle. Native forwarding
    // through NSScrollView is covered separately by PanelScrollRoutingTests.
    func testShortReleaseSettlementMovesMountedSurfacesAndNextGestureCanTakeOver() throws {
        for edge in ScreenEdge.allCases {
            let driver = InteractionSwipeDriver()
            let fixture = try InteractionFixture(edge: edge, swipeDriver: driver, reduceMotion: false)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            let collapsed = window.frame
            let tab = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? CollapsedTabControl }.first)
            let location = tab.convert(NSPoint(x: tab.bounds.midX, y: tab.bounds.midY), to: nil)
            window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: -20,
                                                   location: location, window: window))
            driver.deliver(amount: -0.65, phase: .changed)
            let trackedFrame = window.frame
            driver.deliver(amount: -0.65, phase: .ended)
            XCTAssertEqual(window.frame, trackedFrame, "Release must start settling from the visible frame")
            XCTAssertFalse(controller.isExpanded)
            XCTAssertTrue(controller.isPullingPanel, "Physical release must preserve the visible panel until its short settlement finishes")
            let releasedFrame = window.frame
            runMainRunLoop(until: { window.frame.width > releasedFrame.width })
            XCTAssertGreaterThan(window.frame.width, releasedFrame.width,
                                 "The mounted panel must advance after release without another native callback")

            // A second physical gesture must take over without waiting for the
            // released predecessor's application animation.
            window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: 20, window: window))
            XCTAssertTrue(controller.isExpanded)
            XCTAssertTrue(controller.isSwipingToNotes)
            driver.deliver(amount: 0.65, phase: .changed)
            driver.deliver(amount: 0.65, phase: .ended)
            XCTAssertTrue(controller.isSwipingNotes)
            XCTAssertFalse(controller.isShowingNotes)
            runMainRunLoop(until: { !controller.isSwipingNotes })
            XCTAssertFalse(controller.isSwipingNotes)
            XCTAssertTrue(controller.isShowingNotes, "Notes must finish settling within 250 ms without more native callbacks")

            window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: 20, window: window))
            driver.deliver(amount: 0.65, phase: .changed)
            driver.deliver(amount: 0.65, phase: .ended)
            XCTAssertTrue(controller.isPullingPanel)
            let closingFrame = window.frame
            runMainRunLoop(until: { !controller.isPullingPanel })
            XCTAssertLessThan(window.frame.width, closingFrame.width)
            XCTAssertFalse(controller.isExpanded)
            XCTAssertFalse(controller.isTransitioning, "Closing must finish within 250 ms without a second panel animation")
            XCTAssertEqual(window.frame, collapsed)
            XCTAssertFalse(window.isVisible)
        }
    }

    func testNativeSwipeProgressMovesRenderedDocumentWithoutWaitingForAnotherRunLoop() throws {
        let driver = InteractionSwipeDriver()
        let fixture = try InteractionFixture(swipeDriver: driver, reduceMotion: false)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        controller.expand()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.28))
        fixture.pump()
        let content = try XCTUnwrap(window.contentView)
        let editor = try XCTUnwrap(descendants(content).compactMap { $0 as? MarkdownTextView }.first)
        let origin = editor.convert(.zero, to: content).x
        window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: 20, window: window))
        XCTAssertEqual(editor.convert(.zero, to: content).x, origin, accuracy: 0.5,
                       "The view must use native progress rather than infer a separate displacement")
        driver.deliver(amount: 0.1, phase: .changed)
        XCTAssertGreaterThan(editor.convert(.zero, to: content).x, origin + 10,
                             "The first native progress callback must move the document immediately")

        // Several native callbacks can arrive before SwiftUI's next update.
        // The visible document must follow every sample, including a reversal.
        driver.deliver(amount: 0.55, phase: .changed)
        let advanced = editor.convert(.zero, to: content).x
        XCTAssertGreaterThan(advanced, origin + 100,
                             "The document must move with each native callback, without a run-loop pump")
        if let path = ProcessInfo.processInfo.environment["NOTCHNOTES_SNAPSHOT_DIR"] {
            let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent("swipe-scroll-slide.png"), options: .atomic)
        }
        driver.deliver(amount: 0.20, phase: .changed)
        let reversed = editor.convert(.zero, to: content).x
        XCTAssertLessThan(reversed, advanced - 50, "Reversing the fingers must immediately reverse the document")
        XCTAssertGreaterThan(reversed, origin)
        driver.deliver(amount: 0, phase: .cancelled, complete: true)
        fixture.pump()
        XCTAssertFalse(controller.isShowingNotes)
        XCTAssertEqual(editor.convert(.zero, to: content).x, origin, accuracy: 0.5)
        XCTAssertFalse(window.isVisible)
    }

    func testReduceMotionSwipeUpdatesOpacityImmediatelyWithoutMovingOrRebuildingTheDocument() throws {
        let driver = InteractionSwipeDriver()
        let fixture = try InteractionFixture(swipeDriver: driver)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        controller.expand()
        fixture.pump()
        let surface = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? PanelSwipeContentView }.first)
        let editor = try XCTUnwrap(descendants(surface.document).compactMap { $0 as? MarkdownTextView }.first)
        let documentFrame = surface.document.frame
        let collectionFrame = surface.collection.frame
        window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: 20, window: window))
        var modelUpdates = 0
        let subscription = controller.objectWillChange.sink { modelUpdates += 1 }
        defer { subscription.cancel() }
        for amount: CGFloat in [0.2, 0.4, 0.65, 0.3] {
            driver.deliver(amount: amount, phase: .changed)
            XCTAssertEqual(surface.document.frame, documentFrame)
            XCTAssertEqual(surface.collection.frame, collectionFrame)
            XCTAssertEqual(surface.document.alphaValue, 1 - amount, accuracy: 0.001)
            XCTAssertEqual(surface.collection.alphaValue, amount, accuracy: 0.001)
        }
        XCTAssertEqual(modelUpdates, 0, "Tracking must not invalidate the SwiftUI document on every sample")
        XCTAssertTrue(descendants(surface.document).contains { $0 === editor })
        driver.deliver(amount: 0, phase: .cancelled, complete: true)
        fixture.pump()
        XCTAssertEqual(surface.document.alphaValue, 1)
        XCTAssertTrue(surface.collection.isHidden)
        XCTAssertFalse(controller.isShowingNotes)
    }

    func testPullTracksPointerOnBothEdgesAndCancellationRestoresTabWithoutFeedback() throws {
        for edge in ScreenEdge.allCases {
            let fixture = try InteractionFixture(edge: edge)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            let collapsed = window.frame
            XCTAssertTrue(controller.beginPanelPull())
            let direction: CGFloat = edge == .right ? -1 : 1
            controller.updatePanelPull(direction * 100)
            XCTAssertEqual(window.frame.width, collapsed.width + 100, accuracy: 0.5)
            XCTAssertTrue(controller.isPullingPanel)
            XCTAssertTrue(controller.showsCollapsedTab)
            XCTAssertFalse(controller.isExpanded)
            if edge == .right {
                XCTAssertEqual(window.frame.maxX, collapsed.maxX, accuracy: 0.5)
            } else {
                XCTAssertEqual(window.frame.minX, collapsed.minX, accuracy: 0.5)
            }
            controller.updatePanelPull(.nan)
            controller.endPanelPull(true)
            XCTAssertEqual(window.frame, collapsed)
            XCTAssertFalse(controller.isPullingPanel)
            XCTAssertFalse(controller.isExpanded)
            XCTAssertEqual(fixture.feedbackCount, 0)
            XCTAssertFalse(window.isVisible)
        }
    }

    func testPullCommitsOpenAndCloseOnceAndKeepsEditorTextSelectionAndUndo() throws {
        let fixture = try InteractionFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        XCTAssertTrue(controller.beginPanelPull())
        controller.updatePanelPull(-400)
        controller.endPanelPull(false)
        fixture.pump()
        XCTAssertTrue(controller.isExpanded)
        XCTAssertEqual(fixture.feedbackCount, 1)
        let editor = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? MarkdownTextView }.first)
        let source = editor.string
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        editor.insertText("!", replacementRange: editor.selectedRange())
        editor.breakUndoCoalescing()
        let selection = NSRange(location: 2, length: 3)
        editor.setSelectedRange(selection)
        let undo = try XCTUnwrap(editor.undoManager)
        XCTAssertTrue(undo.canUndo)
        XCTAssertTrue(controller.beginPanelPull())
        controller.updatePanelPull(400)
        controller.endPanelPull(false)
        fixture.pump()
        XCTAssertFalse(controller.isExpanded)
        XCTAssertEqual(fixture.feedbackCount, 2)
        XCTAssertEqual(fixture.store.selectedNote.body, source + "!")
        controller.expand()
        fixture.pump()
        XCTAssertTrue(descendants(window.contentView).contains { $0 === editor })
        XCTAssertEqual(editor.selectedRange(), selection)
        undo.undo()
        fixture.pump()
        XCTAssertEqual(editor.string, source)
        XCTAssertFalse(window.isVisible)
    }

    func testTwoSeparateBackSwipesShowCollectionThenCollapseAndPreserveSelectedNote() throws {
        let fixture = try InteractionFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        controller.expand()
        fixture.pump()
        let selectedID = fixture.store.selectedNoteID
        window.sendEvent(BackSwipeEvent())
        fixture.pump()
        XCTAssertTrue(controller.isShowingNotes)
        XCTAssertTrue(controller.isExpanded)
        XCTAssertEqual(fixture.store.selectedNoteID, selectedID)
        window.sendEvent(BackSwipeEvent())
        fixture.pump()
        XCTAssertFalse(controller.isExpanded)
        XCTAssertFalse(controller.isShowingNotes)
        XCTAssertEqual(fixture.store.selectedNoteID, selectedID)
        XCTAssertEqual(fixture.feedbackCount, 0)
        XCTAssertFalse(window.isVisible)
    }

    func testLeftSwipeOverTabThenTwoSeparateRightSwipesWorkOnBothScreenEdges() throws {
        for edge in ScreenEdge.allCases {
            let fixture = try InteractionFixture(edge: edge)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            let tab = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? CollapsedTabControl }.first)
            let location = tab.convert(NSPoint(x: tab.bounds.midX, y: tab.bounds.midY), to: nil)
            let selectedID = fixture.store.selectedNoteID
            let body = fixture.store.selectedNote.body
            XCTAssertFalse(window.isKeyWindow)

            // AppKit discrete swipes use +1 for a physical left swipe and -1 for right.
            window.sendEvent(NavigationGestureEvent(.swipe, x: 1, location: location, window: window))
            fixture.pump()
            XCTAssertTrue(controller.isExpanded, "Left should open the tab on \(edge)")
            XCTAssertFalse(controller.isShowingNotes)
            window.sendEvent(NavigationGestureEvent(.swipe, x: 1, window: window))
            fixture.pump()
            XCTAssertTrue(controller.isExpanded)
            XCTAssertFalse(controller.isShowingNotes, "Left inside the panel should not navigate back")

            window.sendEvent(NavigationGestureEvent(.swipe, x: -1, window: window))
            fixture.pump()
            XCTAssertTrue(controller.isExpanded)
            XCTAssertTrue(controller.isShowingNotes)
            window.sendEvent(NavigationGestureEvent(.swipe, x: -1, window: window))
            fixture.pump()
            XCTAssertFalse(controller.isExpanded)
            XCTAssertFalse(controller.isShowingNotes)
            XCTAssertEqual(fixture.store.selectedNoteID, selectedID)
            XCTAssertEqual(fixture.store.selectedNote.body, body)
            XCTAssertFalse(window.isVisible)
            XCTAssertFalse(NSApp.isActive)
        }
    }

    func testCollapsedTabRequiresItsOpaqueHitRegionAndRejectsRightVerticalAndPinchGestures() throws {
        for edge in ScreenEdge.allCases {
            let driver = InteractionSwipeDriver()
            let fixture = try InteractionFixture(edge: edge, swipeDriver: driver)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            let tab = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? CollapsedTabControl }.first)
            let center = tab.convert(NSPoint(x: tab.bounds.midX, y: tab.bounds.midY), to: nil)
            let innerX = edge == .right ? tab.bounds.minX + 1 : tab.bounds.maxX - 1
            let corner = NSPoint(x: innerX, y: tab.bounds.minY + 1)
            XCTAssertFalse(EdgeSurface(edge: edge).path(in: tab.bounds).contains(corner))
            let transparentLocation = tab.convert(corner, to: nil)
            let outsideLocation = NSPoint(x: -20, y: -20)
            let collapsedFrame = window.frame

            for location in [transparentLocation, outsideLocation] {
                window.sendEvent(NavigationGestureEvent(.swipe, x: 1, location: location, window: window))
                window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: -20,
                                                       location: location, window: window))
                XCTAssertFalse(controller.isExpanded)
                XCTAssertEqual(driver.started, 0)
            }
            window.sendEvent(NavigationGestureEvent(.swipe, x: -1, location: center, window: window))
            window.sendEvent(NavigationGestureEvent(.swipe, x: 0, y: 1, location: center, window: window))
            window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: 2, y: 20,
                                                   location: center, window: window))
            window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .changed, x: 0, y: 40,
                                                   location: center, window: window))
            window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .ended, x: 0,
                                                   location: center, window: window))
            window.sendEvent(PinchEvent(phase: .began, amount: 0.5, location: center))
            window.sendEvent(PinchEvent(phase: .ended, amount: 0, location: center))
            fixture.pump()
            XCTAssertFalse(controller.isExpanded)
            XCTAssertEqual(driver.started, 0)
            XCTAssertEqual(window.frame, collapsedFrame)
            XCTAssertEqual(controller.textPreferences.pointSize, 16)
            XCTAssertFalse(window.isVisible)
            XCTAssertFalse(NSApp.isActive)
        }
    }

    func testPanelSurfaceAcceptsSwipesOverContentToolbarAndBackgroundButNotTransparentCorners() throws {
        for edge in ScreenEdge.allCases {
            let driver = InteractionSwipeDriver()
            let fixture = try InteractionFixture(edge: edge, swipeDriver: driver)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            controller.expand()
            fixture.pump()
            let content = try XCTUnwrap(window.contentView)
            let editor = try XCTUnwrap(descendants(content).compactMap { $0 as? MarkdownTextView }.first)
            let toolbar = try XCTUnwrap(descendants(content).compactMap { $0 as? NotePickerControl }.first)
            let points = [
                editor.convert(NSPoint(x: editor.bounds.midX, y: editor.bounds.midY), to: nil),
                toolbar.convert(NSPoint(x: toolbar.bounds.midX, y: toolbar.bounds.midY), to: nil),
                NSPoint(x: edge == .right ? 20 : content.bounds.width - 20, y: content.bounds.midY)
            ]
            for (index, point) in points.enumerated() {
                window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: 20,
                                                       location: point, window: window))
                XCTAssertEqual(driver.started, index + 1, "A swipe must work directly over every part of the panel")
                driver.deliver(amount: 0, phase: .cancelled, complete: true)
                fixture.pump()
            }
            let transparent = NSPoint(x: edge == .right ? 1 : content.bounds.width - 1, y: 1)
            XCTAssertFalse(EdgeSurface(edge: edge).path(in: content.bounds).contains(transparent))
            window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: 20,
                                                   location: transparent, window: window))
            XCTAssertEqual(driver.started, points.count, "The transparent corner is outside the panel surface")
            XCTAssertFalse(window.isVisible)
        }
    }

    func testLeftSwipeOnCollectionSurfaceReturnsToDocumentAndCanBeCancelled() throws {
        for edge in ScreenEdge.allCases {
            for inverted in [true, false] {
                let driver = InteractionSwipeDriver()
                let fixture = try InteractionFixture(edge: edge, swipeDriver: driver, reduceMotion: false)
                defer { fixture.cleanUp() }
                let controller = fixture.controller
                let window = try XCTUnwrap(controller.window)
                controller.expand()
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.28))
                fixture.pump()
                let editor = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? MarkdownTextView }.first)
                let source = editor.string
                let selection = NSRange(location: 2, length: 3)
                editor.setSelectedRange(selection)
                let selectedID = fixture.store.selectedNoteID
                controller.toggleNotes()
                fixture.pump()
                let collection = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? NotesCollectionView }.first)
                let tile = try XCTUnwrap(collection.tiles[selectedID]?.button)
                window.makeFirstResponder(tile)
                let location = tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil)
                let sign: CGFloat = inverted ? -1 : 1

                window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: sign * 20,
                                                       location: location, inverted: inverted, window: window))
                XCTAssertEqual(driver.started, 1, "A left swipe over a tile must begin returning to the document")
                driver.deliver(amount: sign * 0.35, phase: .changed)
                fixture.pump()
                XCTAssertEqual(controller.backGestureProgress, 0.35, accuracy: 0.001)
                XCTAssertTrue(controller.isShowingNotes, "The current mode must remain cancellable")
                driver.deliver(amount: sign * 0.35, phase: .cancelled)
                XCTAssertTrue(controller.isSwipingFromNotes)
                runMainRunLoop(until: { !controller.isSwipingNotes })
                fixture.pump()
                XCTAssertTrue(controller.isShowingNotes)
                XCTAssertTrue(window.firstResponder === tile)

                window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: sign * 20,
                                                       location: location, inverted: inverted, window: window))
                driver.deliver(amount: sign, phase: .ended, complete: true)
                fixture.pump()
                XCTAssertFalse(controller.isShowingNotes)
                XCTAssertTrue(controller.isExpanded)
                XCTAssertFalse(controller.isTransitioning)
                XCTAssertTrue(descendants(window.contentView).contains { $0 === editor })
                XCTAssertEqual(editor.string, source)
                XCTAssertEqual(editor.selectedRange(), selection)
                XCTAssertEqual(fixture.store.selectedNoteID, selectedID)
                window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .changed, x: -sign * 80,
                                                       inverted: inverted, window: window))
                XCTAssertEqual(driver.started, 2, "The remainder of one swipe must not navigate again")
                XCTAssertFalse(window.isVisible)
            }
        }
    }

    func testDiscreteLeftAndRightSwipesWorkOverCollectionToolbarAndBackground() throws {
        let fixture = try InteractionFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        controller.expand()
        controller.toggleNotes()
        fixture.pump()
        let toolbar = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? NotePickerControl }.first)
        let collection = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? NotesCollectionView }.first)
        let tile = try XCTUnwrap(collection.tiles[fixture.store.selectedNoteID]?.button)
        let points = [
            tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil),
            toolbar.convert(NSPoint(x: toolbar.bounds.midX, y: toolbar.bounds.midY), to: nil),
            NSPoint(x: 20, y: window.frame.height / 2)
        ]
        for point in points {
            window.sendEvent(NavigationGestureEvent(.swipe, x: 1, location: point, window: window))
            fixture.pump()
            XCTAssertFalse(controller.isShowingNotes, "Left must return to the document directly from the surface")
            window.sendEvent(NavigationGestureEvent(.swipe, x: -1, location: point, window: window))
            fixture.pump()
            XCTAssertTrue(controller.isShowingNotes, "Right must reveal the collection directly from the surface")
            XCTAssertTrue(controller.isExpanded)
        }
    }

    func testSurfaceSwipeReturnsToReadingModeAndCancellationRestoresCollectionFocus() throws {
        let driver = InteractionSwipeDriver()
        let fixture = try InteractionFixture(swipeDriver: driver)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        controller.expand()
        controller.toggleMarkdownPreview()
        controller.toggleNotes()
        fixture.pump()
        let collection = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? NotesCollectionView }.first)
        let tile = try XCTUnwrap(collection.tiles[fixture.store.selectedNoteID]?.button)
        window.makeFirstResponder(tile)
        let location = tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil)
        window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: -20,
                                               location: location, window: window))
        driver.deliver(amount: -0.65, phase: .changed)
        fixture.pump()
        XCTAssertTrue(controller.isSwipingFromNotes)
        let preview = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? NSTextView }
            .first { $0.accessibilityLabel() == "Просмотр Markdown" })
        XCTAssertFalse(preview.string.isEmpty, "The reading view must be present while the swipe is in progress")
        XCTAssertFalse(preview.isSelectable)
        if let path = ProcessInfo.processInfo.environment["NOTCHNOTES_SNAPSHOT_DIR"] {
            let content = try XCTUnwrap(window.contentView)
            let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent("swipe-document-progress.png"), options: .atomic)
        }
        driver.deliver(amount: 0, phase: .cancelled, complete: true)
        fixture.pump()
        XCTAssertTrue(controller.isShowingNotes)
        XCTAssertTrue(controller.isPreviewingMarkdown)
        XCTAssertTrue(window.firstResponder === tile)

        window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: -20,
                                               location: location, window: window))
        driver.deliver(amount: -1, phase: .ended, complete: true)
        fixture.pump()
        XCTAssertFalse(controller.isShowingNotes)
        XCTAssertTrue(controller.isPreviewingMarkdown)
        XCTAssertFalse(controller.isSwipingNotes)
        let restored = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? NSTextView }
            .first { $0.accessibilityLabel() == "Просмотр Markdown" })
        XCTAssertTrue(restored.isSelectable)
        XCTAssertTrue(window.firstResponder === restored)
        let previewPoint = restored.convert(NSPoint(x: restored.bounds.midX, y: restored.bounds.midY), to: nil)
        window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: 0, y: 20,
                                               location: previewPoint, window: window))
        window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .changed, x: 0, y: 40,
                                               location: previewPoint, window: window))
        window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .ended, x: 0,
                                               location: previewPoint, window: window))
        XCTAssertEqual(driver.started, 2, "Pure vertical samples must not start panel navigation")
        XCTAssertFalse(controller.isShowingNotes)
        XCTAssertFalse(window.isVisible)
    }

    func testOpeningSwipeMovesPanelWhileFingerIsStillMovingBeforeRelease() throws {
        for edge in ScreenEdge.allCases {
            let driver = InteractionSwipeDriver()
            let fixture = try InteractionFixture(edge: edge, swipeDriver: driver)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            let tab = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? CollapsedTabControl }.first)
            let location = tab.convert(NSPoint(x: tab.bounds.midX, y: tab.bounds.midY), to: nil)
            let collapsed = window.frame

            window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: -20,
                                                   location: location, window: window))
            XCTAssertEqual(driver.started, 1)
            driver.deliver(amount: -0.35, phase: .changed)

            XCTAssertGreaterThan(window.frame.width, collapsed.width + 20,
                                 "Opening must visibly follow the active swipe before release")
            if edge == .right {
                XCTAssertEqual(window.frame.maxX, collapsed.maxX, accuracy: 0.5)
            } else {
                XCTAssertEqual(window.frame.minX, collapsed.minX, accuracy: 0.5)
            }

            driver.deliver(amount: 0, phase: .cancelled, complete: true)
            fixture.pump()
            XCTAssertEqual(window.frame, collapsed)
            XCTAssertFalse(controller.isExpanded)
            XCTAssertFalse(window.isVisible)
        }
    }

    func testNativeSwipeAtVisibleEndpointsCommitsOnReleaseAndClosingTracksTheFinger() throws {
        for edge in ScreenEdge.allCases {
            let driver = InteractionSwipeDriver()
            let fixture = try InteractionFixture(edge: edge, swipeDriver: driver, reduceMotion: false)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            let tab = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? CollapsedTabControl }.first)
            let location = tab.convert(NSPoint(x: tab.bounds.midX, y: tab.bounds.midY), to: nil)
            let collapsed = window.frame

            window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: -20,
                                                   location: location, window: window))
            driver.deliver(amount: -1, phase: .ended)
            XCTAssertTrue(controller.isExpanded, "An endpoint already reached by the fingers must commit at release")
            XCTAssertFalse(controller.isPullingPanel)
            XCTAssertGreaterThan(window.frame.width, collapsed.width + 20)
            let fullyRevealed = window.frame
            driver.deliver(amount: -1, complete: true)
            XCTAssertTrue(controller.isExpanded)
            XCTAssertFalse(controller.isTransitioning, "An already visible endpoint needs no extra animation")
            XCTAssertFalse(controller.isPullingPanel)
            XCTAssertEqual(window.frame, fullyRevealed)
            fixture.pump()

            window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: 20, window: window))
            driver.deliver(amount: 1, phase: .ended, complete: true)
            XCTAssertTrue(controller.isShowingNotes)
            fixture.pump()
            window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: 20, window: window))
            driver.deliver(amount: 0.35, phase: .changed)
            XCTAssertLessThan(window.frame.width, fullyRevealed.width - 20,
                              "Closing must visibly follow the active swipe")
            XCTAssertGreaterThan(window.frame.width, collapsed.width)
            if edge == .right {
                XCTAssertEqual(window.frame.maxX, collapsed.maxX, accuracy: 0.5)
            } else {
                XCTAssertEqual(window.frame.minX, collapsed.minX, accuracy: 0.5)
            }
            driver.deliver(amount: 1, phase: .ended, complete: true)
            XCTAssertFalse(controller.isExpanded)
            XCTAssertFalse(controller.isTransitioning, "An already visible endpoint needs no extra animation")
            XCTAssertFalse(controller.isPullingPanel)
            XCTAssertEqual(window.frame, collapsed)
            XCTAssertFalse(window.isVisible)
        }
    }

    func testCancelledNotesSwipeRevealsCollectionDuringMovementAndPreservesEditorSelectionAndUndo() throws {
        let driver = InteractionSwipeDriver()
        let fixture = try InteractionFixture(swipeDriver: driver, reduceMotion: false)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        controller.expand()
        runMainRunLoop(until: { !controller.isTransitioning })
        fixture.pump()
        let editor = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? MarkdownTextView }.first)
        let source = editor.string
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        editor.insertText("!", replacementRange: editor.selectedRange())
        editor.breakUndoCoalescing()
        let selection = NSRange(location: 2, length: 3)
        editor.setSelectedRange(selection)
        window.makeFirstResponder(editor)
        let undo = try XCTUnwrap(editor.undoManager)
        XCTAssertTrue(undo.canUndo)

        window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: 20, window: window))
        driver.deliver(amount: 0.35, phase: .changed)
        XCTAssertTrue(controller.isSwipingToNotes, "The collection must be revealed while fingers are moving")
        XCTAssertEqual(controller.backGestureProgress, 0.35, accuracy: 0.001)
        XCTAssertFalse(controller.isShowingNotes, "Navigation remains cancellable until release")
        fixture.pump()
        if let path = ProcessInfo.processInfo.environment["NOTCHNOTES_SNAPSHOT_DIR"] {
            let content = try XCTUnwrap(window.contentView)
            let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent("swipe-notes-progress.png"), options: .atomic)
            XCTAssertFalse(window.isVisible)
        }
        let releasedFrame = editor.convert(editor.bounds, to: window.contentView)
        driver.deliver(amount: 0.35, phase: .cancelled)
        XCTAssertTrue(controller.isSwipingToNotes)
        XCTAssertEqual(editor.convert(editor.bounds, to: window.contentView), releasedFrame,
                       "Cancellation must begin at the visible document frame")
        runMainRunLoop(until: { !controller.isSwipingNotes })
        fixture.pump()
        XCTAssertFalse(controller.isSwipingToNotes)
        XCTAssertEqual(controller.backGestureProgress, 0)
        XCTAssertFalse(controller.isShowingNotes)
        XCTAssertTrue(controller.isExpanded)
        XCTAssertTrue(descendants(window.contentView).contains { $0 === editor })
        XCTAssertEqual(editor.selectedRange(), selection)
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertEqual(fixture.store.selectedNote.body, source + "!")
        undo.undo()
        fixture.pump()
        XCTAssertEqual(editor.string, source)
        XCTAssertEqual(fixture.store.selectedNote.body, source)
        XCTAssertFalse(window.isVisible)
    }

    func testCancelledNotesSwipePreservesToolbarFocusInEditingAndReadingModes() throws {
        for readingMode in [false, true] {
            let driver = InteractionSwipeDriver()
            let fixture = try InteractionFixture(swipeDriver: driver)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            controller.expand()
            if readingMode { controller.toggleMarkdownPreview() }
            fixture.pump()
            let picker = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? NotePickerControl }.first)
            XCTAssertTrue(window.makeFirstResponder(picker))
            fixture.pump()
            XCTAssertTrue(window.firstResponder === picker)
            let focusRequest = controller.focusRequest

            window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: 20, window: window))
            driver.deliver(amount: 0.35, phase: .changed)
            fixture.pump()
            XCTAssertTrue(controller.isSwipingToNotes)
            driver.deliver(amount: 0, phase: .cancelled, complete: true)
            fixture.pump()
            fixture.pump()

            XCTAssertFalse(controller.isSwipingToNotes)
            XCTAssertFalse(controller.isShowingNotes)
            XCTAssertEqual(controller.focusRequest, focusRequest)
            XCTAssertTrue(window.firstResponder === picker,
                          "Cancelling a swipe must preserve toolbar focus in \(readingMode ? "reading" : "editing") mode")
            XCTAssertFalse(window.isVisible)
        }
    }

    func testInterruptingPartialPanelSwipesClearsInteractionAndIgnoresLaterScrollEvents() throws {
        enum Interruption: CaseIterable { case modifier, collapse, switchEdge, shutdown }
        for startsExpanded in [false, true] {
            for interruption in Interruption.allCases {
                let driver = InteractionSwipeDriver()
                let fixture = try InteractionFixture(swipeDriver: driver)
                defer { fixture.cleanUp() }
                let controller = fixture.controller
                let window = try XCTUnwrap(controller.window)
                var location = NSPoint(x: 100, y: 100)
                if startsExpanded {
                    controller.expand()
                    controller.toggleNotes()
                    fixture.pump()
                } else {
                    let tab = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? CollapsedTabControl }.first)
                    location = tab.convert(NSPoint(x: tab.bounds.midX, y: tab.bounds.midY), to: nil)
                }
                let sign: CGFloat = startsExpanded ? 1 : -1
                window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: sign * 20,
                                                       location: location, window: window))
                driver.deliver(amount: sign * 0.35, phase: .changed)
                XCTAssertTrue(controller.isPullingPanel)

                switch interruption {
                case .modifier:
                    window.sendEvent(NavigationGestureEvent(.flagsChanged, x: 0, modifiers: .option, window: window))
                case .collapse:
                    controller.collapse()
                case .switchEdge:
                    controller.setEdge(.left)
                case .shutdown:
                    controller.shutdown()
                }

                XCTAssertFalse(controller.isPullingPanel, "Partial swipe must stop after \(interruption)")
                XCTAssertFalse(controller.isTransitioning)
                XCTAssertFalse(controller.isSwipingToNotes)
                XCTAssertEqual(controller.backGestureProgress, 0)
                let settledFrame = controller.window?.frame
                let settledExpansion = controller.isExpanded
                driver.deliver(amount: sign, phase: .ended, complete: true)
                fixture.pump()
                XCTAssertEqual(controller.window?.frame, settledFrame, "Later scroll events must not resume the interrupted swipe")
                XCTAssertEqual(controller.isExpanded, settledExpansion)
                if interruption == .shutdown {
                    XCTAssertNil(controller.window)
                } else {
                    XCTAssertEqual(controller.isExpanded, interruption == .collapse ? false : startsExpanded)
                }
                XCTAssertFalse(window.isVisible)
            }
        }
    }

    func testFluidLeftOpenAndRightNavigationKeepPhysicalDirectionsForBothScrollPreferences() throws {
        for edge in ScreenEdge.allCases {
            for inverted in [true, false] {
                let driver = InteractionSwipeDriver()
                let fixture = try InteractionFixture(edge: edge, swipeDriver: driver)
                defer { fixture.cleanUp() }
                let controller = fixture.controller
                let window = try XCTUnwrap(controller.window)
                let tab = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? CollapsedTabControl }.first)
                let location = tab.convert(NSPoint(x: tab.bounds.midX, y: tab.bounds.midY), to: nil)
                let rightSign: CGFloat = inverted ? 1 : -1
                let leftSign = -rightSign
                window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: leftSign * 20,
                                                       location: location, inverted: inverted, window: window))
                XCTAssertEqual(driver.started, 1)
                XCTAssertEqual(driver.directions.last, .left)
                driver.deliver(amount: leftSign * 0.6, phase: .changed)
                XCTAssertFalse(controller.isExpanded)
                driver.deliver(amount: leftSign, phase: .ended)
                XCTAssertTrue(controller.isExpanded, "A visible endpoint commits immediately at physical release")
                driver.deliver(amount: leftSign, complete: true)
                fixture.pump()
                XCTAssertTrue(controller.isExpanded)
                XCTAssertFalse(controller.isShowingNotes)

                window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .changed, x: rightSign * 40,
                                                       inverted: inverted, window: window))
                XCTAssertEqual(driver.started, 1)
                XCTAssertFalse(controller.isShowingNotes, "The opening gesture must not also navigate")

                window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: rightSign * 20,
                                                       inverted: inverted, window: window))
                XCTAssertEqual(driver.started, 2)
                XCTAssertEqual(driver.directions.last, .right)
                driver.deliver(amount: rightSign, phase: .ended, complete: true)
                fixture.pump()
                XCTAssertTrue(controller.isShowingNotes)
                XCTAssertTrue(controller.isExpanded)
                window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .changed, x: rightSign * 40,
                                                       inverted: inverted, window: window))
                XCTAssertEqual(driver.started, 2)
                XCTAssertTrue(controller.isExpanded, "The note-to-collection swipe must not also close")

                window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: rightSign * 20,
                                                       inverted: inverted, window: window))
                XCTAssertEqual(driver.started, 3)
                driver.deliver(amount: rightSign, phase: .ended, complete: true)
                fixture.pump()
                XCTAssertFalse(controller.isExpanded)
                XCTAssertFalse(controller.isShowingNotes)
                window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, momentum: .changed, x: leftSign * 80,
                                                       location: location, inverted: inverted, window: window))
                XCTAssertEqual(driver.started, 3)
                XCTAssertFalse(controller.isExpanded)
                XCTAssertFalse(window.isVisible)
                XCTAssertFalse(NSApp.isActive)
            }
        }
    }

    func testCancelledFluidOpeningPreservesTabAndFreshLeftSwipeCanOpenIt() throws {
        for edge in ScreenEdge.allCases {
            let driver = InteractionSwipeDriver()
            let fixture = try InteractionFixture(edge: edge, swipeDriver: driver, reduceMotion: false)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            let tab = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? CollapsedTabControl }.first)
            let location = tab.convert(NSPoint(x: tab.bounds.midX, y: tab.bounds.midY), to: nil)
            let frame = window.frame
            window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: -20,
                                                   location: location, window: window))
            driver.deliver(amount: -0.7, phase: .changed)
            let releasedFrame = window.frame
            driver.deliver(amount: -0.7, phase: .cancelled)
            XCTAssertEqual(window.frame, releasedFrame, "Cancellation must not jump to the collapsed frame")
            XCTAssertTrue(controller.isPullingPanel)
            runMainRunLoop(until: { !controller.isPullingPanel })
            fixture.pump()
            XCTAssertFalse(controller.isExpanded)
            XCTAssertEqual(window.frame, frame)
            XCTAssertEqual(fixture.feedbackCount, 0)
            window.scrollWheel(with: NavigationGestureEvent(.scrollWheel, phase: .began, x: -20,
                                                   location: location, window: window))
            XCTAssertEqual(driver.started, 2)
            driver.deliver(amount: -1, phase: .ended, complete: true)
            fixture.pump()
            XCTAssertTrue(controller.isExpanded)
            XCTAssertFalse(window.isVisible)
        }
    }

    func testPinchThroughWindowChangesTextOnlyAndCancellationRestoresScaleAndUndo() throws {
        let fixture = try InteractionFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        controller.expand()
        fixture.pump()
        let editor = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? MarkdownTextView }.first)
        let source = editor.string
        let selection = NSRange(location: 2, length: 3)
        editor.setSelectedRange(selection)
        let frame = window.frame
        window.sendEvent(PinchEvent(phase: .began, amount: 0.5))
        fixture.pump()
        XCTAssertEqual(controller.textPreferences.pointSize, 24)
        XCTAssertEqual(editor.bodyFontSize, 24)
        XCTAssertEqual(editor.selectedRange(), selection)
        XCTAssertEqual(editor.string, source)
        XCTAssertEqual(window.frame, frame)
        window.sendEvent(PinchEvent(phase: .cancelled, amount: 0))
        fixture.pump()
        XCTAssertEqual(editor.bodyFontSize, 16)
        XCTAssertEqual(editor.selectedRange(), selection)
        XCTAssertEqual(fixture.store.selectedNote.body, source)
        controller.toggleNotes()
        fixture.pump()
        XCTAssertTrue(controller.beginPanelPull())
        controller.updatePanelPull(10)
        controller.endPanelPull(true)
        XCTAssertTrue(controller.isShowingNotes)
        XCTAssertFalse(window.isVisible)
    }

    func testResizeSnapsToStandardSizeAndEmitsOnlyWhenEnteringDetentOrLimit() throws {
        let fixture = try InteractionFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        controller.expand()
        fixture.pump()
        let overlay = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? PanelResizeView }.first)
        XCTAssertTrue(overlay.onBegin?() == true)
        overlay.onResize?(NSPoint(x: -40, y: 0), .width)
        XCTAssertEqual(window.frame.width, 420)
        overlay.onResize?(NSPoint(x: -3, y: 0), .width)
        XCTAssertEqual(window.frame.width, 380)
        XCTAssertEqual(fixture.feedbackCount, 1)
        overlay.onResize?(NSPoint(x: -9, y: 0), .width)
        XCTAssertEqual(window.frame.width, 380)
        XCTAssertEqual(fixture.feedbackCount, 1)
        overlay.onResize?(NSPoint(x: 500, y: 0), .width)
        XCTAssertEqual(window.frame.width, 320)
        XCTAssertEqual(fixture.feedbackCount, 2)
        overlay.onResize?(NSPoint(x: 600, y: 0), .width)
        XCTAssertEqual(fixture.feedbackCount, 2)
        overlay.onResize?(NSPoint(x: 30, y: 0), .width)
        overlay.onResize?(NSPoint(x: 500, y: 0), .width)
        XCTAssertEqual(fixture.feedbackCount, 3)
        overlay.onEnd?()
        XCTAssertFalse(window.isVisible)
    }

    private func runMainRunLoop(until condition: () -> Bool, timeout: TimeInterval = 0.25,
                                file: StaticString = #filePath, line: UInt = #line) {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while !condition() && ProcessInfo.processInfo.systemUptime < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
        }
        XCTAssertTrue(condition(), "Timed out waiting for the mounted interaction", file: file, line: line)
    }

    private func descendants(_ view: NSView?) -> [NSView] {
        guard let view else { return [] }
        return view.subviews.flatMap { [$0] + descendants($0) }
    }
}

@MainActor
private final class InteractionFixture {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NotchNotes.Interactions.\(UUID())")
    let suite = "NotchNotes.Interactions.\(UUID())"
    let defaults: UserDefaults
    let store: NotesStore
    let controller: PanelController
    private let feedback: FeedbackCounter
    private let swipeDriver: InteractionSwipeDriver?
    var feedbackCount: Int { feedback.count }

    init(edge: ScreenEdge = .right, swipeDriver: InteractionSwipeDriver? = nil, reduceMotion: Bool = true) throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.screens.first else { throw XCTSkip("A display is required for native panel interactions") }
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(edge.rawValue, forKey: "panel.screenEdge")
        store = NotesStore(fileURL: directory.appendingPathComponent("notes.json"))
        store.updateSelectedBody("# План\n\nТекст заметки\n\n- [ ] Проверить жесты")
        let preferences = ToolbarPreferences(defaults: defaults)
        let feedback = FeedbackCounter()
        self.feedback = feedback
        self.swipeDriver = swipeDriver
        let haptics = PanelHaptics(preferences: preferences, performAlignment: { feedback.count += 1 })
        controller = PanelController(store: store, toolbarPreferences: preferences, defaults: defaults,
                                     haptics: haptics, gestureHandler: swipeDriver?.handler, shouldReduceMotion: { reduceMotion })
        controller.preparePanel(on: screen)
        if let window = controller.window { swipeDriver?.attach(to: window) }
        pump()
    }

    func pump() {
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.04))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
    }

    func cleanUp() {
        controller.shutdown()
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }
}

private final class FeedbackCounter { var count = 0 }

@MainActor
private final class InteractionSwipeDriver {
    lazy var handler = PanelGestureHandler(isSwipeNavigationEnabled: { true }, trackSwipe: {
        [unowned self] _, _, _, _, callback in
        callbackID = UUID()
        trackingCallback = callback
        deliver(amount: 0, phase: .began)
    })
    private var trackingCallback: PanelGestureHandler.SwipeTrackingHandler?
    private var callbackID = UUID()
    private(set) var directions: [PanelGestureHandler.SwipeDirection] = []
    var started: Int { directions.count }

    func attach(to _: NSWindow) {
        let onSwipeBegan = handler.onSwipeBegan
        handler.onSwipeBegan = { [unowned self] in
            let activeDirection = handler.activeSwipeDirection
            guard onSwipeBegan(), let activeDirection else { return false }
            directions.append(activeDirection)
            return true
        }
    }

    func deliver(amount: CGFloat, phase: NSEvent.Phase = [], complete: Bool = false) {
        guard let callback = trackingCallback else { return }
        let id = callbackID
        var stop = ObjCBool(false)
        callback(amount, phase, complete, &stop)
        if (complete || stop.boolValue), callbackID == id { trackingCallback = nil }
    }
}

private final class NavigationGestureEvent: NSEvent {
    private let eventType: NSEvent.EventType
    private let eventPhase: NSEvent.Phase
    private let momentum: NSEvent.Phase
    private let x: CGFloat
    private let y: CGFloat
    private let point: NSPoint
    private let inverted: Bool
    private let modifiers: NSEvent.ModifierFlags
    private weak var targetWindow: NSWindow?

    init(_ type: NSEvent.EventType, phase: NSEvent.Phase = [], momentum: NSEvent.Phase = [],
         x: CGFloat, y: CGFloat = 0, location: NSPoint = NSPoint(x: 100, y: 100),
         inverted: Bool = true, modifiers: NSEvent.ModifierFlags = [], window: NSWindow) {
        eventType = type
        eventPhase = phase
        self.momentum = momentum
        self.x = x
        self.y = y
        point = location
        self.inverted = inverted
        self.modifiers = modifiers
        targetWindow = window
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var type: NSEvent.EventType { eventType }
    override var phase: NSEvent.Phase { eventPhase }
    override var momentumPhase: NSEvent.Phase { momentum }
    override var modifierFlags: NSEvent.ModifierFlags { modifiers }
    override var deltaX: CGFloat { x }
    override var deltaY: CGFloat { y }
    override var scrollingDeltaX: CGFloat { x }
    override var scrollingDeltaY: CGFloat { y }
    override var hasPreciseScrollingDeltas: Bool { true }
    override var isDirectionInvertedFromDevice: Bool { inverted }
    override var locationInWindow: NSPoint { point }
    override var window: NSWindow? { targetWindow }
    override var windowNumber: Int { targetWindow?.windowNumber ?? 0 }
}

private final class BackSwipeEvent: NSEvent {
    override var type: NSEvent.EventType { .swipe }
    override var phase: NSEvent.Phase { [] }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
    override var deltaX: CGFloat { -1 }
    override var deltaY: CGFloat { 0 }
    override var locationInWindow: NSPoint { NSPoint(x: 100, y: 100) }
}

private final class PinchEvent: NSEvent {
    let eventPhase: NSEvent.Phase
    let amount: CGFloat
    let point: NSPoint
    init(phase: NSEvent.Phase, amount: CGFloat, location: NSPoint = NSPoint(x: 100, y: 100)) {
        eventPhase = phase
        self.amount = amount
        point = location
        super.init()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var type: NSEvent.EventType { .magnify }
    override var phase: NSEvent.Phase { eventPhase }
    override var magnification: CGFloat { amount }
    override var locationInWindow: NSPoint { point }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
}
