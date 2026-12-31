import AppKit
import XCTest
@testable import NotchNotes

@MainActor
final class PanelResizeViewTests: XCTestCase {
    func testOnlyEnabledBordersInterceptMouseWithoutTakingEditorFocus() throws {
        let fixture = makeFixture()
        defer { fixture.window.close() }
        let border = NSPoint(x: 2, y: 260)
        let center = NSPoint(x: 190, y: 260)
        XCTAssertNil(fixture.resizeView.hitTest(border))
        fixture.resizeView.isEnabled = true
        XCTAssertTrue(fixture.resizeView.hitTest(border) === fixture.resizeView)
        XCTAssertNil(fixture.resizeView.hitTest(center))
        XCTAssertTrue(fixture.host.hitTest(center) === fixture.editor)
        XCTAssertFalse(fixture.resizeView.acceptsFirstResponder)
        XCTAssertTrue(fixture.resizeView.acceptsFirstMouse(for: nil))
        XCTAssertTrue(fixture.window.makeFirstResponder(fixture.editor))

        var began = 0
        var ended = 0
        fixture.resizeView.onBegin = { began += 1; return true }
        fixture.resizeView.onEnd = { ended += 1 }
        fixture.resizeView.mouseDown(with: try mouse(.leftMouseDown, at: border, in: fixture))
        fixture.resizeView.mouseUp(with: try mouse(.leftMouseUp, at: border, in: fixture))
        XCTAssertEqual(began, 1)
        XCTAssertEqual(ended, 1)
        XCTAssertTrue(fixture.window.firstResponder === fixture.editor)
        XCTAssertEqual(fixture.editor.string, "Текст и курсор остаются в редакторе")
        XCTAssertEqual(fixture.editor.selectedRange(), NSRange(location: 6, length: 2))
        XCTAssertFalse(fixture.window.isVisible)

        fixture.resizeView.edge = .left
        XCTAssertNil(fixture.resizeView.hitTest(border))
        XCTAssertTrue(fixture.resizeView.hitTest(NSPoint(x: 378, y: 260)) === fixture.resizeView)
        fixture.resizeView.isEnabled = false
        XCTAssertNil(fixture.resizeView.hitTest(NSPoint(x: 378, y: 260)))
    }

    func testDragUsesOriginalScreenPointAfterWindowChangesSizeAndOrigin() throws {
        let fixture = makeFixture()
        defer { fixture.window.close() }
        fixture.resizeView.isEnabled = true
        let start = NSPoint(x: 2, y: 260)
        let screenStart = fixture.window.convertPoint(toScreen: start)
        var deltas: [NSPoint] = []
        var selectedEdges: [PanelResizeEdges] = []
        var ended = 0
        fixture.resizeView.onBegin = { true }
        fixture.resizeView.onResize = { delta, edges in
            deltas.append(delta)
            selectedEdges.append(edges)
            fixture.window.setFrame(NSRect(x: 120, y: 180, width: 540, height: 610), display: false)
        }
        fixture.resizeView.onEnd = { ended += 1 }
        fixture.resizeView.mouseDown(with: try mouse(.leftMouseDown, at: start, in: fixture))
        for delta in [NSPoint(x: -40, y: 10), NSPoint(x: -75, y: 18)] {
            let screenPoint = NSPoint(x: screenStart.x + delta.x, y: screenStart.y + delta.y)
            let localPoint = fixture.window.convertPoint(fromScreen: screenPoint)
            fixture.resizeView.mouseDragged(with: try mouse(.leftMouseDragged, at: localPoint, in: fixture))
        }
        fixture.resizeView.mouseUp(with: try mouse(.leftMouseUp, at: .zero, in: fixture))
        fixture.resizeView.mouseDragged(with: try mouse(.leftMouseDragged, at: .zero, in: fixture))
        fixture.resizeView.mouseUp(with: try mouse(.leftMouseUp, at: .zero, in: fixture))
        XCTAssertEqual(deltas, [NSPoint(x: -40, y: 10), NSPoint(x: -75, y: 18)])
        XCTAssertEqual(selectedEdges, [.width, .width])
        XCTAssertEqual(ended, 1)
        XCTAssertFalse(fixture.window.isVisible)
    }

    func testTopAndBottomBordersReportVerticalEdges() throws {
        let fixture = makeFixture()
        defer { fixture.window.close() }
        fixture.resizeView.isEnabled = true
        fixture.resizeView.onBegin = { true }
        var selectedEdges: [PanelResizeEdges] = []
        fixture.resizeView.onResize = { _, edges in selectedEdges.append(edges) }
        for point in [NSPoint(x: 190, y: 508), NSPoint(x: 190, y: 12)] {
            XCTAssertTrue(fixture.resizeView.hitTest(point) === fixture.resizeView)
            fixture.resizeView.mouseDown(with: try mouse(.leftMouseDown, at: point, in: fixture))
            fixture.resizeView.mouseDragged(with: try mouse(.leftMouseDragged, at: point, in: fixture))
            fixture.resizeView.mouseUp(with: try mouse(.leftMouseUp, at: point, in: fixture))
        }
        XCTAssertEqual(selectedEdges, [.top, .bottom])
        XCTAssertFalse(fixture.window.isVisible)
    }

    func testDoubleClickBorderResetsWithoutBeginningDragOrChangingFocus() throws {
        let fixture = makeFixture()
        defer { fixture.window.close() }
        fixture.resizeView.isEnabled = true
        XCTAssertTrue(fixture.window.makeFirstResponder(fixture.editor))
        var began = 0
        var reset = 0
        var resized = 0
        var ended = 0
        fixture.resizeView.onBegin = { began += 1; return true }
        fixture.resizeView.onReset = { reset += 1 }
        fixture.resizeView.onResize = { _, _ in resized += 1 }
        fixture.resizeView.onEnd = { ended += 1 }
        fixture.resizeView.mouseDown(with: try mouse(.leftMouseDown, at: NSPoint(x: 2, y: 260),
                                                   in: fixture, clickCount: 2))
        fixture.resizeView.mouseDragged(with: try mouse(.leftMouseDragged, at: .zero, in: fixture))
        fixture.resizeView.mouseUp(with: try mouse(.leftMouseUp, at: .zero, in: fixture))
        fixture.resizeView.mouseDown(with: try mouse(.leftMouseDown, at: NSPoint(x: 190, y: 260),
                                                   in: fixture, clickCount: 2))
        XCTAssertEqual(reset, 1)
        XCTAssertEqual(began, 0)
        XCTAssertEqual(resized, 0)
        XCTAssertEqual(ended, 0)
        XCTAssertTrue(fixture.window.firstResponder === fixture.editor)
        XCTAssertFalse(fixture.window.isVisible)
    }

    func testDeclinedAndDisabledDragsDoNotResizeAndDisablingEndsActiveDragOnce() throws {
        let fixture = makeFixture()
        defer { fixture.window.close() }
        let border = NSPoint(x: 2, y: 260)
        var resized = 0
        var ended = 0
        var reset = 0
        fixture.resizeView.onBegin = { false }
        fixture.resizeView.onResize = { _, _ in resized += 1 }
        fixture.resizeView.onEnd = { ended += 1 }
        fixture.resizeView.onReset = { reset += 1 }
        fixture.resizeView.mouseDown(with: try mouse(.leftMouseDown, at: border, in: fixture, clickCount: 2))
        fixture.resizeView.isEnabled = true
        fixture.resizeView.mouseDown(with: try mouse(.leftMouseDown, at: border, in: fixture))
        fixture.resizeView.mouseDragged(with: try mouse(.leftMouseDragged, at: border, in: fixture))
        fixture.resizeView.mouseUp(with: try mouse(.leftMouseUp, at: border, in: fixture))
        XCTAssertEqual(resized, 0)
        XCTAssertEqual(ended, 0)
        XCTAssertEqual(reset, 0)

        fixture.resizeView.onBegin = { true }
        fixture.resizeView.mouseDown(with: try mouse(.leftMouseDown, at: border, in: fixture))
        fixture.resizeView.isEnabled = false
        fixture.resizeView.mouseDragged(with: try mouse(.leftMouseDragged, at: border, in: fixture))
        fixture.resizeView.mouseUp(with: try mouse(.leftMouseUp, at: border, in: fixture))
        XCTAssertEqual(resized, 0)
        XCTAssertEqual(ended, 1)
        XCTAssertFalse(fixture.window.isVisible)
    }

    func testChangingEdgesOrRemovingViewEndsTheDragBeforeFurtherEvents() throws {
        let fixture = makeFixture()
        defer { fixture.window.close() }
        fixture.resizeView.isEnabled = true
        fixture.resizeView.onBegin = { true }
        var resized = 0
        var ended = 0
        fixture.resizeView.onResize = { _, _ in resized += 1 }
        fixture.resizeView.onEnd = { ended += 1 }

        let leftBorder = NSPoint(x: 2, y: 260)
        fixture.resizeView.mouseDown(with: try mouse(.leftMouseDown, at: leftBorder, in: fixture))
        fixture.resizeView.edge = .left
        fixture.resizeView.mouseDragged(with: try mouse(.leftMouseDragged, at: leftBorder, in: fixture))
        fixture.resizeView.mouseUp(with: try mouse(.leftMouseUp, at: leftBorder, in: fixture))
        XCTAssertEqual(ended, 1)
        XCTAssertEqual(resized, 0)

        let rightBorder = NSPoint(x: 378, y: 260)
        fixture.resizeView.mouseDown(with: try mouse(.leftMouseDown, at: rightBorder, in: fixture))
        fixture.resizeView.removeFromSuperview()
        fixture.resizeView.mouseUp(with: try mouse(.leftMouseUp, at: rightBorder, in: fixture))
        XCTAssertEqual(ended, 2)
        XCTAssertEqual(resized, 0)
        XCTAssertFalse(fixture.window.isVisible)
    }

    func testHitAreaTracksChangedBoundsAndHiddenViewsLeaveTheEditorAccessible() {
        let fixture = makeFixture()
        defer { fixture.window.close() }
        fixture.resizeView.isEnabled = true
        XCTAssertTrue(fixture.resizeView.hitTest(NSPoint(x: 190, y: 508)) === fixture.resizeView)

        fixture.window.setContentSize(NSSize(width: 500, height: 650))
        fixture.host.layoutSubtreeIfNeeded()
        XCTAssertNil(fixture.resizeView.hitTest(NSPoint(x: 190, y: 508)))
        XCTAssertTrue(fixture.resizeView.hitTest(NSPoint(x: 190, y: 638)) === fixture.resizeView)
        fixture.resizeView.edge = .left
        XCTAssertNil(fixture.resizeView.hitTest(NSPoint(x: 2, y: 300)))
        XCTAssertTrue(fixture.resizeView.hitTest(NSPoint(x: 498, y: 300)) === fixture.resizeView)

        fixture.resizeView.isHidden = true
        XCTAssertNil(fixture.resizeView.hitTest(NSPoint(x: 498, y: 300)))
        fixture.resizeView.isHidden = false
        fixture.host.isHidden = true
        XCTAssertNil(fixture.resizeView.hitTest(NSPoint(x: 498, y: 300)))
        XCTAssertFalse(fixture.window.isVisible)
    }

    private func makeFixture() -> Fixture {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let bounds = NSRect(x: 0, y: 0, width: 380, height: 520)
        let window = NSWindow(contentRect: NSRect(x: 300, y: 200, width: 380, height: 520),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSView(frame: bounds)
        let editor = NSTextView(frame: bounds.insetBy(dx: 28, dy: 22))
        editor.string = "Текст и курсор остаются в редакторе"
        editor.setSelectedRange(NSRange(location: 6, length: 2))
        host.addSubview(editor)
        let resizeView = PanelResizeView(frame: bounds)
        resizeView.autoresizingMask = [.width, .height]
        host.addSubview(resizeView)
        window.contentView = host
        XCTAssertFalse(window.isVisible)
        return Fixture(window: window, host: host, editor: editor, resizeView: resizeView)
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint, in fixture: Fixture,
                       clickCount: Int = 1) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                        windowNumber: fixture.window.windowNumber, context: nil,
                                        eventNumber: 0, clickCount: clickCount, pressure: 1))
    }
}

@MainActor
private struct Fixture {
    let window: NSWindow
    let host: NSView
    let editor: NSTextView
    let resizeView: PanelResizeView
}
