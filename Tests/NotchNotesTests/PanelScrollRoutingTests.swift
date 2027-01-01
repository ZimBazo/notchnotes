import AppKit
import NotesCore
import NotesEditor
import XCTest
@testable import NotchNotes

@MainActor
final class PanelScrollRoutingTests: XCTestCase {
    func testRealScrollEventRoutesThroughWindowOverEditorAndToolbar() throws {
        try verifyRouting(using: .window)
    }

    func testRealScrollEventRoutesFromHitViewThroughResponderChain() throws {
        try verifyRouting(using: .hitView)
    }

    func testRealScrollEventsRouteOverCollectionTilesAndPanelBackground() throws {
        for route in [ScrollRoutingFixture.Route.window, .hitView] {
            let fixture = try ScrollRoutingFixture(noteCount: 17)
            defer { fixture.cleanUp() }
            fixture.controller.toggleNotes()
            fixture.pump()
            let window = try XCTUnwrap(fixture.controller.window)
            let content = try XCTUnwrap(window.contentView)
            let collection = try XCTUnwrap(descendants(content).compactMap { $0 as? NotesCollectionView }.first)
            let visibleTile = try XCTUnwrap(collection.orderedIDs.compactMap { collection.tiles[$0] }.first {
                !$0.button.convert($0.button.bounds, to: collection.contentView)
                    .intersection(collection.contentView.bounds).isEmpty
            })
            let visibleTileRect = visibleTile.button.convert(visibleTile.button.bounds, to: collection.contentView)
                .intersection(collection.contentView.bounds)
            let tilePoint = collection.contentView.convert(NSPoint(x: visibleTileRect.midX, y: visibleTileRect.midY), to: nil)
            // The panel has 28 pt horizontal content padding. This point is in
            // that padding and outside the 16 pt pull handle at the inner edge.
            let backgroundPoint = content.convert(NSPoint(x: 22, y: content.bounds.midY), to: nil)
            for (index, point) in [tilePoint, backgroundPoint].enumerated() {
                try fixture.beginHorizontalSwipe(at: point, using: route)
                XCTAssertEqual(fixture.driver.started, index + 1,
                               "The first sequence must reach native tracking over tiles and unoccupied panel background")
                fixture.handler.cancel()
                fixture.pump()
            }
            XCTAssertTrue(fixture.controller.isShowingNotes)
            XCTAssertEqual(window.alphaValue, 0)
            XCTAssertFalse(NSApp.isActive)
        }
    }

    func testNextRealScrollSequenceStartsAfterNativeCompletionAndCancellation() throws {
        for route in [ScrollRoutingFixture.Route.window, .hitView] {
            for cancelled in [false, true] {
                for overToolbar in [false, true] {
                    let fixture = try ScrollRoutingFixture()
                    defer { fixture.cleanUp() }
                    let controller = fixture.controller
                    // A committed first gesture returns from collection to the
                    // editor. No controller command may reset the handler
                    // between the native endpoint and the next input sequence.
                    if !cancelled { controller.toggleNotes() }
                    fixture.pump()
                    let window = try XCTUnwrap(controller.window)
                    let content = try XCTUnwrap(window.contentView)
                    let editor = try XCTUnwrap(descendants(content).compactMap { $0 as? MarkdownTextView }.first)
                    let scroll = try XCTUnwrap(editor.enclosingScrollView)
                    let toolbar = try XCTUnwrap(descendants(content).compactMap { $0 as? NotePickerControl }.first)
                    let target: NSView = overToolbar ? toolbar : scroll
                    let point = target.convert(NSPoint(x: target.bounds.midX, y: target.bounds.midY), to: nil)
                    try fixture.beginHorizontalSwipe(at: point, direction: cancelled ? 1 : -1, using: route)
                    XCTAssertEqual(fixture.driver.started, 1)
                    fixture.driver.finish(cancelled: cancelled)
                    fixture.pump()
                    XCTAssertFalse(controller.isShowingNotes)

                    let maximumY = editor.bounds.height - scroll.contentView.bounds.height
                    XCTAssertGreaterThan(maximumY, 100)
                    scroll.contentView.scroll(to: NSPoint(x: 0, y: maximumY / 2))
                    scroll.reflectScrolledClipView(scroll.contentView)
                    fixture.pump()
                    let nextPoint = target.convert(NSPoint(x: target.bounds.midX, y: target.bounds.midY), to: nil)
                    try fixture.beginHorizontalSwipe(at: nextPoint, using: route)
                    XCTAssertEqual(fixture.driver.started, 2,
                                   "The first sequence after native \(cancelled ? "cancellation" : "completion") must track over \(overToolbar ? "toolbar" : "mid-document editor")")
                    fixture.handler.cancel()
                    XCTAssertEqual(window.alphaValue, 0)
                    XCTAssertFalse(NSApp.isActive)
                }
            }
        }
    }

    private func verifyRouting(using route: ScrollRoutingFixture.Route) throws {
        let fixture = try ScrollRoutingFixture()
        defer { fixture.cleanUp() }
        let window = try XCTUnwrap(fixture.controller.window)
        let content = try XCTUnwrap(window.contentView)
        let editor = try XCTUnwrap(descendants(content).compactMap { $0 as? MarkdownTextView }.first)
        let scroll = try XCTUnwrap(editor.enclosingScrollView)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, (editor.bounds.height - scroll.contentView.bounds.height) / 2)))
        scroll.reflectScrolledClipView(scroll.contentView)
        fixture.pump()
        let toolbar = try XCTUnwrap(descendants(content).compactMap { $0 as? NotePickerControl }.first)
        let targets: [(String, NSView)] = [("editor", scroll), ("toolbar", toolbar)]

        for (index, target) in targets.enumerated() {
            let location = target.1.convert(NSPoint(x: target.1.bounds.midX, y: target.1.bounds.midY), to: nil)
            let probe = try fixture.scrollEvent(at: location, x: 20)
            let sign: CGFloat = probe.isDirectionInvertedFromDevice ? 1 : -1
            let event = try fixture.scrollEvent(at: location, x: sign * 20)
            XCTAssertEqual(event.type, .scrollWheel)
            XCTAssertTrue(event.phase.contains(.began))
            XCTAssertTrue(event.hasPreciseScrollingDeltas)
            XCTAssertEqual(event.locationInWindow.x, location.x, accuracy: 0.5)
            XCTAssertEqual(event.locationInWindow.y, location.y, accuracy: 0.5)
            try fixture.send(event, using: route)
            XCTAssertEqual(fixture.driver.started, index + 1,
                           "\(route) must deliver a real scroll event over the \(target.0) to native swipe tracking")
            fixture.handler.cancel()
            fixture.pump()
        }
        XCTAssertEqual(window.alphaValue, 0)
        XCTAssertFalse(NSApp.isActive)
    }

    private func descendants(_ view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }
}

@MainActor
private final class ScrollRoutingFixture {
    enum Route: String { case window, hitView }
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NotchNotes.ScrollRouting.\(UUID())")
    private let suite = "NotchNotes.ScrollRouting.\(UUID())"
    private let defaults: UserDefaults
    let controller: PanelController
    let driver = ScrollRoutingDriver()
    let handler: PanelGestureHandler

    init(noteCount: Int = 1) throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.screens.first else { throw XCTSkip("A display is required for native scroll routing") }
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(ScreenEdge.right.rawValue, forKey: "panel.screenEdge")
        let store = NotesStore(fileURL: directory.appendingPathComponent("notes.json"))
        for _ in 1..<noteCount { _ = store.createNote() }
        store.updateSelectedBody("# Scroll routing\n\n" + String(repeating: "A line of scrollable test text.\n\n", count: 40))
        handler = PanelGestureHandler(isSwipeNavigationEnabled: { true }, trackSwipe: driver.start)
        controller = PanelController(store: store, toolbarPreferences: ToolbarPreferences(defaults: defaults),
                                     defaults: defaults, gestureHandler: handler, shouldReduceMotion: { true })
        controller.preparePanel(on: screen)
        controller.expand()
        let window = try XCTUnwrap(controller.window)
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.orderFront(nil)
        pump()
    }

    func scrollEvent(at point: NSPoint, x: CGFloat, y: CGFloat = 0,
                     phase: CGScrollPhase = .began) throws -> NSEvent {
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                         wheel1: Int32(y), wheel2: Int32(x), wheel3: 0))
        // NSEvent(cgEvent:) does not attach a native window. Direct window
        // dispatch therefore supplies the intended window and local position.
        event.location = CGPoint(x: point.x, y: mainHeight - point.y)
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(y))
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(x))
        return try XCTUnwrap(NSEvent(cgEvent: event))
    }

    private func dispatch(_ event: NSEvent, using route: Route) throws {
        let window = try XCTUnwrap(controller.window)
        switch route {
        case .window:
            window.sendEvent(event)
        case .hitView:
            let content = try XCTUnwrap(window.contentView)
            let hit = try XCTUnwrap(content.hitTest(content.convert(event.locationInWindow, from: nil)))
            hit.scrollWheel(with: event)
        }
    }

    func send(_ event: NSEvent, using route: Route) throws {
        try dispatch(event, using: route)
        pump()
    }

    func sendSequence(_ events: [NSEvent], using route: Route) throws {
        for event in events { try dispatch(event, using: route) }
        pump()
    }

    func beginHorizontalSwipe(at point: NSPoint, direction: CGFloat = 1, using route: Route) throws {
        let probe = try scrollEvent(at: point, x: 20)
        let sign: CGFloat = probe.isDirectionInvertedFromDevice ? 1 : -1
        // NSEvent(cgEvent:) has no native window attachment. Nonzero began
        // events exercise real NSScrollView forwarding, but this fixture cannot
        // validate the responsive monitor's hardware-driven zero-began stream.
        try sendSequence([
            scrollEvent(at: point, x: sign * direction * 20),
            scrollEvent(at: point, x: 0, phase: .ended)
        ], using: route)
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

@MainActor
private final class ScrollRoutingDriver {
    private(set) var started = 0
    private var callback: PanelGestureHandler.SwipeTrackingHandler?
    private var endpoint: CGFloat = 0

    func start(_ event: NSEvent, _ options: NSEvent.SwipeTrackingOptions, _ minimum: CGFloat,
               _ maximum: CGFloat, _ callback: @escaping PanelGestureHandler.SwipeTrackingHandler) {
        started += 1
        self.callback = callback
        endpoint = maximum == 0 ? minimum : maximum
        var stop = ObjCBool(false)
        callback(0, .began, false, &stop)
    }

    func finish(cancelled: Bool) {
        guard let callback else {
            XCTFail("A native tracking callback must be registered before its endpoint")
            return
        }
        var stop = ObjCBool(false)
        callback(cancelled ? 0 : endpoint, cancelled ? .cancelled : .ended, true, &stop)
        self.callback = nil
    }
}
