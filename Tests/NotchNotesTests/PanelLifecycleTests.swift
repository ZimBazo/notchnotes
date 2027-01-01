import AppKit
import NotesCore
import NotesEditor
import XCTest
@testable import NotchNotes

@MainActor
final class PanelLifecycleTests: XCTestCase {
    func testPanelTransitionsFinishPromptlyWithoutAnInitialStallOnBothEdges() throws {
        let fixture = try makeFixture(shouldReduceMotion: { false })
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)

        for edge in ScreenEdge.allCases {
            controller.setEdge(edge)
            pump(window, for: 0.03)
            let collapsed = window.frame
            for expanding in [true, false] {
                let initial = window.frame
                let started = ProcessInfo.processInfo.systemUptime
                var firstMovement: TimeInterval?
                if expanding { controller.expand() } else { controller.collapse() }
                let deadline = started + 0.8
                while controller.isTransitioning && ProcessInfo.processInfo.systemUptime < deadline {
                    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.002))
                    let frame = window.frame
                    if firstMovement == nil, abs(frame.width - initial.width) > 0.5 {
                        firstMovement = ProcessInfo.processInfo.systemUptime - started
                    }
                    if edge == .right {
                        XCTAssertEqual(frame.maxX, fixture.screen.frame.maxX, accuracy: 0.5)
                    } else {
                        XCTAssertEqual(frame.minX, fixture.screen.frame.minX, accuracy: 0.5)
                    }
                }
                let elapsed = ProcessInfo.processInfo.systemUptime - started
                print(String(format: "Panel timing %@ %@: complete %.1f ms, first movement %.1f ms",
                             edge.rawValue, expanding ? "open" : "close", elapsed * 1_000,
                             (firstMovement ?? elapsed) * 1_000))
                XCTAssertFalse(controller.isTransitioning)
                XCTAssertNotNil(firstMovement, "The window must visibly move before completing")
                if let firstMovement {
                    XCTAssertLessThanOrEqual(firstMovement, 0.050, "The first frame must not wait for a delayed start")
                }
                XCTAssertLessThanOrEqual(elapsed, expanding ? 0.230 : 0.180,
                                         "The \(expanding ? "opening" : "closing") transition must complete promptly on \(edge)")
                if expanding {
                    assertSize(window.frame.size, equals: controller.contentSize)
                } else {
                    XCTAssertTrue(approximatelyEqual(window.frame, collapsed))
                }
                XCTAssertFalse(window.isVisible)
            }
        }
    }

    func testAttachedSheetBlocksPanelCommandsAndDirectStateChanges() throws {
        let fixture = try makeFixture(shouldReduceMotion: { true })
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        controller.expand()
        controller.toggleNotes()
        let originalFrame = window.frame
        let selectedID = fixture.store.selectedNoteID
        let noteCount = fixture.store.notes.count
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
                             styleMask: [.titled], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        // beginSheet orders both windows in, even when the parent was hidden.
        // Zero alpha and a prohibited activation policy keep the real sheet off the desktop.
        // Ordering either window out would also detach the sheet we need to exercise.
        window.alphaValue = 0
        sheet.alphaValue = 0
        window.ignoresMouseEvents = true
        sheet.ignoresMouseEvents = true
        window.beginSheet(sheet)
        defer {
            window.endSheet(sheet)
            sheet.orderOut(nil)
            window.orderOut(nil)
            sheet.close()
        }
        XCTAssertTrue(window.attachedSheet === sheet)
        XCTAssertEqual(window.alphaValue, 0)
        XCTAssertEqual(sheet.alphaValue, 0)
        XCTAssertFalse(NSApp.isActive)

        let commands = PanelCommands(controller: controller, textPreferences: controller.textPreferences)
        let menu = NSMenu()
        let order: [PanelCommands.Command] = [.togglePanel, .toggleNotes, .togglePin, .togglePreview,
            .toggleSource, .leftEdge, .rightEdge, .largerText, .smallerText, .resetText]
        for command in order { menu.addItem(commands.item(command)) }
        menu.update()
        XCTAssertTrue(menu.items.allSatisfy { !$0.isEnabled })
        // Send actions directly too: stale key equivalents must revalidate before changing state.
        for item in menu.items {
            NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item)
        }
        let sizeMenu = PanelSizeMenu(controller: controller)
        sizeMenu.update()
        XCTAssertTrue(sizeMenu.items.allSatisfy { !$0.isEnabled })
        controller.toggle()
        controller.createNote()
        controller.toggleNotes()
        controller.closeNotes()
        controller.showNote(selectedID)
        controller.toggleMarkdownPreview()
        controller.toggleMarkdownSource()
        controller.setEdge(.left)
        controller.adjustSize(by: 32)
        controller.resetSize()
        controller.navigateBack()
        XCTAssertFalse(controller.beginPanelPull())
        XCTAssertTrue(controller.isExpanded)
        XCTAssertTrue(controller.isShowingNotes)
        XCTAssertFalse(controller.isPinned)
        XCTAssertFalse(controller.isPreviewingMarkdown)
        XCTAssertFalse(controller.isShowingMarkdownSource)
        XCTAssertEqual(controller.edge, .right)
        XCTAssertEqual(controller.textPreferences.pointSize, 16)
        XCTAssertEqual(window.frame, originalFrame)
        XCTAssertEqual(fixture.store.selectedNoteID, selectedID)
        XCTAssertEqual(fixture.store.notes.count, noteCount)
        XCTAssertTrue(window.attachedSheet === sheet)
        XCTAssertEqual(window.alphaValue, 0)
        XCTAssertEqual(sheet.alphaValue, 0)
        XCTAssertFalse(NSApp.isActive)
    }

    func testNativeCommandsZoomMountedEditorAndReflectPanelState() throws {
        let fixture = try makeFixture(body: "# План\n\nТекст заметки\n\n- [ ] Проверить")
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        controller.expand()
        waitUntil(in: window) { !controller.isTransitioning }
        let editor = try XCTUnwrap(descendants(of: try XCTUnwrap(window.contentView))
            .compactMap { $0 as? MarkdownTextView }.first)
        let source = editor.string
        let selection = (source as NSString).range(of: "Текст")
        editor.setSelectedRange(selection)
        let commands = PanelCommands(controller: controller, textPreferences: controller.textPreferences)
        let menu = NSMenu()
        let order: [PanelCommands.Command] = [.largerText, .smallerText, .resetText, .toggleNotes,
                                              .togglePin, .togglePreview, .toggleSource, .leftEdge, .rightEdge]
        for command in order { menu.addItem(commands.item(command)) }
        func invoke(_ command: PanelCommands.Command) {
            menu.update()
            menu.performActionForItem(at: order.firstIndex(of: command)!)
            pump(window, for: 0.03)
        }
        for _ in 0..<8 { invoke(.largerText) }
        XCTAssertEqual(editor.bodyFontSize, 32)
        XCTAssertEqual(editor.string, source)
        XCTAssertEqual(editor.selectedRange(), selection)
        XCTAssertEqual(DocumentTextPreferences(defaults: fixture.defaults).pointSize, 32)
        menu.update()
        XCTAssertFalse(menu.items[0].isEnabled)
        try captureIfRequested(window, name: "notes-panel-large-text.png")
        invoke(.smallerText)
        XCTAssertEqual(editor.bodyFontSize, 30)
        invoke(.resetText)
        XCTAssertEqual(editor.bodyFontSize, 16)
        invoke(.toggleNotes)
        XCTAssertTrue(controller.isShowingNotes)
        menu.update()
        XCTAssertEqual(menu.items[3].title, "Вернуться к заметке")
        invoke(.toggleNotes)
        XCTAssertFalse(controller.isShowingNotes)
        invoke(.togglePin)
        menu.update()
        XCTAssertEqual(menu.items[4].state, .on)
        invoke(.togglePreview)
        XCTAssertTrue(controller.isPreviewingMarkdown)
        invoke(.toggleSource)
        XCTAssertTrue(controller.isShowingMarkdownSource)
        XCTAssertFalse(controller.isPreviewingMarkdown)
        invoke(.leftEdge)
        menu.update()
        XCTAssertEqual(menu.items[7].state, .on)
        XCTAssertEqual(menu.items[8].state, .off)
        invoke(.rightEdge)
        menu.update()
        XCTAssertEqual(menu.items[7].state, .off)
        XCTAssertEqual(menu.items[8].state, .on)
        XCTAssertEqual(fixture.store.selectedNote.body, source)
        XCTAssertFalse(window.isVisible)
    }

    func testNativeSizeMenuChangesPersistsAndResetsSizeWithoutOpeningCollapsedPanel() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        let menu = PanelSizeMenu(controller: controller)
        menu.update()
        XCTAssertTrue(menu.items.allSatisfy(\.isEnabled))
        XCTAssertEqual(menu.items.map(\.keyEquivalent), ["=", "-", "0"])
        XCTAssertTrue(menu.items.allSatisfy { $0.keyEquivalentModifierMask == [.command, .option] })
        let collapsedFrame = window.frame
        let originalSize = controller.contentSize
        menu.performActionForItem(at: 0)
        XCTAssertGreaterThan(controller.contentSize.width, originalSize.width)
        XCTAssertGreaterThan(controller.contentSize.height, originalSize.height)
        XCTAssertEqual(fixture.defaults.double(forKey: "panel.expandedWidth"), Double(controller.contentSize.width), accuracy: 0.5)
        XCTAssertEqual(window.frame, collapsedFrame)
        XCTAssertFalse(controller.isExpanded)
        menu.performActionForItem(at: 1)
        assertSize(controller.contentSize, equals: originalSize)
        menu.performActionForItem(at: 0)
        menu.performActionForItem(at: 2)
        assertSize(controller.contentSize, equals: originalSize)
        XCTAssertNil(fixture.defaults.object(forKey: "panel.expandedWidth"))
        XCTAssertNil(fixture.defaults.object(forKey: "panel.expandedHeight"))
        XCTAssertFalse(window.isVisible)
    }

    func testReduceMotionSetsFinalFramesImmediatelyAndKeepsResizeAvailable() throws {
        let fixture = try makeFixture(shouldReduceMotion: { true })
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        let overlay = try resizeView(in: window)
        controller.expand()
        XCTAssertTrue(overlay.isEnabled)
        XCTAssertEqual(controller.contentOpacity, 1)
        XCTAssertFalse(controller.isTransitioning)
        XCTAssertFalse(controller.showsCollapsedTab)
        assertSize(window.frame.size, equals: controller.contentSize)
        controller.adjustSize(by: 32)
        XCTAssertTrue(overlay.isEnabled)
        assertSize(window.frame.size, equals: controller.contentSize)
        controller.collapse()
        let target = PanelGeometry.collapsedFrame(screenFrame: fixture.screen.frame,
                                                  visibleFrame: fixture.screen.visibleFrame, edge: controller.edge)
        XCTAssertTrue(approximatelyEqual(window.frame, target), "Expected \(target), got \(window.frame)")
        XCTAssertFalse(overlay.isEnabled)
        XCTAssertEqual(controller.contentOpacity, 0)
        XCTAssertFalse(controller.isTransitioning)
        XCTAssertTrue(controller.showsCollapsedTab)
        XCTAssertFalse(window.canBecomeKey)
        XCTAssertFalse(window.isVisible)
    }

    func testCollapsedRootRendersCurvedTabAndGripOnBothEdgesAfterImmediateTransitions() throws {
        let fixture = try makeFixture(shouldReduceMotion: { true })
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        let content = try XCTUnwrap(window.contentView)
        waitUntil(in: window) {
            descendants(of: content).contains { $0 is MarkdownTextView }
        }
        let editor = try XCTUnwrap(descendants(of: content).compactMap { $0 as? MarkdownTextView }.first)

        for edge in ScreenEdge.allCases {
            controller.setEdge(edge)
            pump(window, for: 0.03)
            let collapsed = PanelGeometry.collapsedFrame(screenFrame: fixture.screen.frame,
                                                          visibleFrame: fixture.screen.visibleFrame, edge: edge)
            XCTAssertTrue(approximatelyEqual(window.frame, collapsed))
            XCTAssertTrue(controller.showsCollapsedTab)
            let initial = try bitmap(of: content)
            try assertEdgeSilhouette(initial, in: content.bounds, edge: edge)
            try assertVisibleGrip(initial, in: content.bounds)
            try writeIfRequested(initial, name: "notes-tab-\(edge.rawValue)-initial.png")

            let tab = try XCTUnwrap(descendants(of: content).compactMap { $0 as? CollapsedTabControl }.first)
            tab.usesReducedMotion = true
            let hoverPoint = tab.convert(NSPoint(x: tab.bounds.midX, y: tab.bounds.midY), to: nil)
            let hover = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseEntered, location: hoverPoint,
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, trackingNumber: 0, userData: nil))
            tab.mouseEntered(with: hover)
            let hovered = try bitmap(of: content)
            try assertEdgeSilhouette(hovered, in: content.bounds, edge: edge)
            let center = NSPoint(x: content.bounds.midX, y: content.bounds.midY)
            XCTAssertGreaterThan(try color(hovered, at: center, in: content.bounds).redComponent,
                                 try color(initial, at: center, in: content.bounds).redComponent + 0.2)
            try writeIfRequested(hovered, name: "notes-tab-\(edge.rawValue)-hover.png")
            tab.performClick(nil)
            XCTAssertTrue(controller.isExpanded)
            XCTAssertFalse(controller.isTransitioning)
            waitUntil(in: window) { editor.isEditable }
            XCTAssertTrue(descendants(of: content).contains { $0 === editor })
            controller.collapse()
            XCTAssertFalse(controller.isTransitioning)
            waitUntil(in: window) { controller.showsCollapsedTab && !editor.isEditable }
            XCTAssertTrue(approximatelyEqual(window.frame, collapsed))
            XCTAssertTrue(descendants(of: content).contains { $0 === editor })
            let restored = try bitmap(of: content)
            try assertEdgeSilhouette(restored, in: content.bounds, edge: edge)
            try assertVisibleGrip(restored, in: content.bounds)
            try writeIfRequested(restored, name: "notes-tab-\(edge.rawValue)-restored.png")
            XCTAssertFalse(window.isVisible)
        }
    }

    func testOpeningAnimationSoftlyOvershootsAndSettlesOnBothEdges() throws {
        let fixture = try makeFixture(shouldReduceMotion: { false })
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        let content = try XCTUnwrap(window.contentView)

        for edge in ScreenEdge.allCases {
            controller.setEdge(edge)
            waitUntil(in: window) { !controller.isTransitioning }
            let collapsed = window.frame
            var frames = [collapsed]
            var intermediateCount = 0
            var middleImage: NSBitmapImageRep?
            var closestToMiddle = CGFloat.greatestFiniteMagnitude
            controller.expand()
            XCTAssertTrue(controller.isTransitioning)
            let expandedSize = controller.contentSize
            let deadline = Date(timeIntervalSinceNow: 2)
            while controller.isTransitioning && Date() < deadline {
                pump(window, for: 0.005)
                let frame = window.frame
                frames.append(frame)
                guard frame.width > collapsed.width + 0.5,
                      frame.width < expandedSize.width - 0.5 else { continue }
                intermediateCount += 1
                let image = try bitmap(of: content)
                try assertEdgeSilhouette(image, in: content.bounds, edge: edge)
                let progress = (frame.width - collapsed.width) / (expandedSize.width - collapsed.width)
                if abs(progress - 0.5) < closestToMiddle {
                    closestToMiddle = abs(progress - 0.5)
                    middleImage = image
                }
            }
            XCTAssertFalse(controller.isTransitioning)
            XCTAssertGreaterThan(intermediateCount, 0, "The real animation must render an intermediate frame")
            assertSize(window.frame.size, equals: expandedSize)
            let available = PanelGeometry.expandedFrame(screenFrame: fixture.screen.frame,
                                                         visibleFrame: fixture.screen.visibleFrame, edge: edge,
                                                         size: NSSize(width: 1_000_000, height: 1_000_000))
            let peakWidth = try XCTUnwrap(frames.map(\.width).max())
            if available.width > expandedSize.width + 2 {
                XCTAssertGreaterThan(peakWidth, expandedSize.width + 0.5,
                                     "The mounted surface should show the spring's small overshoot")
            }
            for frame in frames {
                XCTAssertGreaterThanOrEqual(frame.width, collapsed.width - 0.5)
                XCTAssertGreaterThanOrEqual(frame.height, collapsed.height - 0.5)
                XCTAssertLessThanOrEqual(frame.width, expandedSize.width + (expandedSize.width - collapsed.width) * 0.02 + 1)
                XCTAssertLessThanOrEqual(frame.height, expandedSize.height + (expandedSize.height - collapsed.height) * 0.02 + 1)
                XCTAssertTrue(available.insetBy(dx: -1, dy: -1).contains(frame),
                              "The spring must fit the available display area")
                if edge == .right {
                    XCTAssertEqual(frame.maxX, fixture.screen.frame.maxX, accuracy: 0.5)
                } else {
                    XCTAssertEqual(frame.minX, fixture.screen.frame.minX, accuracy: 0.5)
                }
            }
            if let middleImage {
                try writeIfRequested(middleImage, name: "notes-panel-\(edge.rawValue)-opening.png")
            }
            XCTAssertFalse(window.isVisible)
            controller.collapse()
            waitUntil(in: window) { controller.showsCollapsedTab }
        }
    }

    func testPullCanTakeOverTheOpeningSpringPeakWithoutJumpingOnBothEdges() throws {
        for edge in ScreenEdge.allCases {
            let fixture = try makeFixture(shouldReduceMotion: { false })
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            controller.setEdge(edge)
            let available = PanelGeometry.expandedFrame(screenFrame: fixture.screen.frame,
                                                         visibleFrame: fixture.screen.visibleFrame, edge: edge,
                                                         size: NSSize(width: 1_000_000, height: 1_000_000))
            guard available.width > controller.contentSize.width + 2 else {
                throw XCTSkip("A display with room for the opening spring peak is required")
            }
            controller.expand()
            let targetWidth = controller.contentSize.width
            let deadline = Date(timeIntervalSinceNow: 0.5)
            while controller.isTransitioning, window.frame.width <= targetWidth + 0.5, Date() < deadline {
                pump(window, for: 0.002)
            }
            let peak = window.frame
            XCTAssertGreaterThan(peak.width, targetWidth + 0.5)
            XCTAssertTrue(controller.isTransitioning)
            XCTAssertTrue(controller.beginPanelPull())
            XCTAssertEqual(window.frame, peak, "Taking over an overshooting frame must not snap back to the target")
            controller.updatePanelPull(0)
            XCTAssertEqual(window.frame, peak)
            controller.updatePanelPull(edge == .right ? 10_000 : -10_000)
            controller.endPanelPull(false)
            waitUntil(in: window) { controller.showsCollapsedTab }
            XCTAssertFalse(controller.isExpanded)
            XCTAssertFalse(controller.isTransitioning)
        }
    }

    func testOpeningSpringClampsMaximumSizedPanelsToAvailableDisplayBounds() throws {
        for edge in ScreenEdge.allCases {
            let fixture = try makeFixture(shouldReduceMotion: { false })
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            controller.setEdge(edge)
            controller.adjustSize(by: 1_000_000)
            let available = PanelGeometry.expandedFrame(screenFrame: fixture.screen.frame,
                                                         visibleFrame: fixture.screen.visibleFrame, edge: edge,
                                                         size: NSSize(width: 1_000_000, height: 1_000_000))
            controller.expand()
            let targetSize = controller.contentSize
            let deadline = Date(timeIntervalSinceNow: 0.5)
            while controller.isTransitioning, Date() < deadline {
                pump(window, for: 0.002)
                let frame = window.frame
                XCTAssertTrue(available.insetBy(dx: -1, dy: -1).contains(frame),
                              "A full-size spring must not push past the menu bar, Dock or opposite edge")
                XCTAssertEqual(edge == .right ? frame.maxX : frame.minX,
                               edge == .right ? fixture.screen.frame.maxX : fixture.screen.frame.minX, accuracy: 0.5)
            }
            XCTAssertFalse(controller.isTransitioning)
            assertSize(window.frame.size, equals: targetSize)
            assertSize(window.frame.size, equals: available.size)
            XCTAssertTrue(controller.isExpanded)
            XCTAssertFalse(window.isVisible)
        }
    }

    func testOpeningKeepsTextImmediatelyReadableAndEditableUntilTheCollapsedFrame() throws {
        let fixture = try makeFixture(shouldReduceMotion: { false })
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        let overlay = try resizeView(in: window)
        pump(window, for: 0.04)
        XCTAssertTrue(controller.showsCollapsedTab)
        controller.expand()
        XCTAssertTrue(controller.isTransitioning)
        XCTAssertFalse(controller.showsCollapsedTab)
        XCTAssertEqual(controller.contentOpacity, 0)
        pump(window, for: 0.02)
        let editor = try XCTUnwrap(descendants(of: try XCTUnwrap(window.contentView))
            .compactMap { $0 as? MarkdownTextView }.first)
        XCTAssertTrue(editor.isEditable)
        XCTAssertTrue(window.makeFirstResponder(editor))
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        editor.insertText("!", replacementRange: editor.selectedRange())
        XCTAssertTrue(fixture.store.selectedNote.body.hasSuffix("!"))
        XCTAssertGreaterThan(window.frame.width, 16, "The early frame must have started revealing the surface")
        XCTAssertLessThan(window.frame.width, controller.contentSize.width)
        let visibleEditor = try XCTUnwrap(descendants(of: try XCTUnwrap(window.contentView))
            .compactMap { $0 as? MarkdownTextView }.first)
        XCTAssertGreaterThanOrEqual(visibleEditor.convert(.zero, to: window.contentView).x, 0,
                                    "Opening must reveal the start of the text instead of a clipped middle fragment")
        XCTAssertEqual(controller.contentOpacity, 1, "Visible text must not wait behind a delayed opacity ramp")
        waitUntil(in: window) { overlay.isEnabled }
        XCTAssertEqual(controller.contentOpacity, 1)
        XCTAssertFalse(controller.isTransitioning)

        controller.collapse()
        XCTAssertTrue(controller.isTransitioning)
        XCTAssertFalse(controller.showsCollapsedTab)
        pump(window, for: 0.03)
        XCTAssertGreaterThan(window.frame.width, 16)
        XCTAssertLessThan(window.frame.width, controller.contentSize.width)
        XCTAssertEqual(controller.contentOpacity, 1, "Text stays readable while the surface retracts")
        XCTAssertFalse(controller.showsCollapsedTab)
        waitUntil(in: window) { controller.showsCollapsedTab }
        let collapsed = PanelGeometry.collapsedFrame(screenFrame: fixture.screen.frame,
                                                      visibleFrame: fixture.screen.visibleFrame, edge: controller.edge)
        XCTAssertTrue(approximatelyEqual(window.frame, collapsed))
        XCTAssertEqual(controller.contentOpacity, 0)
        XCTAssertFalse(controller.isTransitioning)
    }

    func testSizeAndEdgeChangesPreserveToolbarFocusAfterAnimationCompletes() throws {
        let fixture = try makeFixture(shouldReduceMotion: { false })
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        let overlay = try resizeView(in: window)
        controller.expand()
        waitUntil(in: window) { overlay.isEnabled }
        pump(window, for: 0.03)
        let picker = try XCTUnwrap(descendants(of: try XCTUnwrap(window.contentView))
            .compactMap { $0 as? NotePickerControl }.first)
        XCTAssertTrue(window.makeFirstResponder(picker))
        let focusRequest = controller.focusRequest
        controller.adjustSize(by: 32)
        waitUntil(in: window) { overlay.isEnabled }
        pump(window, for: 0.03)
        XCTAssertTrue(window.firstResponder === picker)
        XCTAssertEqual(controller.focusRequest, focusRequest)
        controller.resetSize()
        waitUntil(in: window) { overlay.isEnabled }
        pump(window, for: 0.03)
        XCTAssertTrue(window.firstResponder === picker)
        XCTAssertEqual(controller.focusRequest, focusRequest)
        controller.setEdge(.left)
        pump(window, for: 0.03)
        XCTAssertTrue(window.firstResponder === picker)
        XCTAssertEqual(controller.focusRequest, focusRequest)
    }

    func testQuickReversalReturnsToTabWithoutWaitingForFullCloseDuration() throws {
        let fixture = try makeFixture(shouldReduceMotion: { false })
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        controller.expand()
        pump(window, for: 0.04)
        controller.collapse()
        pump(window, for: 0.14)
        XCTAssertFalse(controller.isTransitioning)
        XCTAssertTrue(controller.showsCollapsedTab)
        XCTAssertEqual(controller.contentOpacity, 0)
        let collapsed = PanelGeometry.collapsedFrame(screenFrame: fixture.screen.frame,
                                                      visibleFrame: fixture.screen.visibleFrame, edge: controller.edge)
        XCTAssertTrue(approximatelyEqual(window.frame, collapsed))
        XCTAssertFalse(window.canBecomeKey)
    }

    func testBorderDragPersistsSizeAndDoubleClickRestoresDefaultAcrossControllers() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let window = try XCTUnwrap(fixture.controller.window)
        fixture.controller.expand()
        let overlay = try resizeView(in: window)
        waitUntil(in: window) { overlay.isEnabled }
        let defaultSize = window.frame.size
        try captureIfRequested(window, name: "notes-panel-default.png")

        try drag(overlay, in: window, at: NSPoint(x: 2, y: window.frame.height / 2),
                 by: NSPoint(x: -84, y: 0))
        try drag(overlay, in: window, at: NSPoint(x: window.frame.width / 2, y: 12),
                 by: NSPoint(x: 0, y: 48))
        let savedSize = window.frame.size
        XCTAssertGreaterThan(savedSize.width, defaultSize.width)
        XCTAssertLessThan(savedSize.height, defaultSize.height)
        XCTAssertEqual(window.frame.maxX, fixture.screen.frame.maxX, accuracy: 0.5)
        XCTAssertEqual(fixture.defaults.double(forKey: "panel.expandedWidth"), Double(savedSize.width), accuracy: 0.5)
        XCTAssertEqual(fixture.defaults.double(forKey: "panel.expandedHeight"), Double(savedSize.height), accuracy: 0.5)
        try captureIfRequested(window, name: "notes-panel-resized.png")
        fixture.controller.shutdown()

        let restored = PanelController(store: fixture.store, toolbarPreferences: fixture.preferences,
                                       defaults: fixture.defaults)
        defer { restored.shutdown() }
        restored.preparePanel(on: fixture.screen)
        let restoredWindow = try XCTUnwrap(restored.window)
        let restoredOverlay = try resizeView(in: restoredWindow)
        restored.expand()
        waitUntil(in: restoredWindow) { restoredOverlay.isEnabled }
        assertSize(restoredWindow.frame.size, equals: savedSize)

        try drag(restoredOverlay, in: restoredWindow,
                 at: NSPoint(x: 2, y: restoredWindow.frame.height / 2), by: NSPoint(x: 100_000, y: 0))
        try drag(restoredOverlay, in: restoredWindow,
                 at: NSPoint(x: restoredWindow.frame.width / 2, y: 12), by: NSPoint(x: 0, y: 100_000))
        XCTAssertEqual(restoredWindow.frame.width, min(PanelGeometry.minimumSize.width, fixture.screen.visibleFrame.width), accuracy: 0.5)
        XCTAssertEqual(restoredWindow.frame.height, min(PanelGeometry.minimumSize.height, fixture.screen.visibleFrame.height), accuracy: 0.5)
        try captureIfRequested(restoredWindow, name: "notes-panel-minimum.png")

        restoredOverlay.mouseDown(with: try mouse(.leftMouseDown,
                                                  at: NSPoint(x: 2, y: restoredWindow.frame.height / 2),
                                                  in: restoredWindow, clickCount: 2))
        restoredOverlay.mouseUp(with: try mouse(.leftMouseUp, at: .zero, in: restoredWindow))
        waitUntil(in: restoredWindow) { restoredOverlay.isEnabled }
        assertSize(restoredWindow.frame.size, equals: defaultSize)
        XCTAssertNil(fixture.defaults.object(forKey: "panel.expandedWidth"))
        XCTAssertNil(fixture.defaults.object(forKey: "panel.expandedHeight"))
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(restoredWindow.isVisible)
    }

    func testInterruptedTransitionsFinishOnLatestStateAndEdgeWithoutShowingWindow() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        let overlay = try resizeView(in: window)
        XCTAssertFalse(window.canBecomeKey)
        XCTAssertFalse(overlay.isEnabled)

        controller.expand()
        pump(window, for: 0.04)
        controller.collapse()
        pump(window, for: 0.03)
        controller.expand()
        controller.setEdge(.left)
        waitUntil(in: window) { overlay.isEnabled }
        XCTAssertTrue(controller.isExpanded)
        XCTAssertTrue(window.canBecomeKey)
        XCTAssertEqual(controller.edge, .left)
        XCTAssertEqual(overlay.edge, .left)
        XCTAssertEqual(window.frame.minX, fixture.screen.frame.minX, accuracy: 0.5)
        assertSize(window.frame.size, equals: controller.contentSize)
        XCTAssertEqual(fixture.defaults.string(forKey: "panel.screenEdge"), "left")

        controller.collapse()
        pump(window, for: 0.03)
        controller.expand()
        controller.setEdge(.right)
        controller.collapse()
        let collapsed = PanelGeometry.collapsedFrame(screenFrame: fixture.screen.frame,
                                                      visibleFrame: fixture.screen.visibleFrame, edge: .right)
        waitUntil(in: window) { approximatelyEqual(window.frame, collapsed) }
        pump(window, for: 0.05)
        XCTAssertFalse(controller.isExpanded)
        XCTAssertFalse(window.canBecomeKey)
        XCTAssertFalse(overlay.isEnabled)
        XCTAssertEqual(overlay.edge, .right)
        XCTAssertNil(overlay.hitTest(NSPoint(x: 2, y: window.frame.height / 2)))
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(window.isKeyWindow)
    }

    func testResizeAndCollapseKeepEditorSelectionTextAndUndo() throws {
        let source = "# Запись\n\nТекст для проверки курсора и отмены"
        let fixture = try makeFixture(body: source)
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        let overlay = try resizeView(in: window)
        controller.expand()
        waitUntil(in: window) { overlay.isEnabled }
        let content = try XCTUnwrap(window.contentView)
        let editor = try XCTUnwrap(descendants(of: content).compactMap { $0 as? MarkdownTextView }.first)
        XCTAssertTrue(window.makeFirstResponder(editor))
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        editor.insertText("!", replacementRange: editor.selectedRange())
        editor.breakUndoCoalescing()
        pump(window, for: 0.05)
        let selection = NSRange(location: 12, length: 5)
        editor.setSelectedRange(selection)
        let undo = try XCTUnwrap(editor.undoManager)
        XCTAssertTrue(undo.canUndo)

        try drag(overlay, in: window, at: NSPoint(x: 2, y: window.frame.height / 2),
                 by: NSPoint(x: -72, y: 0))
        pump(window, for: 0.05)
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertEqual(editor.selectedRange(), selection)
        let resizedSize = window.frame.size
        controller.collapse()
        let collapsed = PanelGeometry.collapsedFrame(screenFrame: fixture.screen.frame,
                                                      visibleFrame: fixture.screen.visibleFrame, edge: controller.edge)
        waitUntil(in: window) { approximatelyEqual(window.frame, collapsed) }
        pump(window, for: 0.05)
        XCTAssertFalse(editor.isEditable)
        XCTAssertFalse(editor.isSelectable)
        XCTAssertTrue(descendants(of: content).contains { $0 === editor })
        XCTAssertEqual(fixture.store.selectedNote.body, source + "!")

        controller.expand()
        waitUntil(in: window) { overlay.isEnabled && editor.isEditable }
        let restored = try XCTUnwrap(descendants(of: content).compactMap { $0 as? MarkdownTextView }.first)
        XCTAssertTrue(restored === editor)
        XCTAssertEqual(restored.selectedRange(), selection)
        XCTAssertEqual(restored.string, source + "!")
        assertSize(window.frame.size, equals: resizedSize)
        XCTAssertTrue(undo.canUndo)
        undo.undo()
        pump(window, for: 0.05)
        XCTAssertEqual(restored.string, source)
        XCTAssertEqual(fixture.store.selectedNote.body, source)
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(window.isKeyWindow)
    }

    func testCollapsingReadingViewDisablesTasksAndPendingFocusUntilReopened() throws {
        let fixture = try makeFixture(body: "# План\n\n- [ ] Проверить панель")
        defer { fixture.cleanUp() }
        let controller = fixture.controller
        let window = try XCTUnwrap(controller.window)
        let overlay = try resizeView(in: window)
        controller.expand()
        waitUntil(in: window) { overlay.isEnabled }
        controller.toggleMarkdownPreview()
        pump(window, for: 0.04)
        let content = try XCTUnwrap(window.contentView)
        let preview = try XCTUnwrap(descendants(of: content).compactMap { $0 as? NSTextView }
            .first { !($0 is MarkdownTextView) })
        let task = try XCTUnwrap(descendants(of: preview).compactMap { $0 as? NSButton }.first)
        XCTAssertTrue(task.isEnabled)
        task.performClick(nil)
        pump(window, for: 0.03)
        XCTAssertTrue(fixture.store.selectedNote.body.contains("- [x]"))

        controller.toggleMarkdownPreview()
        controller.toggleMarkdownPreview()
        controller.collapse()
        pump(window, for: 0.05)
        XCTAssertFalse(preview.isSelectable)
        XCTAssertFalse(task.isEnabled)
        XCTAssertFalse(window.firstResponder === preview)
        task.performClick(nil)
        XCTAssertTrue(fixture.store.selectedNote.body.contains("- [x]"))
        controller.expand()
        waitUntil(in: window) { overlay.isEnabled && preview.isSelectable }
        XCTAssertTrue(task.isEnabled)
        task.performClick(nil)
        pump(window, for: 0.03)
        XCTAssertTrue(fixture.store.selectedNote.body.contains("- [ ]"))
        XCTAssertFalse(window.isVisible)
    }

    private func makeFixture(body: String = "# Заметка\n\nРазмер панели можно менять, сохраняя текст.",
                             shouldReduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }) throws -> LifecycleFixture {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.screens.first else { throw XCTSkip("A display is required for native panel geometry") }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NotchNotes.Lifecycle.\(UUID().uuidString)")
        let suite = "NotchNotes.Lifecycle.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = NotesStore(fileURL: directory.appendingPathComponent("notes.json"))
        store.updateSelectedBody(body)
        let preferences = ToolbarPreferences(defaults: defaults)
        let controller = PanelController(store: store, toolbarPreferences: preferences, defaults: defaults,
                                         shouldReduceMotion: shouldReduceMotion)
        controller.preparePanel(on: screen)
        XCTAssertFalse(try XCTUnwrap(controller.window).isVisible)
        return LifecycleFixture(directory: directory, suite: suite, defaults: defaults, screen: screen,
                                store: store, preferences: preferences, controller: controller)
    }

    private func resizeView(in window: NSWindow) throws -> PanelResizeView {
        let content = try XCTUnwrap(window.contentView)
        return try XCTUnwrap(descendants(of: content).compactMap { $0 as? PanelResizeView }.first)
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    private func drag(_ overlay: PanelResizeView, in window: NSWindow, at point: NSPoint, by delta: NSPoint) throws {
        XCTAssertTrue(overlay.isEnabled)
        XCTAssertTrue(overlay.hitTest(point) === overlay)
        let start = window.convertPoint(toScreen: point)
        overlay.mouseDown(with: try mouse(.leftMouseDown, at: point, in: window))
        let destination = NSPoint(x: start.x + delta.x, y: start.y + delta.y)
        let local = window.convertPoint(fromScreen: destination)
        overlay.mouseDragged(with: try mouse(.leftMouseDragged, at: local, in: window))
        overlay.mouseUp(with: try mouse(.leftMouseUp, at: window.convertPoint(fromScreen: destination), in: window))
        XCTAssertFalse(window.isVisible)
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow,
                       clickCount: Int = 1) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                        windowNumber: window.windowNumber, context: nil,
                                        eventNumber: 0, clickCount: clickCount, pressure: 1))
    }

    private func waitUntil(in window: NSWindow, file: StaticString = #filePath, line: UInt = #line,
                           _ condition: () -> Bool) {
        let deadline = Date(timeIntervalSinceNow: 2)
        while !condition() && Date() < deadline { pump(window, for: 0.01) }
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertTrue(condition(), "Panel did not finish its requested transition: \(window.frame)", file: file, line: line)
        XCTAssertFalse(window.isVisible, file: file, line: line)
    }

    private func pump(_ window: NSWindow, for duration: TimeInterval) {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: duration))
        window.contentView?.layoutSubtreeIfNeeded()
    }

    private func assertSize(_ actual: NSSize, equals expected: NSSize,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.width, expected.width, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 0.5, file: file, line: line)
    }

    private func approximatelyEqual(_ lhs: NSRect, _ rhs: NSRect) -> Bool {
        abs(lhs.minX - rhs.minX) <= 0.5 && abs(lhs.minY - rhs.minY) <= 0.5
            && abs(lhs.width - rhs.width) <= 0.5 && abs(lhs.height - rhs.height) <= 0.5
    }

    private func captureIfRequested(_ window: NSWindow, name: String) throws {
        guard ProcessInfo.processInfo.environment["NOTCHNOTES_SNAPSHOT_DIR"] != nil else { return }
        let content = try XCTUnwrap(window.contentView)
        pump(window, for: 0.05)
        XCTAssertFalse(window.isVisible)
        try writeIfRequested(bitmap(of: content), name: name)
        XCTAssertFalse(window.isVisible)
    }

    private func bitmap(of view: NSView) throws -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        return image
    }

    private func color(_ image: NSBitmapImageRep, at point: NSPoint, in bounds: NSRect) throws -> NSColor {
        let x = Int((point.x - bounds.minX) * CGFloat(image.pixelsWide) / bounds.width)
        let y = Int((point.y - bounds.minY) * CGFloat(image.pixelsHigh) / bounds.height)
        return try XCTUnwrap(image.colorAt(x: x, y: y)?.usingColorSpace(.genericRGB))
    }

    private func assertEdgeSilhouette(_ image: NSBitmapImageRep, in bounds: NSRect, edge: ScreenEdge,
                                      file: StaticString = #filePath, line: UInt = #line) throws {
        let radius = min(28, bounds.width * 0.8, bounds.height * 0.22)
        let shoulder = min(12, bounds.width * 0.18)
        let innerX = edge == .right ? bounds.minX + 1 : bounds.maxX - 1
        let center = NSPoint(x: bounds.midX, y: bounds.midY)
        XCTAssertGreaterThan(try color(image, at: center, in: bounds).alphaComponent, 0.9,
                             "The root surface must fill its actual frame", file: file, line: line)
        XCTAssertGreaterThan(try color(image, at: NSPoint(x: innerX, y: bounds.midY), in: bounds).alphaComponent, 0.9,
                             file: file, line: line)
        for y in [bounds.minY + 1, bounds.maxY - 1] {
            XCTAssertLessThan(try color(image, at: NSPoint(x: bounds.midX, y: y), in: bounds).alphaComponent, 0.1,
                              "The root must retain transparent shoulders instead of becoming a rectangle", file: file, line: line)
        }
        XCTAssertLessThan(try color(image, at: NSPoint(x: innerX, y: bounds.minY + shoulder + radius * 0.25),
                                    in: bounds).alphaComponent, 0.1,
                          "The inner corner must follow the curved edge silhouette", file: file, line: line)
    }

    private func assertVisibleGrip(_ image: NSBitmapImageRep, in bounds: NSRect,
                                   file: StaticString = #filePath, line: UInt = #line) throws {
        let brightness = try [-1.0, 0, 1.0].map { offset in
            try color(image, at: NSPoint(x: bounds.midX + offset, y: bounds.midY), in: bounds).redComponent
        }.max() ?? 0
        XCTAssertGreaterThan(brightness, 0.4, "The collapsed tab must retain its visible gray grip", file: file, line: line)
    }

    private func writeIfRequested(_ image: NSBitmapImageRep, name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["NOTCHNOTES_SNAPSHOT_DIR"] else { return }
        let data = try XCTUnwrap(image.representation(using: .png, properties: [:]))
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
    }
}

@MainActor
private struct LifecycleFixture {
    let directory: URL
    let suite: String
    let defaults: UserDefaults
    let screen: NSScreen
    let store: NotesStore
    let preferences: ToolbarPreferences
    let controller: PanelController

    func cleanUp() {
        controller.shutdown()
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }
}
