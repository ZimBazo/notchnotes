import AppKit

@MainActor
final class PanelResizeView: NSView {
    var edge: ScreenEdge = .right {
        didSet {
            if edge != oldValue {
                endDrag()
                invalidateResizeCursors()
            }
        }
    }
    var isEnabled = false {
        didSet {
            guard isEnabled != oldValue else { return }
            if !isEnabled { endDrag() }
            invalidateResizeCursors()
        }
    }
    var onBegin: (() -> Bool)?
    var onResize: ((NSPoint, PanelResizeEdges) -> Void)?
    var onEnd: (() -> Void)?
    var onReset: (() -> Void)?

    private var drag: (origin: NSPoint, edges: PanelResizeEdges)?
    private var resizeRegion: PanelGeometry.ResizeRegion?

    override var acceptsFirstResponder: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isEnabled, !isHiddenOrHasHiddenAncestor else { return nil }
        let localPoint = convert(point, from: superview)
        return resizeEdges(at: localPoint).isEmpty ? nil : self
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled, let window else { return }
        let edges = resizeEdges(at: convert(event.locationInWindow, from: nil))
        guard !edges.isEmpty else { return }
        endDrag()
        if event.clickCount == 2 {
            onReset?()
            return
        }
        let origin = window.convertPoint(toScreen: event.locationInWindow)
        guard onBegin?() == true, isEnabled else { return }
        drag = (origin, edges)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled, let drag, let window else { return }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        onResize?(NSPoint(x: point.x - drag.origin.x, y: point.y - drag.origin.y), drag.edges)
    }

    override func mouseUp(with event: NSEvent) {
        endDrag()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        invalidateResizeCursors()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window { endDrag() }
        super.viewWillMove(toWindow: newWindow)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard isEnabled, !bounds.isEmpty else { return }
        let bandWidth = min(48, bounds.width)
        let bandHeight = min(48, bounds.height / 2)
        let middleHeight = max(0, bounds.height - bandHeight * 2)
        let bands = [
            NSRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bandHeight),
            NSRect(x: bounds.minX, y: bounds.maxY - bandHeight, width: bounds.width, height: bandHeight),
            NSRect(x: edge == .right ? bounds.minX : bounds.maxX - bandWidth,
                   y: bounds.minY + bandHeight, width: bandWidth, height: middleHeight)
        ]
        for band in bands where !band.isEmpty { addResizeCursorRects(in: band) }
    }

    private func resizeEdges(at point: NSPoint) -> PanelResizeEdges {
        if resizeRegion?.bounds != bounds || resizeRegion?.edge != edge {
            resizeRegion = PanelGeometry.ResizeRegion(bounds: bounds, edge: edge)
        }
        return resizeRegion?.edges(at: point) ?? []
    }

    private func endDrag() {
        guard drag != nil else { return }
        drag = nil
        onEnd?()
    }

    private func invalidateResizeCursors() {
        window?.invalidateCursorRects(for: self)
    }

    private func addResizeCursorRects(in band: NSRect) {
        let step: CGFloat = 4
        var y = band.minY
        while y < band.maxY {
            let height = min(step, band.maxY - y)
            var runStart = band.minX
            var runEdges: PanelResizeEdges = []
            var x = band.minX
            while x < band.maxX {
                let width = min(step, band.maxX - x)
                let edges = resizeEdges(at: NSPoint(x: x + width / 2, y: y + height / 2))
                if edges != runEdges {
                    if !runEdges.isEmpty {
                        addCursorRect(NSRect(x: runStart, y: y, width: x - runStart, height: height),
                                      cursor: cursor(for: runEdges))
                    }
                    runStart = x
                    runEdges = edges
                }
                x += width
            }
            if !runEdges.isEmpty {
                addCursorRect(NSRect(x: runStart, y: y, width: band.maxX - runStart, height: height),
                              cursor: cursor(for: runEdges))
            }
            y += height
        }
    }

    private func cursor(for edges: PanelResizeEdges) -> NSCursor {
        if #available(macOS 15.0, *) {
            let position: NSCursor.FrameResizePosition
            if edges.contains(.width) {
                if edges.contains(.top) {
                    position = edge == .right ? .topLeft : .topRight
                } else if edges.contains(.bottom) {
                    position = edge == .right ? .bottomLeft : .bottomRight
                } else {
                    position = edge == .right ? .left : .right
                }
            } else {
                position = edges.contains(.top) ? .top : .bottom
            }
            return .frameResize(position: position, directions: .all)
        }
        return edges.contains(.width) ? .resizeLeftRight : .resizeUpDown
    }
}
