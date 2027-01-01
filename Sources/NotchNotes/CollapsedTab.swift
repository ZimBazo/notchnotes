import AppKit
import QuartzCore
import SwiftUI

struct CollapsedTab: NSViewRepresentable {
    let edge: ScreenEdge
    let action: () -> Void
    var onBeginPull: (() -> Bool)? = nil
    var onPull: ((CGFloat) -> Void)? = nil
    var onEndPull: ((Bool, CGFloat) -> Void)? = nil
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> CollapsedTabControl {
        CollapsedTabControl(frame: .zero)
    }

    func updateNSView(_ control: CollapsedTabControl, context: Context) {
        control.edge = edge
        control.usesReducedMotion = reduceMotion
        control.isEnabled = isEnabled
        control.onOpen = action
        control.pull.onBegin = onBeginPull
        control.pull.onChange = onPull
        control.pull.onEnd = onEndPull
    }
}

final class CollapsedTabControl: PanelControlButton {
    var edge: ScreenEdge = .right {
        didSet { if edge != oldValue { updateGripPosition() } }
    }
    var onOpen: (() -> Void)?
    lazy var pull = PanelPullGesture(view: self)
    var usesReducedMotion = false {
        didSet { if usesReducedMotion != oldValue { updateGrip(animated: false) } }
    }
    private let grip = TabGripView()
    private var gripHorizontalConstraint: NSLayoutConstraint?
    private var hoverTrackingArea: NSTrackingArea?
    private var isHovered = false
    private var wasPressed = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(openPanel)
        toolTip = "Свайп влево или клик: открыть заметки (⌃⌥Пробел)"
        setAccessibilityLabel("Открыть заметки")
        setAccessibilityHelp("Наведите указатель и смахните влево, нажмите или потяните язычок от края экрана.")
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentHuggingPriority(.defaultLow, for: .vertical)
        grip.translatesAutoresizingMaskIntoConstraints = false
        grip.wantsLayer = true
        grip.setAccessibilityElement(false)
        addSubview(grip)
        NSLayoutConstraint.activate([
            grip.widthAnchor.constraint(equalToConstant: 2),
            grip.heightAnchor.constraint(equalToConstant: 22),
            grip.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        updateGripPosition()
        updateGrip(animated: false)
        _ = pull
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }

    override var isEnabled: Bool {
        didSet { if isEnabled != oldValue { updateGrip(animated: false) } }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard isEnabled, EdgeSurface(edge: edge).path(in: bounds).contains(local),
              super.hitTest(point) != nil else { return nil }
        return self
    }

    override func updateTrackingAreas() {
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        updateHover(at: event.locationInWindow)
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(at: event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateGrip(animated: true)
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if let window {
            isHovered = EdgeSurface(edge: edge).path(in: bounds)
                .contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
        }
        updateGrip(animated: false)
    }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        updateGrip(animated: false)
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func drawAppearance(in bounds: NSRect) {
        let isPressed = cell?.isHighlighted == true
        if isPressed != wasPressed {
            wasPressed = isPressed
            updateGrip(animated: false)
        }
        guard isEnabled, window?.isKeyWindow == true, window?.firstResponder === self else { return }
        NSColor.white.setStroke()
        let ring = NSBezierPath(roundedRect: NSRect(x: bounds.midX - 3, y: bounds.midY - 13,
                                                   width: 6, height: 26), xRadius: 3, yRadius: 3)
        ring.lineWidth = 1
        ring.stroke()
    }

    private func updateGripPosition() {
        gripHorizontalConstraint?.isActive = false
        // Keep the grip eight points inside the moving edge, including during a pull.
        gripHorizontalConstraint = edge == .right
            ? grip.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7)
            : grip.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7)
        gripHorizontalConstraint?.isActive = true
    }

    private func updateGrip(animated: Bool) {
        let alpha = !isEnabled ? 0.40 : cell?.isHighlighted == true ? 1 : isHovered ? 0.94 : 0.58
        if animated && !usesReducedMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.05
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                grip.animator().alphaValue = alpha
            }
        } else {
            grip.layer?.removeAllAnimations()
            grip.alphaValue = alpha
        }
    }

    private func updateHover(at windowPoint: NSPoint) {
        let hovered = EdgeSurface(edge: edge).path(in: bounds).contains(convert(windowPoint, from: nil))
        guard hovered != isHovered else { return }
        isHovered = hovered
        updateGrip(animated: true)
    }

    @objc private func openPanel() { if isEnabled { onOpen?() } }

    override func keyDown(with event: NSEvent) {
        guard isEnabled else { return }
        if event.keyCode == 36 || event.keyCode == 76 {
            performClick(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}

private final class TabGripView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 1, yRadius: 1).fill()
    }
}
