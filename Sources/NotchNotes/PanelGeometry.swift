import AppKit

struct PanelResizeEdges: OptionSet {
    let rawValue: Int

    static let width = Self(rawValue: 1 << 0)
    static let top = Self(rawValue: 1 << 1)
    static let bottom = Self(rawValue: 1 << 2)
}

enum PanelGeometry {
    static let defaultSize = NSSize(width: 380, height: 520)
    static let minimumSize = NSSize(width: 320, height: 280)

    static func largeWindowFrame(visibleFrame: NSRect) -> NSRect {
        let visible = isUsable(visibleFrame) ? visibleFrame : NSRect(x: 0, y: 0, width: 1, height: 1)
        let marginX = min(40, visible.width * 0.05)
        let marginY = min(40, visible.height * 0.05)
        let size = NSSize(width: min(960, visible.width - marginX * 2),
                          height: min(760, visible.height - marginY * 2))
        return NSRect(x: (visible.midX - size.width / 2).rounded(.down),
                      y: (visible.midY - size.height / 2).rounded(.down),
                      width: size.width, height: size.height)
    }

    static func constrainedWindowFrame(_ frame: NSRect, visibleFrame: NSRect) -> NSRect {
        guard isUsable(frame), isUsable(visibleFrame) else { return largeWindowFrame(visibleFrame: visibleFrame) }
        let width = min(frame.width, visibleFrame.width)
        let height = min(frame.height, visibleFrame.height)
        return NSRect(x: clamped(frame.minX, lower: visibleFrame.minX, upper: visibleFrame.maxX - width),
                      y: clamped(frame.minY, lower: visibleFrame.minY, upper: visibleFrame.maxY - height),
                      width: width, height: height)
    }

    static func expandedFrame(screenFrame: NSRect, visibleFrame: NSRect, edge: ScreenEdge,
                              size: NSSize, centerY: CGFloat? = nil) -> NSRect {
        let (screen, visible) = usableFrames(screenFrame: screenFrame, visibleFrame: visibleFrame)
        let vertical = verticalLimits(in: visible)
        let maximumWidth = horizontalLimit(screen: screen, visible: visible, edge: edge)
        let width = clamped(finite(size.width, or: defaultSize.width),
                            lower: min(minimumSize.width, maximumWidth), upper: maximumWidth)
        let maximumHeight = vertical.upperBound - vertical.lowerBound
        let height = clamped(finite(size.height, or: defaultSize.height),
                             lower: min(minimumSize.height, maximumHeight), upper: maximumHeight)
        let center = finite(centerY ?? visible.midY, or: visible.midY)
        let y = clamped(center - height / 2, lower: vertical.lowerBound, upper: vertical.upperBound - height)
        return NSRect(x: edge == .right ? screen.maxX - width : screen.minX,
                      y: y, width: width, height: height)
    }

    static func collapsedFrame(screenFrame: NSRect, visibleFrame: NSRect, edge: ScreenEdge) -> NSRect {
        let (screen, visible) = usableFrames(screenFrame: screenFrame, visibleFrame: visibleFrame)
        let size = NSSize(width: min(16, screen.width), height: min(76, visible.height))
        return NSRect(x: edge == .right ? screen.maxX - size.width : screen.minX,
                      y: visible.midY - size.height / 2, width: size.width, height: size.height)
    }

    static func resizedFrame(from frame: NSRect, delta: NSPoint, edges: PanelResizeEdges,
                             screenFrame: NSRect, visibleFrame: NSRect, edge: ScreenEdge) -> NSRect {
        let (screen, visible) = usableFrames(screenFrame: screenFrame, visibleFrame: visibleFrame)
        let vertical = verticalLimits(in: visible)
        let maximumWidth = horizontalLimit(screen: screen, visible: visible, edge: edge)
        var result = expandedFrame(screenFrame: screenFrame, visibleFrame: visibleFrame,
                                   edge: edge, size: frame.size, centerY: frame.midY)
        if edges.contains(.width) {
            let change = finite(delta.x, or: 0) * (edge == .right ? -1 : 1)
            let width = clamped(result.width + change,
                                lower: min(minimumSize.width, maximumWidth), upper: maximumWidth)
            if edge == .right { result.origin.x = result.maxX - width }
            result.size.width = width
        }
        let minimumHeight = min(minimumSize.height, vertical.upperBound - vertical.lowerBound)
        if edges.contains(.top) {
            result.size.height = clamped(result.height + finite(delta.y, or: 0),
                                         lower: minimumHeight, upper: vertical.upperBound - result.minY)
        } else if edges.contains(.bottom) {
            let top = result.maxY
            result.origin.y = clamped(result.minY + finite(delta.y, or: 0),
                                      lower: vertical.lowerBound, upper: top - minimumHeight)
            result.size.height = top - result.minY
        }
        return result
    }

    static func resizeEdges(at point: NSPoint, in bounds: NSRect, edge: ScreenEdge) -> PanelResizeEdges {
        ResizeRegion(bounds: bounds, edge: edge).edges(at: point)
    }

    struct ResizeRegion {
        let bounds: NSRect
        let edge: ScreenEdge
        private let radius: CGFloat
        private let shoulder: CGFloat
        private let hitArea: CGPath?

        init(bounds: NSRect, edge: ScreenEdge) {
            self.bounds = bounds
            self.edge = edge
            let width = bounds.width
            let height = bounds.height
            radius = min(28, width * 0.8, height * 0.22)
            shoulder = min(12, width * 0.18)
            guard PanelGeometry.isUsable(bounds) else {
                hitArea = nil
                return
            }
            // Match EdgeSurface's shoulders and quadratic corners in unflipped window coordinates.
            let outline = CGMutablePath()
            outline.move(to: CGPoint(x: width, y: height))
            outline.addQuadCurve(to: CGPoint(x: width - shoulder, y: height - shoulder),
                                 control: CGPoint(x: width, y: height - shoulder))
            outline.addLine(to: CGPoint(x: radius, y: height - shoulder))
            outline.addQuadCurve(to: CGPoint(x: 0, y: height - shoulder - radius),
                                 control: CGPoint(x: 0, y: height - shoulder))
            outline.addLine(to: CGPoint(x: 0, y: shoulder + radius))
            outline.addQuadCurve(to: CGPoint(x: radius, y: shoulder),
                                 control: CGPoint(x: 0, y: shoulder))
            outline.addLine(to: CGPoint(x: width - shoulder, y: shoulder))
            outline.addQuadCurve(to: CGPoint(x: width, y: 0),
                                 control: CGPoint(x: width, y: shoulder))
            hitArea = outline.copy(strokingWithWidth: 12, lineCap: .butt, lineJoin: .round, miterLimit: 1)
        }

        func edges(at point: NSPoint) -> PanelResizeEdges {
            guard point.x.isFinite, point.y.isFinite, let hitArea,
                  point.x >= bounds.minX, point.x <= bounds.maxX,
                  point.y >= bounds.minY, point.y <= bounds.maxY else { return [] }
            let x = edge == .right ? point.x - bounds.minX : bounds.maxX - point.x
            let y = point.y - bounds.minY
            guard hitArea.contains(CGPoint(x: x, y: y)) else { return [] }
            if x <= radius + 6 {
                if y >= bounds.height - shoulder - radius - 6 { return [.width, .top] }
                if y <= shoulder + radius + 6 { return [.width, .bottom] }
                return .width
            }
            return y >= bounds.height / 2 ? .top : .bottom
        }
    }

    private static func horizontalLimit(screen: NSRect, visible: NSRect, edge: ScreenEdge) -> CGFloat {
        edge == .right ? screen.maxX - visible.minX : visible.maxX - screen.minX
    }

    private static func verticalLimits(in visible: NSRect) -> ClosedRange<CGFloat> {
        let margin = min(24, max(0, (visible.height - minimumSize.height) / 2))
        return (visible.minY + margin)...(visible.maxY - margin)
    }

    private static func usableFrames(screenFrame: NSRect, visibleFrame: NSRect) -> (NSRect, NSRect) {
        let screen = isUsable(screenFrame) ? screenFrame : NSRect(x: 0, y: 0, width: 1, height: 1)
        guard isUsable(visibleFrame) else { return (screen, screen) }
        let intersection = visibleFrame.intersection(screen)
        return (screen, isUsable(intersection) ? intersection : screen)
    }

    private static func isUsable(_ rect: NSRect) -> Bool {
        rect.minX.isFinite && rect.minY.isFinite && rect.width.isFinite && rect.height.isFinite
            && rect.width > 0 && rect.height > 0 && rect.maxX.isFinite && rect.maxY.isFinite
    }

    private static func finite(_ value: CGFloat, or fallback: CGFloat) -> CGFloat {
        value.isFinite ? value : fallback
    }

    private static func clamped(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
        min(upper, max(lower, value))
    }
}
