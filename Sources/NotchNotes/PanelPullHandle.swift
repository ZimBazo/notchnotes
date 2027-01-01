import AppKit
import SwiftUI

@MainActor
final class PanelPullGesture: NSObject, NSGestureRecognizerDelegate {
    var onBegin: (() -> Bool)?
    var onChange: ((CGFloat) -> Void)?
    var onEnd: ((Bool, CGFloat) -> Void)?
    private var originX: CGFloat?
    private var recognizer: PanelPanGestureRecognizer!

    init(view: NSView) {
        super.init()
        recognizer = PanelPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        recognizer.buttonMask = 1
        recognizer.delaysPrimaryMouseButtonEvents = true
        recognizer.delegate = self
        recognizer.onPressChanged = { [weak view] pressed in
            guard let button = view as? NSButton else { return }
            button.highlight(button.isEnabled && pressed)
        }
        recognizer.onReset = { [weak self] in self?.finish(cancelled: true) }
        view.addGestureRecognizer(recognizer)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: NSGestureRecognizer) -> Bool {
        guard let view = gestureRecognizer.view, !view.isHiddenOrHasHiddenAncestor,
              (view as? NSControl)?.isEnabled != false,
              let pan = gestureRecognizer as? PanelPanGestureRecognizer else { return false }
        let movement = pan.movement
        return abs(movement.x) > abs(movement.y) * 1.2
    }

    @objc private func pan(_ sender: NSPanGestureRecognizer) {
        if sender.state == .ended {
            if let originX, let screenX = recognizer.latestScreenPoint?.x {
                onChange?(screenX - originX)
            }
            finish(cancelled: false, velocity: recognizer.releaseVelocity)
            return
        }
        if [.cancelled, .failed].contains(sender.state) {
            finish(cancelled: true)
            return
        }
        guard let view = sender.view, let window = view.window,
              (view as? NSControl)?.isEnabled != false else {
            finish(cancelled: true)
            return
        }
        let screenX = recognizer.latestScreenPoint?.x
            ?? window.convertPoint(toScreen: sender.location(in: nil)).x
        switch sender.state {
        case .began:
            guard onBegin?() == true else { return }
            originX = (sender as? PanelPanGestureRecognizer)?.initialScreenPoint?.x
                ?? screenX - sender.translation(in: nil).x
            onChange?(screenX - (originX ?? screenX))
        case .changed:
            if let originX { onChange?(screenX - originX) }
        default:
            break
        }
    }

    private func finish(cancelled: Bool, velocity: CGFloat = 0) {
        guard originX != nil else { return }
        originX = nil
        onEnd?(cancelled, cancelled ? 0 : velocity)
    }
}

private final class PanelPanGestureRecognizer: NSPanGestureRecognizer {
    var onPressChanged: ((Bool) -> Void)?
    var onReset: (() -> Void)?
    private(set) var initialScreenPoint: NSPoint?
    private(set) var latestScreenPoint: NSPoint?
    private(set) var movement = NSPoint.zero
    private var samples: [(x: CGFloat, time: TimeInterval)] = []

    var releaseVelocity: CGFloat {
        guard let end = samples.last, samples.count > 1 else { return 0 }
        var start = end
        var direction: CGFloat = 0
        for sample in samples.dropLast().reversed() {
            let delta = start.x - sample.x
            if abs(delta) > 0.01 {
                if direction != 0, delta * direction < 0 { break }
                direction = delta > 0 ? 1 : -1
            }
            start = sample
        }
        let elapsed = end.time - start.time
        guard elapsed > 0.001, abs(end.x - start.x) >= 8 else { return 0 }
        return (end.x - start.x) / elapsed
    }

    override func mouseDown(with event: NSEvent) {
        samples.removeAll(keepingCapacity: true)
        record(event)
        initialScreenPoint = latestScreenPoint
        movement = .zero
        onPressChanged?(true)
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        record(event)
        if let origin = initialScreenPoint, let point = latestScreenPoint {
            // NSPan's translation is still zero when its shouldBegin delegate runs.
            movement = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        record(event)
        onPressChanged?(false)
        super.mouseUp(with: event)
    }

    private func record(_ event: NSEvent) {
        guard let point = view?.window?.convertPoint(toScreen: event.locationInWindow),
              point.x.isFinite, point.y.isFinite else { return }
        latestScreenPoint = point
        let time = event.timestamp
        guard time.isFinite else { return }
        if let previous = samples.last, time <= previous.time {
            if time == previous.time { samples.removeLast() }
            else { samples.removeAll(keepingCapacity: true) }
        }
        samples.append((point.x, time))
        // A pause before release must not reuse an earlier fling. Keep physical
        // screen samples because the window moves underneath the recognizer.
        samples.removeAll { $0.time < time - 0.10 }
    }

    override func reset() {
        onPressChanged?(false)
        onReset?()
        initialScreenPoint = nil
        latestScreenPoint = nil
        movement = .zero
        samples.removeAll(keepingCapacity: true)
        super.reset()
    }
}

struct PanelPullHandle: NSViewRepresentable {
    let onCollapse: () -> Void
    let onBegin: () -> Bool
    let onChange: (CGFloat) -> Void
    let onEnd: (Bool, CGFloat) -> Void
    @Environment(\.isEnabled) private var isEnabled

    func makeNSView(context: Context) -> PanelPullControl { PanelPullControl() }

    func updateNSView(_ control: PanelPullControl, context: Context) {
        control.isEnabled = isEnabled
        control.onCollapse = onCollapse
        control.pull.onBegin = onBegin
        control.pull.onChange = onChange
        control.pull.onEnd = onEnd
    }
}

final class PanelPullControl: PanelControlButton {
    var onCollapse: (() -> Void)?
    lazy var pull = PanelPullGesture(view: self)

    init() {
        super.init(frame: .zero)
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(collapse)
        toolTip = "Потяните к краю экрана или нажмите, чтобы скрыть заметки"
        setAccessibilityLabel("Скрыть заметки")
        setAccessibilityHelp("Потяните ручку к краю экрана или нажмите. Также доступна клавиша Escape.")
        _ = pull
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }

    override func keyDown(with event: NSEvent) {
        if isEnabled, event.keyCode == 36 || event.keyCode == 76 { performClick(nil) }
        else { super.keyDown(with: event) }
    }

    override func drawAppearance(in bounds: NSRect) {
        let highlighted = cell?.isHighlighted == true
        NSColor(white: !isEnabled ? 0.25 : highlighted ? 1 : 0.50, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: bounds.midX - 1, y: bounds.midY - 11, width: 2, height: 22),
                     xRadius: 1, yRadius: 1).fill()
        if isEnabled, window?.isKeyWindow == true, window?.firstResponder === self {
            NSColor.white.setStroke()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 3, dy: 13), xRadius: 3, yRadius: 3).stroke()
        }
    }

    @objc private func collapse() { if isEnabled { onCollapse?() } }
}
