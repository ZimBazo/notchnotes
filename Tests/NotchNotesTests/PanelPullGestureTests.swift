import AppKit
import XCTest
@testable import NotchNotes

@MainActor
final class PanelPullGestureTests: XCTestCase {
    func testNativeWindowRoutesClickAndHorizontalPanWithoutOpeningOnDragRelease() throws {
        let fixture = try PullGestureFixture()
        defer { fixture.close() }
        try fixture.send(points: [.init(x: 8, y: 38), .init(x: 8, y: 38)])
        XCTAssertEqual(fixture.clicks, 1)
        XCTAssertEqual(fixture.begins, 0)

        try fixture.send(points: [.init(x: 8, y: 38), .init(x: 35, y: 38),
                                  .init(x: 75, y: 38), .init(x: 100, y: 38), .init(x: 100, y: 38)])
        XCTAssertEqual(fixture.clicks, 1)
        XCTAssertEqual(fixture.begins, 1)
        XCTAssertEqual(fixture.endings, [false])
        XCTAssertFalse(fixture.translations.isEmpty)
        XCTAssertEqual(fixture.translations.last ?? 0, 92, accuracy: 1)
        XCTAssertEqual(fixture.window.alphaValue, 0)
        XCTAssertFalse(NSApp.isActive)
    }

    func testNativeWindowDoesNotBeginPanForVerticalDragOrDisabledTab() throws {
        let fixture = try PullGestureFixture()
        defer { fixture.close() }
        try fixture.send(points: [.init(x: 8, y: 38), .init(x: 8, y: 60), .init(x: 8, y: 70)])
        XCTAssertEqual(fixture.begins, 0)
        XCTAssertTrue(fixture.translations.isEmpty)
        fixture.tab.isEnabled = false
        let clicks = fixture.clicks
        try fixture.send(points: [.init(x: 8, y: 38), .init(x: 50, y: 38), .init(x: 100, y: 38)])
        XCTAssertEqual(fixture.begins, 0)
        XCTAssertEqual(fixture.clicks, clicks)
        XCTAssertEqual(fixture.window.alphaValue, 0)
    }

    func testNativePanKeepsScreenTranslationWhenWindowMovesAndControlRemainsMounted() throws {
        let fixture = try PullGestureFixture()
        defer { fixture.close() }
        let initial = fixture.window.frame
        fixture.onTranslation = { [weak fixture] amount in
            fixture?.window.setFrameOrigin(NSPoint(x: initial.minX + amount / 2, y: initial.minY))
        }
        let points: [NSPoint] = [8, 35, 75, 100, 100].map {
            NSPoint(x: initial.minX + $0, y: initial.minY + 38)
        }
        try fixture.sendDynamically(screenPoints: points)
        XCTAssertEqual(fixture.begins, 1)
        XCTAssertEqual(fixture.endings, [false])
        XCTAssertEqual(fixture.clicks, 0)
        XCTAssertEqual(fixture.translations.last ?? 0, 92, accuracy: 1)
        XCTAssertEqual(fixture.window.frame.minX, initial.minX + 46, accuracy: 1)
        XCTAssertTrue(fixture.tab.window === fixture.window)
        XCTAssertEqual(fixture.window.alphaValue, 0)
        XCTAssertFalse(NSApp.isActive)
    }

    func testNativePanIncludesTheFinalMouseUpPositionBeforeEnding() throws {
        let fixture = try PullGestureFixture()
        defer { fixture.close() }
        var translationAtEnd: CGFloat?
        fixture.onEnd = { translationAtEnd = fixture.translations.last }
        try fixture.send(points: [.init(x: 8, y: 38), .init(x: 35, y: 38),
                                  .init(x: 75, y: 38), .init(x: 220, y: 38)])
        XCTAssertEqual(fixture.begins, 1)
        XCTAssertEqual(fixture.endings, [false])
        XCTAssertEqual(try XCTUnwrap(translationAtEnd), 212, accuracy: 1)
    }

    func testReleaseVelocityUsesScreenMotionAndAStationaryReleaseDoesNotEraseAFlick() throws {
        let fixture = try PullGestureFixture()
        defer { fixture.close() }
        let initial = fixture.window.frame
        fixture.onTranslation = { [weak fixture] amount in
            fixture?.window.setFrameOrigin(NSPoint(x: initial.minX + amount / 2, y: initial.minY))
        }
        let points = [8.0, 35, 75, 100, 100].map { NSPoint(x: initial.minX + $0, y: initial.minY + 38) }
        try fixture.sendDynamically(screenPoints: points)
        XCTAssertEqual(fixture.endings, [false])
        XCTAssertGreaterThan(try XCTUnwrap(fixture.velocities.last), 650)
        XCTAssertEqual(fixture.translations.last ?? 0, 92, accuracy: 1)
    }

    func testReleaseVelocityFollowsTheFinalDirectionAndExpiresAfterAPause() throws {
        let fixture = try PullGestureFixture()
        defer { fixture.close() }
        try fixture.send(points: [8, 100, 160, 130, 100].map { NSPoint(x: $0, y: 38) })
        XCTAssertLessThan(try XCTUnwrap(fixture.velocities.last), -650)
        try fixture.send(points: [8, 35, 75, 75].map { NSPoint(x: $0, y: 38) },
                         times: [0, 0.02, 0.04, 0.30])
        XCTAssertEqual(try XCTUnwrap(fixture.velocities.last), 0)
    }

    func testDisablingRecognizedNativePanCancelsOnceWithoutActivatingButton() throws {
        let fixture = try PullGestureFixture()
        defer { fixture.close() }
        fixture.onTranslation = { [weak fixture] _ in fixture?.tab.gestureRecognizers.first?.isEnabled = false }
        try fixture.send(points: [.init(x: 8, y: 38), .init(x: 35, y: 38),
                                  .init(x: 75, y: 38), .init(x: 100, y: 38)])
        XCTAssertEqual(fixture.begins, 1)
        XCTAssertEqual(fixture.endings, [true])
        XCTAssertEqual(fixture.clicks, 0)
        XCTAssertEqual(fixture.window.alphaValue, 0)
    }
}

@MainActor
private final class PullGestureFixture {
    let window: NSWindow
    let tab: CollapsedTabControl
    var clicks = 0
    var begins = 0
    var translations: [CGFloat] = []
    var endings: [Bool] = []
    var velocities: [CGFloat] = []
    var onTranslation: ((CGFloat) -> Void)?
    var onEnd: (() -> Void)?

    init() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        guard NSScreen.screens.first != nil else { throw XCTSkip("A display is required for native gesture delivery") }
        window = NSWindow(contentRect: NSRect(x: 300, y: 200, width: 16, height: 76),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        tab = CollapsedTabControl(frame: NSRect(x: 0, y: 0, width: 16, height: 76))
        tab.edge = .left
        tab.autoresizingMask = [.width, .height]
        let host = NSView(frame: tab.bounds)
        host.addSubview(tab)
        window.contentView = host
        window.orderFront(nil)
        tab.onOpen = { [weak self] in self?.clicks += 1 }
        tab.pull.onBegin = { [weak self] in self?.begins += 1; return true }
        tab.pull.onChange = { [weak self] amount in
            self?.translations.append(amount)
            self?.onTranslation?(amount)
        }
        tab.pull.onEnd = { [weak self] cancelled, velocity in
            self?.endings.append(cancelled)
            self?.velocities.append(velocity)
            self?.onEnd?()
        }
        pump()
    }

    func send(points: [NSPoint], times: [TimeInterval]? = nil) throws {
        let now = ProcessInfo.processInfo.systemUptime
        for (index, point) in points.enumerated() {
            let type: NSEvent.EventType = index == 0 ? .leftMouseDown : index == points.count - 1 ? .leftMouseUp : .leftMouseDragged
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                                        timestamp: now + (times?[index] ?? Double(index) * 0.02),
                                                        windowNumber: window.windowNumber, context: nil,
                                                        eventNumber: 28100, clickCount: 1,
                                                        pressure: type == .leftMouseUp ? 0 : 1))
            NSApp.postEvent(event, atStart: false)
        }
        let deadline = Date(timeIntervalSinceNow: 0.5)
        while Date() < deadline,
              let event = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp],
                                          until: Date(), inMode: .default, dequeue: true) {
            NSApp.sendEvent(event)
            pump()
        }
        pump()
    }

    func sendDynamically(screenPoints: [NSPoint]) throws {
        let safety = try event(.leftMouseUp, at: window.convertPoint(fromScreen: try XCTUnwrap(screenPoints.last)))
        NSApp.postEvent(safety, atStart: false)
        defer {
            while NSApp.nextEvent(matching: .leftMouseUp, until: Date(), inMode: .default, dequeue: true) != nil {}
        }
        let now = ProcessInfo.processInfo.systemUptime
        for (index, point) in screenPoints.enumerated() {
            let type: NSEvent.EventType = index == 0 ? .leftMouseDown : index == screenPoints.count - 1 ? .leftMouseUp : .leftMouseDragged
            NSApp.sendEvent(try event(type, at: window.convertPoint(fromScreen: point),
                                     timestamp: now + Double(index) * 0.02))
            pump()
        }
    }

    private func event(_ type: NSEvent.EventType, at point: NSPoint,
                       timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                       timestamp: timestamp,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 28100,
                                       clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
    }

    func pump() {
        let deadline = Date(timeIntervalSinceNow: 0.025)
        repeat {
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
        } while Date() < deadline
    }

    func close() { window.close() }
}
