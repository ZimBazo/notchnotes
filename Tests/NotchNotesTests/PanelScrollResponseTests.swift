import AppKit
import NotesCore
import NotesEditor
import XCTest
@testable import NotchNotes

@MainActor
final class PanelScrollResponseTests: XCTestCase {
    func testFirstHorizontalSampleStartsNativeTrackingAndReleaseFinishesWithoutMoreNativeCallbacks() {
        for inverted in [true, false] {
            let driver = NativeScrollResponseDriver()
            let handler = PanelGestureHandler(isSwipeNavigationEnabled: { true }, trackSwipe: driver.start)
            var progress: CGFloat = 0
            var committed = 0
            handler.onSwipeProgress = { progress = $0 }
            handler.onSwipe = { committed += 1 }
            let sign: CGFloat = inverted ? 1 : -1
            XCTAssertTrue(handler.handle(ScrollResponseEvent(phase: .began, x: sign, inverted: inverted)))
            XCTAssertEqual(driver.started, 1, "A one-point horizontal sample must reach AppKit without another app threshold")
            for amount: CGFloat in [0.2, 0.4, 0.3] {
                driver.deliver(amount: sign * amount)
                XCTAssertEqual(progress, amount, accuracy: 0.0001,
                               "The surface must synchronously display the amount supplied by AppKit")
            }
            driver.deliver(amount: sign * 0.3, phase: .ended)
            XCTAssertFalse(driver.isTracking, "Physical release must stop AppKit's post-release animation")
            XCTAssertEqual(progress, 0.3, accuracy: 0.0001,
                           "Application settlement must begin at the last visible native sample")
            XCTAssertEqual(committed, 0)
            runMainRunLoop(until: { handler.activeSwipeDirection == nil })
            XCTAssertEqual(committed, 1)
            XCTAssertEqual(progress, 0)
            XCTAssertNil(handler.activeSwipeDirection)
        }
    }

    func testPanelResponderDisplaysTrackingCallbacksImmediatelyAndRestoresMountedDocumentOnCancellation() throws {
        let driver = NativeScrollResponseDriver()
        let handler = PanelGestureHandler(isSwipeNavigationEnabled: { true }, trackSwipe: driver.start)
        let fixture = try ScrollResponseFixture(edge: .right, handler: handler)
        defer { fixture.cleanUp() }
        fixture.controller.expand()
        fixture.waitForOpening()
        let window = try XCTUnwrap(fixture.controller.window)
        let content = try XCTUnwrap(window.contentView)
        let surface = try XCTUnwrap(descendants(content).compactMap { $0 as? PanelSwipeContentView }.first)
        let origin = surface.document.frame
        let collectionFrame = surface.collection.frame
        let point = content.convert(NSPoint(x: content.bounds.midX, y: content.bounds.midY), to: nil)
        // Exercise the panel's responder seam; event routing is covered with CG-backed events separately.
        window.scrollWheel(with: ScrollResponseEvent(phase: .began, x: 1, inverted: true, point: point, window: window))
        for amount: CGFloat in [0.2, 0.4, 0.3] {
            driver.deliver(amount: amount)
            XCTAssertEqual(surface.document.frame.minX - origin.minX, surface.bounds.width * amount, accuracy: 0.5)
            XCTAssertEqual(surface.collection.frame, collectionFrame,
                           "Revealing the collection must not move its tiles underneath the document")
        }
        let releasedFrame = surface.document.frame
        driver.deliver(amount: 0.3, phase: .cancelled)
        XCTAssertFalse(driver.isTracking)
        XCTAssertEqual(surface.document.frame, releasedFrame,
                       "Cancellation must settle from the visible document frame")
        XCTAssertTrue(fixture.controller.isSwipingNotes)
        runMainRunLoop(until: { !fixture.controller.isSwipingNotes })
        fixture.pump()
        XCTAssertFalse(fixture.controller.isSwipingNotes)
        XCTAssertFalse(fixture.controller.isShowingNotes)
        XCTAssertEqual(surface.document.frame, origin)
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(NSApp.isActive)
    }

    func testPanelResponderDisplaysFirstTrackingSequenceInBothDirectionsAfterInitialVerticalMovement() throws {
        for edge in ScreenEdge.allCases {
            for inverted in [true, false] {
                for usesMayBegin in [true, false] {
                    let driver = NativeScrollResponseDriver()
                    let handler = PanelGestureHandler(isSwipeNavigationEnabled: { true }, trackSwipe: driver.start)
                    let fixture = try ScrollResponseFixture(edge: edge, handler: handler)
                    defer { fixture.cleanUp() }
                    let controller = fixture.controller
                    controller.expand()
                    fixture.waitForOpening()
                    let window = try XCTUnwrap(controller.window)
                    let content = try XCTUnwrap(window.contentView)
                    let surface = try XCTUnwrap(descendants(content).compactMap { $0 as? PanelSwipeContentView }.first)
                    let editor = try XCTUnwrap(descendants(surface.document).compactMap { $0 as? MarkdownTextView }.first)
                    let text = editor.string
                    let selection = NSRange(location: 2, length: 3)
                    editor.setSelectedRange(selection)
                    let point = content.convert(NSPoint(x: content.bounds.midX, y: content.bounds.midY), to: nil)
                    let collectionFrame = surface.collection.frame
                    let scrollSign: CGFloat = inverted ? 1 : -1

                    // Supply samples to the panel responder, then replay AppKit tracking callbacks.
                    // This checks mounted surfaces independently of NSWindow's event-routing machinery.
                    for direction in [CGFloat(1), -1] {
                        let origin = surface.document.frame.minX
                        func send(_ phase: NSEvent.Phase, x: CGFloat = 0, y: CGFloat = 0) {
                            window.scrollWheel(with: ScrollResponseEvent(phase: phase, x: x * direction * scrollSign,
                                                                        y: y, inverted: inverted, point: point,
                                                                        window: window))
                        }
                        if usesMayBegin {
                            send(.mayBegin)
                        }
                        let before = driver.started
                        send(.began, y: usesMayBegin ? 2.5 : 0)
                        XCTAssertEqual(driver.started, before)
                        send(.changed, x: 1)
                        XCTAssertEqual(driver.started, before + 1,
                                       "Initial vertical movement must not require another began sample")
                        for amount: CGFloat in [0.2, 0.4, 0.3] {
                            driver.deliver(amount: direction * scrollSign * amount)
                            XCTAssertEqual(surface.document.frame.minX - origin, direction * surface.bounds.width * amount,
                                           accuracy: 0.5,
                                           "Every tracking callback must update mounted content before another run-loop pass")
                            XCTAssertEqual(surface.collection.frame, collectionFrame)
                        }
                        driver.deliver(amount: direction * scrollSign * 0.3, phase: .ended)
                        XCTAssertFalse(driver.isTracking)
                        XCTAssertTrue(controller.isSwipingNotes)
                        XCTAssertEqual(controller.isShowingNotes, direction < 0)
                        XCTAssertEqual(surface.document.frame.minX - origin, direction * surface.bounds.width * 0.3,
                                       accuracy: 0.5, "Release must not jump to a different frame")
                        runMainRunLoop(until: { !controller.isSwipingNotes })
                        fixture.pump()
                        XCTAssertFalse(controller.isSwipingNotes)
                        XCTAssertTrue(controller.isExpanded)
                        XCTAssertEqual(controller.isShowingNotes, direction > 0,
                                       "The first supplied sequence must complete without a second began sample")
                        XCTAssertTrue(descendants(surface.document).contains { $0 === editor })
                        XCTAssertEqual(editor.string, text)
                        XCTAssertEqual(editor.selectedRange(), selection)
                    }
                    XCTAssertFalse(window.isVisible)
                    XCTAssertFalse(NSApp.isActive)
                }
            }
        }
    }

    private func runMainRunLoop(until condition: () -> Bool, timeout: TimeInterval = 0.25,
                                file: StaticString = #filePath, line: UInt = #line) {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while !condition() && ProcessInfo.processInfo.systemUptime < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
        }
        XCTAssertTrue(condition(), "Timed out waiting for release settlement", file: file, line: line)
    }

    private func descendants(_ view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }
}

@MainActor
private final class ScrollResponseFixture {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NotchNotes.ScrollResponse.\(UUID())")
    private let suite = "NotchNotes.ScrollResponse.\(UUID())"
    private let defaults: UserDefaults
    let controller: PanelController

    init(edge: ScreenEdge, handler: PanelGestureHandler) throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.screens.first else { throw XCTSkip("A display is required for scroll response integration") }
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(edge.rawValue, forKey: "panel.screenEdge")
        let store = NotesStore(fileURL: directory.appendingPathComponent("notes.json"))
        store.updateSelectedBody("# Scroll response\n\nThe mounted document follows native swipe tracking.")
        controller = PanelController(store: store, toolbarPreferences: ToolbarPreferences(defaults: defaults),
                                     defaults: defaults, gestureHandler: handler, shouldReduceMotion: { false })
        controller.preparePanel(on: screen)
        pump()
    }

    func waitForOpening() {
        let deadline = ProcessInfo.processInfo.systemUptime + 1
        while controller.isTransitioning && ProcessInfo.processInfo.systemUptime < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.002))
        }
        XCTAssertFalse(controller.isTransitioning)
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

@MainActor
private final class NativeScrollResponseDriver {
    private var callback: PanelGestureHandler.SwipeTrackingHandler?
    private(set) var started = 0
    var isTracking: Bool { callback != nil }

    func start(_ event: NSEvent, _ options: NSEvent.SwipeTrackingOptions, _ minimum: CGFloat,
               _ maximum: CGFloat, _ callback: @escaping PanelGestureHandler.SwipeTrackingHandler) {
        started += 1
        self.callback = callback
    }

    func deliver(amount: CGFloat, phase: NSEvent.Phase = .changed, complete: Bool = false) {
        guard let callback else {
            XCTFail("A native tracking callback must be registered before delivery")
            return
        }
        var stop = ObjCBool(false)
        callback(amount, phase, complete, &stop)
        if stop.boolValue || complete { self.callback = nil }
    }
}

private final class ScrollResponseEvent: NSEvent {
    private let scrollPhase: NSEvent.Phase
    private let x: CGFloat
    private let y: CGFloat
    private let inverted: Bool
    private let point: NSPoint
    private let eventTimestamp: TimeInterval
    private weak var targetWindow: NSWindow?

    init(phase: NSEvent.Phase, x: CGFloat, y: CGFloat = 0, inverted: Bool, point: NSPoint = .zero,
         window: NSWindow? = nil, timestamp: TimeInterval = 0) {
        scrollPhase = phase
        self.x = x
        self.y = y
        self.inverted = inverted
        self.point = point
        eventTimestamp = timestamp
        targetWindow = window
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var type: NSEvent.EventType { .scrollWheel }
    override var phase: NSEvent.Phase { scrollPhase }
    override var momentumPhase: NSEvent.Phase { [] }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
    override var deltaX: CGFloat { x }
    override var deltaY: CGFloat { y }
    override var scrollingDeltaX: CGFloat { x }
    override var scrollingDeltaY: CGFloat { y }
    override var hasPreciseScrollingDeltas: Bool { true }
    override var isDirectionInvertedFromDevice: Bool { inverted }
    override var locationInWindow: NSPoint { point }
    override var window: NSWindow? { targetWindow }
    override var windowNumber: Int { targetWindow?.windowNumber ?? 0 }
    override var timestamp: TimeInterval { eventTimestamp }
}
