import AppKit
import XCTest
@testable import NotchNotes

@MainActor
final class CollapsedTabTests: XCTestCase {
    func testHoverPressAndDisabledFeedbackPreserveTabSizeAndRestoreOnExit() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let control = CollapsedTabControl(frame: NSRect(x: 0, y: 0, width: 16, height: 76))
        let window = attach(control)
        defer { window.close() }
        control.usesReducedMotion = true
        control.updateTrackingAreas()
        XCTAssertTrue(control.trackingAreas.contains { $0.options.contains(.activeAlways) })
        let frame = control.frame
        let normal = try gripBrightness(control)
        control.mouseEntered(with: try trackingEvent(.mouseEntered, in: window))
        let hovered = try gripBrightness(control)
        XCTAssertGreaterThan(hovered, normal + 0.25)
        let outside = try XCTUnwrap(NSEvent.mouseEvent(with: .mouseMoved, location: NSPoint(x: 1, y: 1),
            modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 0, pressure: 0))
        control.mouseMoved(with: outside)
        XCTAssertEqual(try gripBrightness(control), normal, accuracy: 0.03)
        control.mouseEntered(with: try trackingEvent(.mouseEntered, in: window))
        control.highlight(true)
        XCTAssertGreaterThan(try gripBrightness(control), hovered + 0.03)
        control.highlight(false)
        control.isEnabled = false
        XCTAssertLessThan(try gripBrightness(control), normal - 0.1)
        control.isEnabled = true
        control.usesReducedMotion = false
        control.mouseExited(with: try trackingEvent(.mouseExited, in: window))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
        XCTAssertEqual(try gripBrightness(control), normal, accuracy: 0.03)
        XCTAssertEqual(control.frame, frame)
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(NSApp.isActive)
    }

    func testNativeActionsAndShapedHitRegionWorkOnBothEdges() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let control = CollapsedTabControl(frame: NSRect(x: 20, y: 10, width: 16, height: 76))
        let window = attach(control)
        defer { window.close() }
        var openings = 0
        control.onOpen = { openings += 1 }
        for edge in ScreenEdge.allCases {
            control.edge = edge
            XCTAssertTrue(control.hitTest(NSPoint(x: control.frame.midX, y: control.frame.midY)) === control)
            let innerX = edge == .right ? control.frame.minX + 1 : control.frame.maxX - 1
            XCTAssertNil(control.hitTest(NSPoint(x: innerX, y: control.frame.minY + 1)))
        }
        control.performClick(nil)
        XCTAssertEqual(openings, 1)
        let enter = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        control.keyDown(with: enter)
        XCTAssertEqual(openings, 2)
        control.isEnabled = false
        control.performClick(nil)
        control.keyDown(with: enter)
        XCTAssertEqual(openings, 2)
        XCTAssertEqual(control.accessibilityLabel(), "Открыть заметки")
        XCTAssertFalse(window.isVisible)
    }

    private func attach(_ control: NSView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 60, height: 100),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: NSRect(origin: .zero, size: window.frame.size))
        window.contentView = content
        content.addSubview(control)
        return window
    }

    private func trackingEvent(_ type: NSEvent.EventType, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.enterExitEvent(with: type, location: NSPoint(x: 8, y: 38), modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
    }

    private func gripBrightness(_ control: NSView) throws -> CGFloat {
        control.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(control.bitmapImageRepForCachingDisplay(in: control.bounds))
        control.cacheDisplay(in: control.bounds, to: bitmap)
        let color = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB))
        return color.redComponent * color.alphaComponent
    }
}
