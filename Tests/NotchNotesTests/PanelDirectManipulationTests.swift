import AppKit
import NotesCore
import NotesEditor
import XCTest
@testable import NotchNotes

@MainActor
final class PanelDirectManipulationTests: XCTestCase {
    func testOpeningPullRevealsToolbarAndTextStartInsteadOfTheirClippedMiddle() throws {
        for edge in ScreenEdge.allCases {
            let fixture = try DirectManipulationFixture(edge: edge)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            let content = try XCTUnwrap(window.contentView)
            XCTAssertTrue(controller.beginPanelPull())
            let direction: CGFloat = edge == .right ? -1 : 1
            controller.updatePanelPull(direction * (controller.contentSize.width - 16) * 0.35)
            fixture.pump()
            let toolbar = try XCTUnwrap(descendants(content).compactMap { $0 as? NotePickerControl }.first)
            let editor = try XCTUnwrap(descendants(content).compactMap { $0 as? MarkdownTextView }.first)
            let toolbarFrame = toolbar.convert(toolbar.bounds, to: content)
            XCTAssertGreaterThanOrEqual(toolbarFrame.minX, 0)
            XCTAssertGreaterThanOrEqual(toolbarFrame.minY, 0)
            XCTAssertLessThanOrEqual(toolbarFrame.maxY, content.bounds.maxY)
            XCTAssertGreaterThanOrEqual(editor.convert(.zero, to: content).x, 0,
                                        "The first columns of text must enter with the surface")
            controller.endPanelPull(true)
            XCTAssertFalse(window.isVisible)
        }
    }

    func testHorizontalPullDoesNotJitterVerticallyBetweenAlignedEndpoints() throws {
        for edge in ScreenEdge.allCases {
            let fixture = try DirectManipulationFixture(edge: edge)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            let collapsed = window.frame
            controller.expand()
            let expanded = window.frame
            controller.collapse()
            let distance = expanded.width - collapsed.width
            let direction: CGFloat = edge == .right ? -1 : 1
            XCTAssertTrue(controller.beginPanelPull())
            var largestDrift: CGFloat = 0
            for translation in stride(from: CGFloat(7), to: distance, by: 7) {
                controller.updatePanelPull(direction * translation)
                let progress = translation / distance
                let expectedCenter = collapsed.midY + (expanded.midY - collapsed.midY) * progress
                largestDrift = max(largestDrift, abs(window.frame.midY - expectedCenter))
            }
            print("Horizontal pull vertical drift on \(edge): \(largestDrift) pt")
            XCTAssertLessThan(largestDrift, 0.01,
                              "Rounding height and origin separately must not make a horizontal pull bob vertically")
            controller.endPanelPull(true)
            XCTAssertFalse(window.isVisible)
        }
    }

    func testPullCanGrabOpeningClosingAndSettlingFramesWithoutJumping() throws {
        enum Transition: CaseIterable { case opening, closing, settling }
        for edge in ScreenEdge.allCases {
            for transition in Transition.allCases {
                let fixture = try DirectManipulationFixture(edge: edge, reduceMotion: false)
                defer { fixture.cleanUp() }
                let controller = fixture.controller
                let window = try XCTUnwrap(controller.window)
                let expandingSign: CGFloat = edge == .right ? -1 : 1
                controller.expand()
                if transition != .opening {
                    fixture.finishAnimation()
                    if transition == .closing {
                        controller.collapse()
                    } else {
                        XCTAssertTrue(controller.beginPanelPull())
                        controller.updatePanelPull(-expandingSign * 140)
                        controller.endPanelPull(false)
                    }
                }
                fixture.pump()
                XCTAssertTrue(controller.isTransitioning, "The test must catch a moving \(transition) frame")
                let handle = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? PanelPullControl }.first)
                XCTAssertTrue(handle.isEnabled, "The moving \(transition) handle must accept a real pointer grab")
                XCTAssertFalse(handle.isHiddenOrHasHiddenAncestor)
                let movingFrame = window.frame
                let grabbed = controller.beginPanelPull()
                XCTAssertTrue(grabbed, "A \(transition) animation must not block a new pull")
                guard grabbed else { continue }
                XCTAssertEqual(window.frame, movingFrame, "Grabbing must keep the current presentation")
                controller.updatePanelPull(0)
                XCTAssertEqual(window.frame.minX, movingFrame.minX, accuracy: 1)
                XCTAssertEqual(window.frame.minY, movingFrame.minY, accuracy: 1)
                XCTAssertEqual(window.frame.width, movingFrame.width, accuracy: 1)
                XCTAssertEqual(window.frame.height, movingFrame.height, accuracy: 1)

                let shouldExpand = transition == .closing
                controller.updatePanelPull(expandingSign * (shouldExpand ? 1_000 : -1_000))
                controller.endPanelPull(false)
                fixture.finishAnimation()
                XCTAssertEqual(controller.isExpanded, shouldExpand)
                XCTAssertFalse(controller.isPullingPanel)
                XCTAssertFalse(controller.isTransitioning)
                XCTAssertFalse(window.isVisible)
            }
        }
    }

    func testOpeningGripFollowsPointerAndMeetsExpandedHandleOnBothEdges() throws {
        for edge in ScreenEdge.allCases {
            let fixture = try DirectManipulationFixture(edge: edge)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            let tab = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? CollapsedTabControl }.first)
            let grip = try XCTUnwrap(tab.subviews.first)
            let initialGripX = screenCenter(of: grip, in: window).x
            let direction: CGFloat = edge == .right ? -1 : 1

            XCTAssertTrue(controller.beginPanelPull())
            controller.updatePanelPull(direction * 100)
            fixture.pump()
            XCTAssertEqual(screenCenter(of: grip, in: window).x, initialGripX + direction * 100, accuracy: 1)

            controller.updatePanelPull(direction * (controller.contentSize.width - 16))
            fixture.pump()
            let finalGripX = screenCenter(of: grip, in: window).x
            controller.endPanelPull(false)
            fixture.pump()
            let handle = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? PanelPullControl }.first)
            XCTAssertEqual(screenCenter(of: handle, in: window).x, finalGripX, accuracy: 1,
                           "Releasing the grip must not move it back to the screen boundary")
            XCTAssertFalse(window.isVisible)
        }
    }

    func testExpandedHandleCanCloseWithPointerRemainingInsideItsDisplay() throws {
        for edge in ScreenEdge.allCases {
            let fixture = try DirectManipulationFixture(edge: edge)
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            controller.expand()
            fixture.pump()
            let handle = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? PanelPullControl }.first)
            let start = screenCenter(of: handle, in: window)
            let direction: CGFloat = edge == .right ? 1 : -1
            let travel = ceil((window.frame.width - 16) * 0.6)
            let end = NSPoint(x: start.x + direction * travel, y: start.y)
            XCTAssertTrue(fixture.screen.frame.contains(start))
            XCTAssertTrue(fixture.screen.frame.contains(end),
                          "The closing drag must be reachable without a neighboring monitor")
            guard fixture.screen.frame.contains(end) else { continue }

            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.orderFront(nil)
            try sendDrag(in: window, from: start, to: end, pump: fixture.pump)
            XCTAssertFalse(controller.isExpanded)
            XCTAssertFalse(controller.isPullingPanel)
            XCTAssertFalse(NSApp.isActive)
        }
    }

    func testCancelledPanelPullPreservesToolbarFocusInEditingAndReading() throws {
        for reading in [false, true] {
            let fixture = try DirectManipulationFixture()
            defer { fixture.cleanUp() }
            let controller = fixture.controller
            let window = try XCTUnwrap(controller.window)
            controller.expand()
            if reading { controller.toggleMarkdownPreview() }
            fixture.pump()
            let toolbar = try XCTUnwrap(descendants(window.contentView).compactMap { $0 as? NotePickerControl }.first)
            XCTAssertTrue(window.makeFirstResponder(toolbar))
            fixture.pump()
            XCTAssertTrue(window.firstResponder === toolbar, "Toolbar must own focus before the pull begins")
            XCTAssertTrue(controller.beginPanelPull())
            controller.updatePanelPull(40)
            fixture.pump()
            controller.endPanelPull(true)
            fixture.pump()
            XCTAssertTrue(window.firstResponder === toolbar,
                          "Cancelling a panel pull must preserve toolbar focus; got \(String(describing: window.firstResponder))")
            XCTAssertFalse(window.isVisible)
        }
    }

    private func descendants(_ view: NSView?) -> [NSView] {
        guard let view else { return [] }
        return view.subviews.flatMap { [$0] + descendants($0) }
    }

    private func screenCenter(of view: NSView, in window: NSWindow) -> NSPoint {
        window.convertPoint(toScreen: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))
    }

    private func sendDrag(in window: NSWindow, from start: NSPoint, to end: NSPoint,
                          pump: () -> Void) throws {
        let startTime = ProcessInfo.processInfo.systemUptime
        func event(_ type: NSEvent.EventType, at point: NSPoint, index: Int) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: window.convertPoint(fromScreen: point),
                modifierFlags: [], timestamp: startTime + Double(index) * 0.1,
                windowNumber: window.windowNumber, context: nil, eventNumber: 28101,
                clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
        }
        // A pending release also bounds native button tracking if a regression prevents pan recognition.
        NSApp.postEvent(try event(.leftMouseUp, at: end, index: 6), atStart: false)
        defer {
            while NSApp.nextEvent(matching: .leftMouseUp, until: Date(), inMode: .default, dequeue: true) != nil {}
        }
        for index in 0...5 {
            let progress = CGFloat(index) / 5
            let point = NSPoint(x: start.x + (end.x - start.x) * progress, y: start.y)
            let type: NSEvent.EventType = index == 0 ? .leftMouseDown : index == 5 ? .leftMouseUp : .leftMouseDragged
            NSApp.sendEvent(try event(type, at: point, index: index))
            pump()
        }
    }
}

@MainActor
private final class DirectManipulationFixture {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NotchNotes.DirectManipulation.\(UUID())")
    let suite = "NotchNotes.DirectManipulation.\(UUID())"
    let defaults: UserDefaults
    let screen: NSScreen
    let controller: PanelController

    init(edge: ScreenEdge = .right, reduceMotion: Bool = true) throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.screens.first else {
            throw XCTSkip("A display is required for native panel interactions")
        }
        self.screen = screen
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(edge.rawValue, forKey: "panel.screenEdge")
        let store = NotesStore(fileURL: directory.appendingPathComponent("notes.json"))
        store.updateSelectedBody("# План\n\nТекст заметки")
        let preferences = ToolbarPreferences(defaults: defaults)
        let haptics = PanelHaptics(preferences: preferences, performAlignment: {})
        controller = PanelController(store: store, toolbarPreferences: preferences, defaults: defaults,
                                     haptics: haptics, shouldReduceMotion: { reduceMotion })
        controller.preparePanel(on: screen)
        pump()
    }

    func pump() {
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.04))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
    }

    func finishAnimation() {
        let deadline = Date(timeIntervalSinceNow: 0.8)
        while controller.isTransitioning && Date() < deadline { pump() }
        pump()
    }

    func cleanUp() {
        controller.shutdown()
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }
}
